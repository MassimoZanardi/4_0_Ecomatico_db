SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Importa notifiche e documenti di movimento (Allegato I-B) letti da DIWASS dalla sincronizzazione dell'hub
-- ([1_0_diwass]..tblNotifiche e tblMovimenti, JSON NotificaLetta e MovimentoLetto) per le aziende del dominio della
-- sessione associate a una credenziale (Diwass > Aziende). Un movimento si importa per ogni azienda che vi compare con
-- un suo operatore (sedi interne collegate in Diwass > Operatori): nella notifica come notificatore, produttore,
-- destinatario o impianto, oppure tra i trasportatori del movimento. Solo i documenti letti dall'hub dopo l'ultima
-- importazione (DataLettura); un movimento si rilegge anche quando cambia la sua notifica. @Numero = un solo movimento.
-- In sola lettura: dati, soggetti e certificati sono sempre quelli di DIWASS. Regole in docs/regole/diwass.md (D9)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_upd_Sincronizza]
	@IdSessione CHAR(16) = NULL,
	@Numero VARCHAR(50) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Numero = NULLIF(LTRIM(RTRIM(@Numero)), '');

		IF @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @IdSessione non può essere vuoto';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sulla funzione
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

		DECLARE @idDominio CHAR(16) = (
			SELECT IdDominio
			FROM dbo.tblSessioni
			WHERE Id = @IdSessione);

		-- Credenziali del dominio con le aziende associate
		CREATE TABLE #cred (
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL,
			IdDiwass CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL
		);

		INSERT INTO #cred (IdAziendaInterna, IdDiwass)
		SELECT ca.IdAziendaInterna, c.IdDiwass
		FROM
			dbo.tblDiwassCredenziali c
			INNER JOIN dbo.tblDiwassCredenzialiAziende ca ON c.Id = ca.IdCredenziale
		WHERE
			c.IdDominio = @idDominio
			AND c.Lock = 0
			AND c.IdDiwass IS NOT NULL;

		-- Movimenti e notifiche dell'hub per quelle aziende
		CREATE TABLE #mov (
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL,
			Numero VARCHAR(50) COLLATE DATABASE_DEFAULT NOT NULL,
			NumeroNotifica VARCHAR(50) COLLATE DATABASE_DEFAULT NOT NULL,
			Documento NVARCHAR(MAX) COLLATE DATABASE_DEFAULT NOT NULL,
			DataLettura DATETIME2(0) NOT NULL,
			Id CHAR(16) COLLATE DATABASE_DEFAULT NULL,
			Nuovo BIT NOT NULL DEFAULT (0),
			Cambiato BIT NOT NULL DEFAULT (0),
			Ruoli VARCHAR(10) COLLATE DATABASE_DEFAULT NULL
		);

		INSERT INTO #mov (IdAziendaInterna, Numero, NumeroNotifica, Documento, DataLettura)
		SELECT c.IdAziendaInterna, h.Numero, h.NumeroNotifica, h.Documento, h.DataLettura
		FROM
			#cred c
			INNER JOIN [1_0_diwass]..tblMovimenti h ON c.IdDiwass = h.IdCredenziale COLLATE DATABASE_DEFAULT
		WHERE
			@Numero IS NULL
			OR h.Numero COLLATE DATABASE_DEFAULT = @Numero;

		CREATE TABLE #not (
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL,
			Numero VARCHAR(50) COLLATE DATABASE_DEFAULT NOT NULL,
			Documento NVARCHAR(MAX) COLLATE DATABASE_DEFAULT NOT NULL,
			DataLettura DATETIME2(0) NOT NULL,
			Id CHAR(16) COLLATE DATABASE_DEFAULT NULL,
			Nuovo BIT NOT NULL DEFAULT (0),
			Cambiata BIT NOT NULL DEFAULT (0),
			Ruoli VARCHAR(10) COLLATE DATABASE_DEFAULT NULL
		);

		INSERT INTO #not (IdAziendaInterna, Numero, Documento, DataLettura)
		SELECT c.IdAziendaInterna, h.Numero, h.Documento, h.DataLettura
		FROM
			#cred c
			INNER JOIN [1_0_diwass]..tblNotifiche h ON c.IdDiwass = h.IdCredenziale COLLATE DATABASE_DEFAULT
		WHERE
			@Numero IS NULL
			OR EXISTS ( SELECT 1 FROM #mov m WHERE m.IdAziendaInterna = c.IdAziendaInterna AND m.NumeroNotifica = h.Numero COLLATE DATABASE_DEFAULT );

		-- Già importati: Id; da rileggere se l'hub li ha letti dopo l'ultima importazione. Un movimento si rilegge anche
		-- quando cambia la sua notifica (soggetti e ruoli vengono da lì)
		UPDATE n
		SET
			Id = x.Id,
			Cambiata = IIF(x.DataLettura IS NULL OR x.DataLettura < n.DataLettura, 1, 0)
		FROM
			#not n
			INNER JOIN dbo.tblDiwassNotifiche x ON n.Numero = x.Numero AND n.IdAziendaInterna = x.IdAziendaInterna;
		UPDATE #not
		SET Cambiata = 1
		WHERE Id IS NULL;

		UPDATE m
		SET
			Id = x.Id,
			Cambiato = IIF(x.DataLettura IS NULL OR x.DataLettura < m.DataLettura, 1, 0)
		FROM
			#mov m
			INNER JOIN dbo.tblDiwassMovimenti x ON m.Numero = x.Numero AND m.IdAziendaInterna = x.IdAziendaInterna;
		UPDATE m
		SET Cambiato = 1
		FROM #mov m
		WHERE
			m.Id IS NULL
			OR @Numero IS NOT NULL
			OR EXISTS ( SELECT 1 FROM #not n WHERE n.IdAziendaInterna = m.IdAziendaInterna AND n.Numero = m.NumeroNotifica AND n.Cambiata = 1 );

		-- Restano i movimenti da rileggere (con la notifica presente nell'hub) e le loro notifiche
		DELETE m
		FROM #mov m
		WHERE
			m.Cambiato = 0
			OR NOT EXISTS ( SELECT 1 FROM #not n WHERE n.IdAziendaInterna = m.IdAziendaInterna AND n.Numero = m.NumeroNotifica );
		DELETE n
		FROM #not n
		WHERE
			n.Cambiata = 0
			AND NOT EXISTS ( SELECT 1 FROM #mov m WHERE m.IdAziendaInterna = n.IdAziendaInterna AND m.NumeroNotifica = n.Numero );

		-- Soggetti delle notifiche e trasportatori dei movimenti
		CREATE TABLE #sog (
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL,
			Numero VARCHAR(50) COLLATE DATABASE_DEFAULT NOT NULL,
			Ruolo CHAR(1) COLLATE DATABASE_DEFAULT NOT NULL,
			Pos TINYINT NOT NULL,
			OperatorInternalId BIGINT NULL,
			Nome NVARCHAR(250) COLLATE DATABASE_DEFAULT NULL,
			Indirizzo NVARCHAR(500) COLLATE DATABASE_DEFAULT NULL,
			Paese CHAR(2) COLLATE DATABASE_DEFAULT NULL,
			ContattoNome NVARCHAR(100) COLLATE DATABASE_DEFAULT NULL,
			ContattoTelefono VARCHAR(50) COLLATE DATABASE_DEFAULT NULL,
			ContattoEmail VARCHAR(100) COLLATE DATABASE_DEFAULT NULL,
			MezzoTrasporto CHAR(1) COLLATE DATABASE_DEFAULT NULL,
			ImpiantoIntermedio BIT NULL,
			IdSede CHAR(16) COLLATE DATABASE_DEFAULT NULL,
			DellAzienda BIT NOT NULL DEFAULT (0)
		);

		-- Ruolo M = trasportatore del movimento (Numero = numero del movimento)
		INSERT INTO #sog (IdAziendaInterna, Numero, Ruolo, Pos, OperatorInternalId, Nome, Indirizzo, Paese, ContattoNome, ContattoTelefono, ContattoEmail, MezzoTrasporto, ImpiantoIntermedio)
		SELECT n.IdAziendaInterna, n.Numero, j.Ruolo, j.Pos, j.OperatorInternalId, LEFT(j.Nome, 250), LEFT(j.Indirizzo, 500), j.Paese, LEFT(j.ContattoNome, 100), LEFT(j.ContattoTelefono, 50), LEFT(j.ContattoEmail, 100), j.MezzoTrasporto, j.ImpiantoIntermedio
		FROM
			#not n
			CROSS APPLY OPENJSON(n.Documento, '$.soggetti')
			WITH (
				Ruolo CHAR(1) '$.ruolo',
				Pos TINYINT '$.pos',
				OperatorInternalId BIGINT '$.operatorInternalId',
				Nome NVARCHAR(500) '$.nome',
				Indirizzo NVARCHAR(1000) '$.indirizzo',
				Paese CHAR(2) '$.paese',
				ContattoNome NVARCHAR(200) '$.contattoNome',
				ContattoTelefono NVARCHAR(100) '$.contattoTelefono',
				ContattoEmail NVARCHAR(200) '$.contattoEmail',
				MezzoTrasporto CHAR(1) '$.mezzoTrasporto',
				ImpiantoIntermedio BIT '$.impiantoIntermedio'
			) j
		WHERE
			j.Ruolo IN ('N', 'P', 'D', 'I', 'T')
			AND j.Pos IS NOT NULL;

		INSERT INTO #sog (IdAziendaInterna, Numero, Ruolo, Pos, OperatorInternalId, Nome, Indirizzo, Paese, ContattoNome, ContattoTelefono, ContattoEmail, MezzoTrasporto)
		SELECT m.IdAziendaInterna, m.Numero, 'M', j.Pos, j.OperatorInternalId, LEFT(j.Nome, 250), LEFT(j.Indirizzo, 500), j.Paese, LEFT(j.ContattoNome, 100), LEFT(j.ContattoTelefono, 50), LEFT(j.ContattoEmail, 100), j.MezzoTrasporto
		FROM
			#mov m
			CROSS APPLY OPENJSON(m.Documento, '$.trasportatori')
			WITH (
				Pos TINYINT '$.pos',
				OperatorInternalId BIGINT '$.operatorInternalId',
				Nome NVARCHAR(500) '$.nome',
				Indirizzo NVARCHAR(1000) '$.indirizzo',
				Paese CHAR(2) '$.paese',
				ContattoNome NVARCHAR(200) '$.contattoNome',
				ContattoTelefono NVARCHAR(100) '$.contattoTelefono',
				ContattoEmail NVARCHAR(200) '$.contattoEmail',
				MezzoTrasporto CHAR(1) '$.mezzoTrasporto'
			) j
		WHERE j.Pos IS NOT NULL;

		-- Soggetto dell'azienda: operatore di una sua sede interna; sede in anagrafica dell'azienda con lo stesso
		-- operatore (prima le interne)
		UPDATE s
		SET DellAzienda = 1
		FROM #sog s
		WHERE EXISTS ( SELECT 1 FROM dbo.tblDiwassOperatori o INNER JOIN dbo.tblSedi x ON o.Id = x.Id WHERE o.OperatorInternalId = s.OperatorInternalId AND x.InternaEsterna = 'I' AND x.IdAziendaInterna = s.IdAziendaInterna );

		UPDATE s
		SET IdSede = ( SELECT TOP 1 o.Id FROM dbo.tblDiwassOperatori o INNER JOIN dbo.tblSedi x ON o.Id = x.Id WHERE o.OperatorInternalId = s.OperatorInternalId AND x.IdAziendaInterna = s.IdAziendaInterna AND x.Lock = 0 ORDER BY IIF(x.InternaEsterna = 'I', 0, 1), x.Id )
		FROM #sog s
		WHERE s.OperatorInternalId IS NOT NULL;

		-- Ruoli dell'azienda nella notifica e nel movimento: trasportatore se è tra i trasportatori del movimento (o, se
		-- il movimento non li indica, della notifica)
		UPDATE n
		SET Ruoli = ( SELECT STRING_AGG(r.Ruolo, '') WITHIN GROUP (ORDER BY CHARINDEX(r.Ruolo, 'NPDIT')) FROM ( SELECT DISTINCT s.Ruolo FROM #sog s WHERE s.IdAziendaInterna = n.IdAziendaInterna AND s.Numero = n.Numero AND s.Ruolo <> 'M' AND s.DellAzienda = 1 ) r )
		FROM #not n;

		UPDATE m
		SET Ruoli = NULLIF(REPLACE(ISNULL(n.Ruoli, ''), 'T', '') + IIF(EXISTS ( SELECT 1 FROM #sog s WHERE s.IdAziendaInterna = m.IdAziendaInterna AND s.Numero = m.Numero AND s.Ruolo = 'M' AND s.DellAzienda = 1 ) OR ( NOT EXISTS ( SELECT 1 FROM #sog s WHERE s.IdAziendaInterna = m.IdAziendaInterna AND s.Numero = m.Numero AND s.Ruolo = 'M' ) AND ISNULL(n.Ruoli, '') LIKE '%T%' ), 'T', ''), '')
		FROM
			#mov m
			INNER JOIN #not n ON m.IdAziendaInterna = n.IdAziendaInterna AND m.NumeroNotifica = n.Numero;

		-- Un movimento nuovo senza l'azienda è di un'altra azienda della stessa credenziale; una notifica nuova si importa
		-- solo con almeno un movimento dell'azienda
		DELETE #mov
		WHERE
			Id IS NULL
			AND Ruoli IS NULL;
		DELETE n
		FROM #not n
		WHERE
			n.Id IS NULL
			AND NOT EXISTS ( SELECT 1 FROM #mov m WHERE m.IdAziendaInterna = n.IdAziendaInterna AND m.NumeroNotifica = n.Numero );

		-- Certificati dei movimenti
		CREATE TABLE #conf (
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL,
			Numero VARCHAR(50) COLLATE DATABASE_DEFAULT NOT NULL,
			Tipo CHAR(1) COLLATE DATABASE_DEFAULT NOT NULL,
			Pos TINYINT NOT NULL,
			NumeroConferma VARCHAR(50) COLLATE DATABASE_DEFAULT NULL,
			OperatorInternalId BIGINT NULL,
			Data DATE NULL,
			MezzoTrasporto CHAR(1) COLLATE DATABASE_DEFAULT NULL,
			Targhe VARCHAR(200) COLLATE DATABASE_DEFAULT NULL,
			UnitaQuantita CHAR(1) COLLATE DATABASE_DEFAULT NULL,
			QuantitaAccettata DECIMAL(18, 5) NULL,
			QuantitaRespinta DECIMAL(18, 5) NULL,
			MotivoRespingimento NVARCHAR(500) COLLATE DATABASE_DEFAULT NULL,
			QuantitaRiutilizzo DECIMAL(18, 5) NULL,
			QuantitaRecupero DECIMAL(18, 5) NULL,
			QuantitaSmaltimento DECIMAL(18, 5) NULL,
			Operazioni VARCHAR(50) COLLATE DATABASE_DEFAULT NULL,
			DataPrevistaTrattamento DATE NULL,
			ImpiantoIntermedio BIT NULL,
			Descrizione NVARCHAR(500) COLLATE DATABASE_DEFAULT NULL,
			ContattoNome NVARCHAR(100) COLLATE DATABASE_DEFAULT NULL,
			ContattoTelefono VARCHAR(50) COLLATE DATABASE_DEFAULT NULL,
			ContattoEmail VARCHAR(100) COLLATE DATABASE_DEFAULT NULL,
			FirmaNome NVARCHAR(100) COLLATE DATABASE_DEFAULT NULL,
			FirmaRuolo NVARCHAR(100) COLLATE DATABASE_DEFAULT NULL,
			FirmaData DATETIME2(0) NULL,
			FirmaEmail VARCHAR(100) COLLATE DATABASE_DEFAULT NULL
		);

		INSERT INTO #conf (IdAziendaInterna, Numero, Tipo, Pos, NumeroConferma, OperatorInternalId, Data, MezzoTrasporto, Targhe, UnitaQuantita, QuantitaAccettata, QuantitaRespinta, MotivoRespingimento, QuantitaRiutilizzo, QuantitaRecupero, QuantitaSmaltimento, Operazioni, DataPrevistaTrattamento, ImpiantoIntermedio, Descrizione, ContattoNome, ContattoTelefono, ContattoEmail, FirmaNome, FirmaRuolo, FirmaData, FirmaEmail)
		SELECT
			m.IdAziendaInterna,
			m.Numero,
			j.Tipo,
			ROW_NUMBER() OVER (PARTITION BY m.IdAziendaInterna, m.Numero, j.Tipo ORDER BY j.Data, j.Numero),
			LEFT(j.Numero, 50),
			j.OperatorInternalId,
			j.Data,
			j.MezzoTrasporto,
			LEFT(j.Targhe, 200),
			IIF(j.UnitaQuantita IN ('T', 'M'), j.UnitaQuantita, NULL),
			j.QuantitaAccettata,
			j.QuantitaRespinta,
			LEFT(j.MotivoRespingimento, 500),
			j.QuantitaRiutilizzo,
			j.QuantitaRecupero,
			j.QuantitaSmaltimento,
			LEFT(j.Operazioni, 50),
			j.DataPrevistaTrattamento,
			j.ImpiantoIntermedio,
			LEFT(j.Descrizione, 500),
			LEFT(j.ContattoNome, 100),
			LEFT(j.ContattoTelefono, 50),
			LEFT(j.ContattoEmail, 100),
			LEFT(j.FirmaNome, 100),
			LEFT(j.FirmaRuolo, 100),
			-- Ora italiana dell'autenticazione (DIWASS la dà con il fuso)
			CAST(SWITCHOFFSET(j.FirmaData, DATEPART(TZOFFSET, SYSDATETIMEOFFSET())) AS DATETIME2(0)),
			LEFT(j.FirmaEmail, 100)
		FROM
			#mov m
			CROSS APPLY OPENJSON(m.Documento, '$.conferme')
			WITH (
				Tipo CHAR(1) '$.tipo',
				Numero NVARCHAR(100) '$.numero',
				OperatorInternalId BIGINT '$.operatorInternalId',
				Data DATE '$.data',
				MezzoTrasporto CHAR(1) '$.mezzoTrasporto',
				Targhe NVARCHAR(400) '$.targhe',
				UnitaQuantita CHAR(1) '$.unitaQuantita',
				QuantitaAccettata DECIMAL(18, 5) '$.quantitaAccettata',
				QuantitaRespinta DECIMAL(18, 5) '$.quantitaRespinta',
				MotivoRespingimento NVARCHAR(1000) '$.motivoRespingimento',
				QuantitaRiutilizzo DECIMAL(18, 5) '$.quantitaRiutilizzo',
				QuantitaRecupero DECIMAL(18, 5) '$.quantitaRecupero',
				QuantitaSmaltimento DECIMAL(18, 5) '$.quantitaSmaltimento',
				Operazioni NVARCHAR(100) '$.operazioni',
				DataPrevistaTrattamento DATE '$.dataPrevistaTrattamento',
				ImpiantoIntermedio BIT '$.impiantoIntermedio',
				Descrizione NVARCHAR(1000) '$.descrizione',
				ContattoNome NVARCHAR(200) '$.contattoNome',
				ContattoTelefono NVARCHAR(100) '$.contattoTelefono',
				ContattoEmail NVARCHAR(200) '$.contattoEmail',
				FirmaNome NVARCHAR(200) '$.firmaNome',
				FirmaRuolo NVARCHAR(200) '$.firmaRuolo',
				FirmaData DATETIMEOFFSET(0) '$.firmaData',
				FirmaEmail NVARCHAR(200) '$.firmaEmail'
			) j
		WHERE j.Tipo IN ('T', 'D', 'I', 'C');

		-- Id dei documenti nuovi (uspId_get FUORI dalla transazione)
		DECLARE @idNuovo CHAR(16);
		DECLARE @numeroNuovo VARCHAR(50);
		DECLARE @aziendaNuovo CHAR(16);
		DECLARE nuovi CURSOR LOCAL FAST_FORWARD FOR
		SELECT 'N', Numero, IdAziendaInterna
		FROM #not
		WHERE Id IS NULL
		UNION ALL
		SELECT 'M', Numero, IdAziendaInterna
		FROM #mov
		WHERE Id IS NULL;
		DECLARE @tipoNuovo CHAR(1);
		OPEN nuovi;
		FETCH NEXT
		FROM nuovi INTO @tipoNuovo, @numeroNuovo, @aziendaNuovo;
		WHILE @@FETCH_STATUS = 0
		BEGIN
			SET @idNuovo = NULL;
			EXEC dbo.uspId_get @IdSessione = @IdSessione, @Id = @idNuovo OUTPUT;
			IF @tipoNuovo = 'N'
				UPDATE #not
				SET
					Id = @idNuovo,
					Nuovo = 1
				WHERE
					Numero = @numeroNuovo
					AND IdAziendaInterna = @aziendaNuovo;
			ELSE
				UPDATE #mov
				SET
					Id = @idNuovo,
					Nuovo = 1
				WHERE
					Numero = @numeroNuovo
					AND IdAziendaInterna = @aziendaNuovo;
			FETCH NEXT
			FROM nuovi INTO @tipoNuovo, @numeroNuovo, @aziendaNuovo;
		END
		CLOSE nuovi;
		DEALLOCATE nuovi;

		-- Dati delle notifiche
		CREATE TABLE #datiNot (
			Id CHAR(16) COLLATE DATABASE_DEFAULT PRIMARY KEY,
			Nuovo BIT,
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT,
			Numero VARCHAR(50) COLLATE DATABASE_DEFAULT,
			Stato VARCHAR(20) COLLATE DATABASE_DEFAULT,
			DataPresentazione DATE,
			TipoDestinazione CHAR(1) COLLATE DATABASE_DEFAULT,
			NumeroSpedizioni INT,
			Quantita DECIMAL(18, 5),
			UnitaQuantita CHAR(1) COLLATE DATABASE_DEFAULT,
			PeriodoDal DATE,
			PeriodoAl DATE,
			IdEer CHAR(6) COLLATE DATABASE_DEFAULT,
			Descrizione VARCHAR(500) COLLATE DATABASE_DEFAULT,
			Operazioni VARCHAR(100) COLLATE DATABASE_DEFAULT,
			ListaCodice VARCHAR(10) COLLATE DATABASE_DEFAULT,
			Codice NVARCHAR(20) COLLATE DATABASE_DEFAULT,
			CodiceDoganale VARCHAR(50) COLLATE DATABASE_DEFAULT,
			LuogoPartenza VARCHAR(300) COLLATE DATABASE_DEFAULT,
			IdNazioneSpedizione CHAR(3) COLLATE DATABASE_DEFAULT,
			IdNazioneDestinazione CHAR(3) COLLATE DATABASE_DEFAULT,
			AutoritaSpedizione VARCHAR(20) COLLATE DATABASE_DEFAULT,
			AutoritaDestinazione VARCHAR(20) COLLATE DATABASE_DEFAULT,
			Ruoli VARCHAR(10) COLLATE DATABASE_DEFAULT,
			DataLettura DATETIME2(0)
		);

		INSERT INTO #datiNot
		SELECT
			n.Id,
			n.Nuovo,
			n.IdAziendaInterna,
			n.Numero,
			j.Stato,
			j.DataPresentazione,
			IIF(j.TipoDestinazione IN ('R', 'D'), j.TipoDestinazione, NULL),
			j.NumeroSpedizioni,
			j.Quantita,
			IIF(j.UnitaQuantita IN ('T', 'M'), j.UnitaQuantita, NULL),
			j.PeriodoDal,
			j.PeriodoAl,
			e.Id,
			LEFT(j.Descrizione, 500),
			LEFT(j.Operazioni, 100),
			LEFT(j.ListaCodice, 10),
			LEFT(j.Codice, 20),
			LEFT(j.CodiceDoganale, 50),
			LEFT(j.LuogoPartenza, 300),
			n1.Id,
			n2.Id,
			LEFT(j.AutoritaSpedizione, 20),
			LEFT(j.AutoritaDestinazione, 20),
			n.Ruoli,
			n.DataLettura
		FROM
			#not n
			CROSS APPLY OPENJSON(n.Documento)
			WITH (
				Stato VARCHAR(20) '$.stato',
				DataPresentazione DATE '$.dataPresentazione',
				TipoDestinazione CHAR(1) '$.tipoDestinazione',
				NumeroSpedizioni INT '$.numeroSpedizioni',
				Quantita DECIMAL(18, 5) '$.quantita',
				UnitaQuantita CHAR(1) '$.unitaQuantita',
				PeriodoDal DATE '$.periodoDal',
				PeriodoAl DATE '$.periodoAl',
				Eer NVARCHAR(20) '$.eer',
				Descrizione NVARCHAR(1000) '$.descrizione',
				Operazioni NVARCHAR(200) '$.operazioni',
				ListaCodice NVARCHAR(20) '$.listaCodice',
				Codice NVARCHAR(40) '$.codice',
				CodiceDoganale NVARCHAR(100) '$.codiceDoganale',
				LuogoPartenza NVARCHAR(600) '$.luogoPartenza',
				PaeseSpedizione VARCHAR(10) '$.paeseSpedizione',
				PaeseDestinazione VARCHAR(10) '$.paeseDestinazione',
				AutoritaSpedizione NVARCHAR(40) '$.autoritaSpedizione',
				AutoritaDestinazione NVARCHAR(40) '$.autoritaDestinazione'
			) j
			LEFT JOIN dbo.tblRifiutiEer e ON REPLACE(REPLACE(j.Eer, ' ', ''), '*', '') = e.Id
			LEFT JOIN dbo.tblNazioni n1 ON j.PaeseSpedizione = n1.Id
			LEFT JOIN dbo.tblNazioni n2 ON j.PaeseDestinazione = n2.Id;

		-- Dati dei movimenti
		CREATE TABLE #datiMov (
			Id CHAR(16) COLLATE DATABASE_DEFAULT PRIMARY KEY,
			Nuovo BIT,
			IdNotifica CHAR(16) COLLATE DATABASE_DEFAULT,
			IdAziendaInterna CHAR(16) COLLATE DATABASE_DEFAULT,
			Numero VARCHAR(50) COLLATE DATABASE_DEFAULT,
			Stato VARCHAR(20) COLLATE DATABASE_DEFAULT,
			NumeroProgressivo INT,
			DataInizio DATE,
			Quantita DECIMAL(18, 5),
			UnitaQuantita CHAR(1) COLLATE DATABASE_DEFAULT,
			Contenitore VARCHAR(100) COLLATE DATABASE_DEFAULT,
			Imballaggi VARCHAR(50) COLLATE DATABASE_DEFAULT,
			Colli INT,
			Ruoli VARCHAR(10) COLLATE DATABASE_DEFAULT,
			DataLettura DATETIME2(0)
		);

		INSERT INTO #datiMov
		SELECT
			m.Id,
			m.Nuovo,
			n.Id,
			m.IdAziendaInterna,
			m.Numero,
			j.Stato,
			j.NumeroProgressivo,
			j.DataInizio,
			j.Quantita,
			IIF(j.UnitaQuantita IN ('T', 'M'), j.UnitaQuantita, NULL),
			LEFT(j.Contenitore, 100),
			LEFT(j.Imballaggi, 50),
			j.Colli,
			m.Ruoli,
			m.DataLettura
		FROM
			#mov m
			INNER JOIN #not n ON m.IdAziendaInterna = n.IdAziendaInterna AND m.NumeroNotifica = n.Numero
			CROSS APPLY OPENJSON(m.Documento)
			WITH (
				Stato VARCHAR(20) '$.stato',
				NumeroProgressivo INT '$.numeroProgressivo',
				DataInizio DATE '$.dataInizio',
				Quantita DECIMAL(18, 5) '$.quantita',
				UnitaQuantita CHAR(1) '$.unitaQuantita',
				Contenitore NVARCHAR(200) '$.contenitore',
				Imballaggi NVARCHAR(100) '$.imballaggi',
				Colli INT '$.colli'
			) j;

		BEGIN TRANSACTION;
			UPDATE x
			SET
				Stato = d.Stato,
				DataStato = IIF(ISNULL(d.Stato, '') = ISNULL(x.Stato, ''), x.DataStato, GETDATE()),
				DataPresentazione = d.DataPresentazione,
				TipoDestinazione = d.TipoDestinazione,
				NumeroSpedizioni = d.NumeroSpedizioni,
				Quantita = d.Quantita,
				UnitaQuantita = d.UnitaQuantita,
				PeriodoDal = d.PeriodoDal,
				PeriodoAl = d.PeriodoAl,
				IdEer = d.IdEer,
				Descrizione = d.Descrizione,
				Operazioni = d.Operazioni,
				ListaCodice = d.ListaCodice,
				Codice = d.Codice,
				CodiceDoganale = d.CodiceDoganale,
				LuogoPartenza = d.LuogoPartenza,
				IdNazioneSpedizione = d.IdNazioneSpedizione,
				IdNazioneDestinazione = d.IdNazioneDestinazione,
				AutoritaSpedizione = d.AutoritaSpedizione,
				AutoritaDestinazione = d.AutoritaDestinazione,
				Ruoli = d.Ruoli,
				DataLettura = d.DataLettura
			FROM
				dbo.tblDiwassNotifiche x
				INNER JOIN #datiNot d ON x.Id = d.Id
			WHERE d.Nuovo = 0;

			INSERT INTO dbo.tblDiwassNotifiche (Id, IdAziendaInterna, Numero, Stato, DataStato, DataPresentazione, TipoDestinazione, NumeroSpedizioni, Quantita, UnitaQuantita, PeriodoDal, PeriodoAl, IdEer, Descrizione, Operazioni, ListaCodice, Codice, CodiceDoganale, LuogoPartenza, IdNazioneSpedizione, IdNazioneDestinazione, AutoritaSpedizione, AutoritaDestinazione, Ruoli, DataLettura)
			SELECT d.Id, d.IdAziendaInterna, d.Numero, d.Stato, GETDATE(), d.DataPresentazione, d.TipoDestinazione, d.NumeroSpedizioni, d.Quantita, d.UnitaQuantita, d.PeriodoDal, d.PeriodoAl, d.IdEer, d.Descrizione, d.Operazioni, d.ListaCodice, d.Codice, d.CodiceDoganale, d.LuogoPartenza, d.IdNazioneSpedizione, d.IdNazioneDestinazione, d.AutoritaSpedizione, d.AutoritaDestinazione, d.Ruoli, d.DataLettura
			FROM #datiNot d
			WHERE d.Nuovo = 1;

			DELETE x
			FROM
				dbo.tblDiwassNotificheSoggetti x
				INNER JOIN #datiNot d ON x.Id = d.Id;

			INSERT INTO dbo.tblDiwassNotificheSoggetti (Id, Ruolo, Pos, IdSede, OperatorInternalId, Nome, Indirizzo, Paese, ContattoNome, ContattoTelefono, ContattoEmail, MezzoTrasporto, ImpiantoIntermedio)
			SELECT d.Id, s.Ruolo, s.Pos, s.IdSede, s.OperatorInternalId, s.Nome, s.Indirizzo, s.Paese, s.ContattoNome, s.ContattoTelefono, s.ContattoEmail, s.MezzoTrasporto, s.ImpiantoIntermedio
			FROM
				#sog s
				INNER JOIN #datiNot d ON s.Numero = d.Numero AND s.IdAziendaInterna = d.IdAziendaInterna
			WHERE s.Ruolo <> 'M';

			UPDATE x
			SET
				IdNotifica = d.IdNotifica,
				Stato = d.Stato,
				DataStato = IIF(ISNULL(d.Stato, '') = ISNULL(x.Stato, ''), x.DataStato, GETDATE()),
				NumeroProgressivo = d.NumeroProgressivo,
				DataInizio = d.DataInizio,
				Quantita = d.Quantita,
				UnitaQuantita = d.UnitaQuantita,
				Contenitore = d.Contenitore,
				Imballaggi = d.Imballaggi,
				Colli = d.Colli,
				Ruoli = d.Ruoli,
				DataLettura = d.DataLettura
			FROM
				dbo.tblDiwassMovimenti x
				INNER JOIN #datiMov d ON x.Id = d.Id
			WHERE d.Nuovo = 0;

			INSERT INTO dbo.tblDiwassMovimenti (Id, IdNotifica, IdAziendaInterna, Numero, Stato, DataStato, NumeroProgressivo, DataInizio, Quantita, UnitaQuantita, Contenitore, Imballaggi, Colli, Ruoli, DataLettura)
			SELECT d.Id, d.IdNotifica, d.IdAziendaInterna, d.Numero, d.Stato, GETDATE(), d.NumeroProgressivo, d.DataInizio, d.Quantita, d.UnitaQuantita, d.Contenitore, d.Imballaggi, d.Colli, d.Ruoli, d.DataLettura
			FROM #datiMov d
			WHERE d.Nuovo = 1;

			DELETE x
			FROM
				dbo.tblDiwassMovimentiTrasportatori x
				INNER JOIN #datiMov d ON x.Id = d.Id;

			INSERT INTO dbo.tblDiwassMovimentiTrasportatori (Id, Pos, IdSede, OperatorInternalId, Nome, Indirizzo, Paese, ContattoNome, ContattoTelefono, ContattoEmail, MezzoTrasporto)
			SELECT d.Id, s.Pos, s.IdSede, s.OperatorInternalId, s.Nome, s.Indirizzo, s.Paese, s.ContattoNome, s.ContattoTelefono, s.ContattoEmail, s.MezzoTrasporto
			FROM
				#sog s
				INNER JOIN #datiMov d ON s.Numero = d.Numero AND s.IdAziendaInterna = d.IdAziendaInterna
			WHERE s.Ruolo = 'M';

			DELETE x
			FROM
				dbo.tblDiwassMovimentiConferme x
				INNER JOIN #datiMov d ON x.Id = d.Id;

			INSERT INTO dbo.tblDiwassMovimentiConferme (Id, Tipo, Pos, Numero, OperatorInternalId, Data, MezzoTrasporto, Targhe, UnitaQuantita, QuantitaAccettata, QuantitaRespinta, MotivoRespingimento, QuantitaRiutilizzo, QuantitaRecupero, QuantitaSmaltimento, Operazioni, DataPrevistaTrattamento, ImpiantoIntermedio, Descrizione, ContattoNome, ContattoTelefono, ContattoEmail, FirmaNome, FirmaRuolo, FirmaData, FirmaEmail)
			SELECT d.Id, c.Tipo, c.Pos, c.NumeroConferma, c.OperatorInternalId, c.Data, c.MezzoTrasporto, c.Targhe, c.UnitaQuantita, c.QuantitaAccettata, c.QuantitaRespinta, c.MotivoRespingimento, c.QuantitaRiutilizzo, c.QuantitaRecupero, c.QuantitaSmaltimento, c.Operazioni, c.DataPrevistaTrattamento, c.ImpiantoIntermedio, c.Descrizione, c.ContattoNome, c.ContattoTelefono, c.ContattoEmail, c.FirmaNome, c.FirmaRuolo, c.FirmaData, c.FirmaEmail
			FROM
				#conf c
				INNER JOIN #datiMov d ON c.Numero = d.Numero AND c.IdAziendaInterna = d.IdAziendaInterna;
		COMMIT TRANSACTION;

		SELECT ReturnValue = COUNT(*)
		FROM #datiMov;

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
