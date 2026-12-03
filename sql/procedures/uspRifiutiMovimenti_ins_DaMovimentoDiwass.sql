SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Crea la bozza (Lock = 2) di una registrazione dai dati di un documento di movimento DIWASS (Allegato I-B) dell'azienda
-- del contesto (Diwass > Documenti di movimento, Azioni > Registra nel registro; docs/regole/diwass.md D9), con le
-- stesse regole della registrazione da Allegato VII (D8): qui i controlli sul documento e i suoi soggetti e passaggi,
-- il resto nella parte comune uspRifiutiMovimenti_ins_DaDiwass. Soggetti: notificatore, produttori, destinatario e
-- impianti dalla notifica, trasportatori dal movimento (o dalla notifica, se il movimento non li indica); la sede in
-- anagrafica dell'azienda collegata allo stesso operatore solo se è una. Dati: EER e descrizione della notifica,
-- quantità e data di inizio del movimento, operazione R/D dalla ricezione all'impianto o, se manca, la prima della
-- notifica. Documento di trasporto Allegato I-B (IdTrasportoTransfrontalieroTipo = 'M'), numero DIWASS nelle note del
-- movimento, registrazione collegata al documento (tblDiwassMovimenti.IdRegistrazione)
CREATE OR ALTER PROCEDURE [dbo].[uspRifiutiMovimenti_ins_DaMovimentoDiwass]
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

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');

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

		-- Permesso: documenti di movimento in lettura (le registrazioni in scrittura le controlla la parte comune)
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'DWM',
			@Permesso = @permesso OUTPUT;
		IF 1 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Documento di movimento dell'azienda del contesto, con la sua notifica
		DECLARE
			@idAzienda CHAR(16), @idNotifica CHAR(16), @numero VARCHAR(50), @stato VARCHAR(20), @ruoli VARCHAR(10),
			@dataInizio DATE, @quantita DECIMAL(18, 5), @unitaQuantita CHAR(1), @idEer CHAR(6), @descrizione VARCHAR(500),
			@operazioni VARCHAR(100), @idRegistrazioneEsistente CHAR(16);
		SELECT
			@idAzienda = m.IdAziendaInterna,
			@idNotifica = m.IdNotifica,
			@numero = m.Numero,
			@stato = m.Stato,
			@ruoli = ISNULL(m.Ruoli, ''),
			@dataInizio = m.DataInizio,
			@quantita = m.Quantita,
			@unitaQuantita = m.UnitaQuantita,
			@idEer = n.IdEer,
			@descrizione = n.Descrizione,
			@operazioni = n.Operazioni,
			@idRegistrazioneEsistente = m.IdRegistrazione
		FROM
			dbo.tblDiwassMovimenti m
			INNER JOIN dbo.tblDiwassNotifiche n ON m.IdNotifica = n.Id
			INNER JOIN dbo.tblSessioni e ON m.IdAziendaInterna = e.IdAzienda
		WHERE
			m.Id = @Id
			AND e.Id = @IdSessione;

		IF @idAzienda IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Documento di movimento non trovato nell''azienda del contesto';
			GOTO BRANCH_END;
		END
		IF @stato = 'CANCELLED'
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il documento di movimento è annullato su DIWASS: non si registra';
			GOTO BRANCH_END;
		END

		-- Una sola registrazione attiva per documento di movimento (una bozza abbandonata non conta)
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
			SET @returnMessage = 'Il documento di movimento ha già la registrazione n. ' + CAST(@esistenteNumero AS VARCHAR(10)) + ' del ' + CONVERT(VARCHAR(10), @esistenteData, 103);
			GOTO BRANCH_END;
		END

		-- Soggetti: dalla notifica, con i trasportatori del movimento al posto di quelli della notifica se ci sono
		DECLARE @trasportatoriMovimento BIT = 0;
		IF EXISTS (SELECT 1 FROM dbo.tblDiwassMovimentiTrasportatori WHERE Id = @Id)
			SET @trasportatoriMovimento = 1;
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
		-- Sede: l'unica sede dell'azienda collegata allo stesso operatore; con più sedi non si sceglie (NSedi > 1, la
		-- sceglie l'utente)
		INSERT INTO #diwassSoggetti (Ruolo, Pos, OperatorInternalId, Nome, MezzoTrasporto, IdSede, NSedi, DellAzienda)
		SELECT
			x.Ruolo,
			x.Pos,
			x.OperatorInternalId,
			ISNULL(IIF(sc.N = 1, sd.NomeCompleto, NULL), x.Nome),
			x.MezzoTrasporto,
			IIF(sc.N = 1, sc.IdUnico, NULL),
			sc.N,
			CAST(IIF(si.Id IS NULL, 0, 1) AS BIT)
		FROM
			(
				SELECT s.Ruolo, s.Pos, s.OperatorInternalId, s.Nome, s.MezzoTrasporto
				FROM dbo.tblDiwassNotificheSoggetti s
				WHERE
					s.Id = @idNotifica
					AND
						(
						s.Ruolo <> 'T'
						OR @trasportatoriMovimento = 0
						)
				UNION ALL
				SELECT 'T', t.Pos, t.OperatorInternalId, t.Nome, t.MezzoTrasporto
				FROM dbo.tblDiwassMovimentiTrasportatori t
				WHERE t.Id = @Id
			) x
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
					AND oz.OperatorInternalId = x.OperatorInternalId
			) sc
			LEFT JOIN dbo.tblSedi sd ON sd.Id = sc.IdUnico
			OUTER APPLY (
				SELECT TOP 1 z.Id
				FROM
					dbo.tblDiwassOperatori oz
					INNER JOIN dbo.tblSedi z ON oz.Id = z.Id
				WHERE
					oz.OperatorInternalId = x.OperatorInternalId
					AND z.InternaEsterna = 'I'
					AND z.IdAziendaInterna = @idAzienda
			) si;

		-- Passaggi confermati su DIWASS
		CREATE TABLE #diwassConferme (
			Tipo CHAR(1) COLLATE DATABASE_DEFAULT,
			OperatorInternalId BIGINT,
			Data DATE,
			QuantitaRespinta DECIMAL(18, 5)
		);
		INSERT INTO #diwassConferme (Tipo, OperatorInternalId, Data, QuantitaRespinta)
		SELECT k.Tipo, k.OperatorInternalId, k.Data, k.QuantitaRespinta
		FROM dbo.tblDiwassMovimentiConferme k
		WHERE k.Id = @Id;

		-- Operazione di recupero o smaltimento: quella della ricezione all'impianto o, se manca, la prima della notifica
		DECLARE @codiceAttivita VARCHAR(100);
		SELECT TOP 1 @codiceAttivita = k.Operazioni
		FROM dbo.tblDiwassMovimentiConferme k
		WHERE
			k.Id = @Id
			AND k.Tipo = 'I'
			AND NULLIF(k.Operazioni, '') IS NOT NULL
		ORDER BY k.Pos;
		SET @codiceAttivita = ISNULL(@codiceAttivita, @operazioni);
		SET @codiceAttivita = LTRIM(RTRIM(LEFT(@codiceAttivita, CHARINDEX(',', @codiceAttivita + ',') - 1)));
		DECLARE @idAttivita CHAR(2) = (
			SELECT TOP 1 a.Id
			FROM dbo.tblRifiutiAttivitaRecuperoSmaltimento a
			WHERE a.Codice = REPLACE(@codiceAttivita, ' ', '')
		);

		-- Registro, causale, soggetti, autorizzazioni, avvisi e bozza della registrazione: parte comune
		DECLARE @note VARCHAR(500) = LEFT('Allegato I-B ' + @numero, 500);
		EXEC dbo.uspRifiutiMovimenti_ins_DaDiwass
			@IdSessione = @IdSessione,
			@IdRegistro = @IdRegistro,
			@IdOperazione = @IdOperazione,
			@Documento = 'M',
			@IdDocumento = @Id,
			@IdAzienda = @idAzienda,
			@Ruoli = @ruoli,
			@DataSpedizione = @dataInizio,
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
