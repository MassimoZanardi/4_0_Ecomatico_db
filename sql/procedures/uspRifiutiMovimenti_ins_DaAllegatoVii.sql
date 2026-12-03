SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Crea la bozza (Lock = 2) di una registrazione dai dati di un Allegato VII dell'azienda del contesto, inviato o
-- ricevuto da DIWASS (Diwass > Allegati VII, Azioni > Registra nel registro; docs/regole/diwass.md D8), come
-- l'acquisizione da formulario digitale (uspRifiutiMovimenti_ins_DaAcquisizioneFormulario): l'utente controlla la
-- bozza in Rifiuti > Registrazioni, Salva la finalizza con uspRifiutiRegistrazioni_upd, Annulla la cancella con
-- uspRifiutiRegistrazioni_del. Causali ammesse (filtro proprio di questa funzione): trasporto T*aT (T) se l'azienda è
-- un trasportatore, carico da terzi T* (Z) se è l'impianto, scarico a terzi aT (S) se è il produttore o chi organizza.
-- La registrazione si fa solo dopo il passaggio su DIWASS che la giustifica: T*aT dopo la presa in carico del suo
-- trasportatore, T* dopo la ricezione al suo impianto, aT dopo la prima presa in carico (decisione dell'utente del
-- 2026-11-19). I soggetti si prendono dalle sedi in anagrafica collegate agli operatori DIWASS del documento, con
-- un'autorizzazione valida alla data del trasporto per il trasportatore e il destinatario: quelli non trovati restano
-- vuoti, l'utente li sceglie nella scheda della registrazione (come nell'acquisizione da formulario digitale) e gli
-- avvisi restituiti con l'Id dicono quali sono (decisione dell'utente del 2026-11-19).
-- Documento di trasporto Allegato VII (IdTrasportoTransfrontalieroTipo = 'D'), numero DIWASS nelle note del movimento,
-- registrazione collegata all'Allegato VII (tblDiwassAllegatiVii.IdRegistrazione). Qui i controlli sull'Allegato VII e i suoi
-- soggetti e passaggi; registro, causale, soggetti della registrazione e bozza nella parte comune
-- uspRifiutiMovimenti_ins_DaDiwass, usata anche per i documenti di movimento (D9)
CREATE OR ALTER PROCEDURE [dbo].[uspRifiutiMovimenti_ins_DaAllegatoVii]
	@IdSessione CHAR(16) = NULL,
	@Id CHAR(16) = NULL,
	@IdRegistro CHAR(16) = NULL,
	@IdOperazione CHAR(1) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(2000) = NULL;
		DECLARE @returnId CHAR(16) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdRegistro = NULLIF(LTRIM(RTRIM(@IdRegistro)), '');
		SET @IdOperazione = NULLIF(LTRIM(RTRIM(@IdOperazione)), '');

		IF @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @IdSessione non può essere vuoto';
			GOTO BRANCH_END;
		END
		IF @Id IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @Id non può essere vuoto';
			GOTO BRANCH_END;
		END
		IF @IdRegistro IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Selezionare il registro';
			GOTO BRANCH_END;
		END
		IF @IdOperazione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Selezionare la causale';
			GOTO BRANCH_END;
		END

		-- Permessi: Allegati VII in lettura e registrazioni in scrittura
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'DWA',
			@Permesso = @permesso OUTPUT;
		IF 1 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'RRG',
			@Permesso = @permesso OUTPUT;
		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Allegato VII dell'azienda del contesto
		DECLARE
			@idAzienda CHAR(16), @numero VARCHAR(50), @stato VARCHAR(20), @ruoli VARCHAR(10), @dataSpedizione DATE,
			@quantita DECIMAL(18, 5), @unitaQuantita CHAR(1), @idEer CHAR(6), @descrizione VARCHAR(500),
			@idAttivita CHAR(2), @idRegistrazioneEsistente CHAR(16);
		SELECT
			@idAzienda = a.IdAziendaInterna,
			@numero = a.Numero,
			@stato = a.Stato,
			@ruoli = ISNULL(a.Ruoli, IIF(ISNULL(a.Ricevuto, 0) = 0, 'O', '')),
			@dataSpedizione = a.DataSpedizione,
			@quantita = a.Quantita,
			@unitaQuantita = a.UnitaQuantita,
			@idEer = a.IdEer,
			@descrizione = a.Descrizione,
			@idAttivita = a.IdAttivita,
			@idRegistrazioneEsistente = a.IdRegistrazione
		FROM
			dbo.tblDiwassAllegatiVii a
			INNER JOIN dbo.tblSessioni e ON a.IdAziendaInterna = e.IdAzienda
		WHERE
			a.Id = @Id
			AND a.Lock = 0
			AND e.Id = @IdSessione;

		IF @idAzienda IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Allegato VII non trovato nell''azienda del contesto';
			GOTO BRANCH_END;
		END
		IF @numero IS NULL OR @stato IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''Allegato VII non è ancora stato inviato a DIWASS';
			GOTO BRANCH_END;
		END
		IF @stato = 'CANCELLED'
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''Allegato VII è annullato su DIWASS: non si registra';
			GOTO BRANCH_END;
		END

		-- Una sola registrazione attiva per Allegato VII (una bozza abbandonata non conta)
		DECLARE @esistenteNumero INT, @esistenteData DATE;
		SELECT
			@esistenteNumero = r.Numero,
			@esistenteData = r.[Data]
		FROM dbo.tblRifiutiRegistrazioni r
		WHERE
			r.Id = @idRegistrazioneEsistente
			AND r.Lock < 2;
		IF @esistenteData IS NOT NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''Allegato VII ha già la registrazione n. ' + CAST(@esistenteNumero AS VARCHAR(10)) + ' del ' + CONVERT(VARCHAR(10), @esistenteData, 103);
			GOTO BRANCH_END;
		END

		-- Soggetti del documento con l'operatore DIWASS (della sede in anagrafica o letto da DIWASS), la sede in
		-- anagrafica dell'azienda collegata allo stesso operatore (prima quella del documento, poi le interne) e se
		-- l'operatore è di una sede interna dell'azienda
		CREATE TABLE #diwassSoggetti (
			Ruolo CHAR(1) COLLATE DATABASE_DEFAULT,
			Pos TINYINT,
			OperatorInternalId BIGINT,
			Nome NVARCHAR(250) COLLATE DATABASE_DEFAULT,
			MezzoTrasporto CHAR(1) COLLATE DATABASE_DEFAULT,
			IdSede CHAR(16) COLLATE DATABASE_DEFAULT,
			NSedi INT,
			DellAzienda BIT
		);
		-- Sede: quella del documento se è dell'azienda, altrimenti l'unica sede dell'azienda collegata allo stesso
		-- operatore; con più sedi collegate allo stesso operatore non si sceglie (NSedi > 1, la sceglie l'utente)
		INSERT INTO #diwassSoggetti (Ruolo, Pos, OperatorInternalId, Nome, MezzoTrasporto, IdSede, NSedi, DellAzienda)
		SELECT
			x.Ruolo,
			x.Pos,
			v.OperatorInternalId,
			ISNULL(sd.NomeCompleto, x.Nome),
			x.MezzoTrasporto,
			ISNULL(sv.Id, IIF(sc.N = 1, sc.IdUnico, NULL)),
			IIF(sv.Id IS NOT NULL, 1, sc.N),
			CAST(IIF(si.Id IS NULL, 0, 1) AS BIT)
		FROM
			dbo.tblDiwassAllegatiViiSoggetti x
			LEFT JOIN dbo.tblSedi sd ON x.IdSede = sd.Id
			LEFT JOIN dbo.tblSedi sv ON x.IdSede = sv.Id AND sv.IdAziendaInterna = @idAzienda AND sv.Lock = 0
			LEFT JOIN dbo.tblDiwassOperatori od ON x.IdSede = od.Id
			CROSS APPLY (SELECT OperatorInternalId = ISNULL(od.OperatorInternalId, x.OperatorInternalId)) v
			OUTER APPLY (
				SELECT
					N = COUNT(*),
					IdUnico = MIN(z.Id)
				FROM
					dbo.tblSedi z
					INNER JOIN dbo.tblDiwassOperatori oz ON z.Id = oz.Id
				WHERE
					z.IdAziendaInterna = @idAzienda
					AND z.Lock = 0
					AND oz.OperatorInternalId = v.OperatorInternalId
			) sc
					OUTER APPLY (
				SELECT TOP 1 z.Id
				FROM
					dbo.tblDiwassOperatori oz
					INNER JOIN dbo.tblSedi z ON oz.Id = z.Id
				WHERE
					oz.OperatorInternalId = v.OperatorInternalId
					AND z.InternaEsterna = 'I'
					AND z.IdAziendaInterna = @idAzienda
					) si
		WHERE x.Id = @Id;

		-- Passaggi confermati su DIWASS
		CREATE TABLE #diwassConferme (
			Tipo CHAR(1) COLLATE DATABASE_DEFAULT,
			OperatorInternalId BIGINT,
			Data DATE,
			QuantitaRespinta DECIMAL(18, 5)
		);
		INSERT INTO #diwassConferme (Tipo, OperatorInternalId, Data, QuantitaRespinta)
		SELECT k.Tipo, k.OperatorInternalId, k.Data, k.QuantitaRespinta
		FROM dbo.tblDiwassAllegatiViiConferme k
		WHERE k.Id = @Id;

		-- Registro, causale, soggetti, autorizzazioni, avvisi e bozza della registrazione: parte comune
		DECLARE @note VARCHAR(500) = LEFT('Allegato VII ' + @numero, 500);
		EXEC dbo.uspRifiutiMovimenti_ins_DaDiwass
			@IdSessione = @IdSessione,
			@IdRegistro = @IdRegistro,
			@IdOperazione = @IdOperazione,
			@Documento = 'D',
			@IdDocumento = @Id,
			@IdAzienda = @idAzienda,
			@Ruoli = @ruoli,
			@DataSpedizione = @dataSpedizione,
			@Quantita = @quantita,
			@UnitaQuantita = @unitaQuantita,
			@IdEer = @idEer,
			@IdAttivita = @idAttivita,
			@Descrizione = @descrizione,
			@Note = @note;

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