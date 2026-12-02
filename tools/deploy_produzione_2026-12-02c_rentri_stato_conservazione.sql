/*
	Deploy produzione - 2026-12-02c - Rifiuti > Registrazioni > Azioni > RENTRI - Stato: data di invio in conservazione

	Solo 4_0_ecomatico (DB comune a 40-demo e produzione). Una sola stored procedure, CREATE OR ALTER, rieseguibile.
	Da eseguire da SSMS sul database 4_0_ecomatico. Hub e codice dell'app invariati. Sola lettura: nessun dato cambia.

	1. uspRifiutiRegistrazioni_get_StatoRentri: la data di invio in conservazione si prende solo da conservazioni
	   non precedenti alla data della registrazione. Prima una registrazione nata dopo, con il numero di una
	   registrazione conservata e poi cancellata o rinumerata, risultava conservata.

	In fondo la verifica: data di modifica e QUOTED_IDENTIFIER.
*/

-- ===== 1. uspRifiutiRegistrazioni_get_StatoRentri
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- Pannello "RENTRI - Stato" (Rifiuti/Registrazioni/Edit): stati/date RENTRI in sola lettura, letti solo
-- all'apertura del pannello (SP dedicata, non parte di uspRifiutiRegistrazioni_get usata dal caricamento
-- pagina, su richiesta esplicita dell'utente). RentriDataInvioConservazione e' risolta con un JOIN
-- cross-database sull'hub 1_0_rentri: la stessa registrazione puo' essere stata portata in conservazione
-- piu' volte, si prende sempre la data piu' recente con Conservazione = 1 (TOP 1 ... ORDER BY Data DESC).
-- Solo conservazioni generate non prima della data della registrazione: senza il blocco (K2.2 di
-- rentri-conservazione.md) le registrazioni conservate si possono cancellare o rinumerare e i loro numeri
-- passano ad altre, nate dopo, che altrimenti risulterebbero conservate (caso trovato il 2026-12-02).
-- RentriFormularioDataConservazione e' invece la conservazione del singolo xFIR ("RENTRI - Conservazione
-- sostitutiva xFIR", Rifiuti/Registrazioni/Index), gia' su tblRifiutiMovimenti - cosa diversa dalla
-- conservazione del registro nel suo insieme sopra (RentriDataInvioConservazione).
-- Importazione*: registrazione creata da Rentri > Importazione (importazione eseguita, azione I); ImportazioneId
-- (per aprirla in sola lettura) solo a chi ha il permesso sulla pagina dell'importazione (funzione RNT).
CREATE OR ALTER PROCEDURE [dbo].[uspRifiutiRegistrazioni_get_StatoRentri]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');

		IF @Id IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @Id non può essere vuoto';
			GOTO BRANCH_END;
		END
		IF @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @IdSessione non può essere vuoto';
			GOTO BRANCH_END;
		END

		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'RRG',
			@Permesso = @permesso OUTPUT;

		IF 1 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		IF NOT EXISTS (
			SELECT 1
			FROM
				dbo.tblRifiutiRegistrazioni r
				INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
				INNER JOIN dbo.tblRifiutiRegistri g ON m.IdRegistro = g.Id
				INNER JOIN dbo.ufnSedi_get_SediInterneBySessione_List(@IdSessione) i ON g.IdSede = i.Id
			WHERE r.Id = @Id
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		DECLARE @permessoImportazione TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'RNT',
			@Permesso = @permessoImportazione OUTPUT;

		SELECT
			RentriData = r.RentriData,
			RentriFormularioStato = m.RentriFormularioStato,
			RentriFormularioDataCopia = m.RentriFormularioDataCopia,
			RentriFormularioDataPresaVisione = m.RentriFormularioDataPresaVisione,
			DataEsito = r.DataFineTrasporto,
			RentriFormularioDataTrasmissione = m.RentriFormularioDataTrasmissione,
			RentriDataInvioConservazione = cons.Data,
			RentriFormularioDataConservazione = m.RentriFormularioDataConservazione,
			ImportazioneId = IIF(ISNULL(@permessoImportazione, 0) >= 1, imp.Id, NULL),
			ImportazioneData = imp.DataEsecuzione,
			ImportazioneUtente = imp.UtenteAccount
		FROM
			dbo.tblRifiutiRegistrazioni r
			INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
			LEFT JOIN dbo.tblRentriRegistri rr ON rr.Id = m.IdRegistro
			OUTER APPLY (
				SELECT TOP 1 c.Data
				FROM [1_0_rentri]..tblRegistriConservazioni c
				WHERE
					c.IdRegistro = rr.IdRentri COLLATE DATABASE_DEFAULT
					AND c.Anno = YEAR(r.[Data])
					AND r.Numero BETWEEN c.DalNumero AND c.AlNumero
					AND c.Conservazione = 1
					AND c.Data >= r.[Data]
				ORDER BY c.Data DESC
			) cons
			OUTER APPLY (
				SELECT TOP 1
					ri.Id,
					ri.DataEsecuzione,
					-- Account (email di accesso), anche di un utente cancellato (Lock = 4), con l'indicazione
					UtenteAccount = CASE WHEN u.Email IS NULL THEN NULL WHEN u.Lock = 4 THEN CONCAT(u.Email, ' (utente cancellato)') ELSE u.Email END
				FROM
					dbo.tblRentriImportazioniMovimenti im
					INNER JOIN dbo.tblRentriImportazioni ri ON im.IdImportazione = ri.Id
					LEFT JOIN dbo.tblUtenti u ON ri.IdUtente = u.Id
				WHERE
					im.IdRegistrazione = r.Id
					AND im.Azione = 'I'
					AND ri.Stato = 'E'
				ORDER BY ri.DataEsecuzione DESC
			) imp
		WHERE r.Id = @Id;

	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
	BRANCH_END:
	SET NOCOUNT, XACT_ABORT OFF;
	IF @returnValue < 0
	BEGIN
		SET @returnMessage = ISNULL(@returnMessage, 'Database exception');
		THROW 50001, @returnMessage, 1;
	END

END;
GO

SELECT
	Procedura = o.name,
	Modificata = o.modify_date,
	QuotedIdentifier = OBJECTPROPERTY(o.object_id, 'ExecIsQuotedIdentOn')
FROM sys.objects o
WHERE o.name = N'uspRifiutiRegistrazioni_get_StatoRentri';
GO