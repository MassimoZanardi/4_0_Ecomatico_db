/*
Deploy produzione 2026-12-10 - DIWASS: Allegati I-B letti da DIWASS e Registra nel registro

Rieseguibile. Da eseguire da SSMS (o sqlcmd -f 65001 -I -b) sul database 4_0_ecomatico, DOPO lo script del DB
1_0_diwass dello stesso giorno (deploy_produzione_2026-12-10_allegati_i_b.sql, tabelle tblNotifiche e tblMovimenti
lette dall'importazione) e PRIMA di pubblicare l'app con la pagina Diwass > Allegati I-B.

1. Struttura (tools/diwass_movimenti_struttura.sql): tabelle tblDiwassNotifiche, tblDiwassNotificheSoggetti,
   tblDiwassMovimenti, tblDiwassMovimentiTrasportatori, tblDiwassMovimentiConferme; funzione DWM nel modulo DWS,
   pagina DWM (allegati-i-b) e voce di menu AL5 dopo Allegati VII.
2. Funzioni ufnDiwassMovimenti_* e SP uspDiwassMovimenti_* (importazione, elenco, scheda, esportazione, Sincronizza).
3. Registra nel registro: uspRifiutiMovimenti_ins_DaDiwass (parte comune, nuova), uspRifiutiMovimenti_ins_DaMovimentoDiwass
   (nuova), uspRifiutiMovimenti_ins_DaAllegatoVii (riscritta sopra la parte comune, risultati invariati), select list
   di registri e causali.
4. Cancellazioni: uspRifiutiRegistrazioni_del e cascate di registri, movimenti e sedi tolgono il collegamento
   dall'Allegato I-B.
5. Credenziali DIWASS: uspDiwassCredenziali_upd scrive l'ambiente (@Produzione, dall'Ecomatico che salva) e
   uspDiwassCredenziali_get lo legge (campo DIWASS della scheda, regola D3.9).
Commit 9054ac0, 48a9cd1, 9186adf e seguenti; regole D9.6-D9.13 e D3.9 in docs/regole/diwass.md (repo app). In fondo la verifica.
*/

-- ===== tools\diwass_movimenti_struttura.sql
-- DIWASS: documenti di movimento (Allegato I-B, spedizioni con notifica), letti da DIWASS per registrarli nel registro
-- (2026-12-03, docs/regole/diwass.md D9). Prima va eseguito sul DB dell'hub
-- 1_0_diwass\tools\movimenti_sincronizzazione_struttura.sql (tblNotifiche e tblMovimenti dell'hub, lette da
-- uspDiwassMovimenti_upd_Sincronizza).
-- 1) tblDiwassNotifiche e tblDiwassNotificheSoggetti: notifiche (soggetti, rifiuto, operazioni) per azienda interna;
-- 2) tblDiwassMovimenti, tblDiwassMovimentiTrasportatori e tblDiwassMovimentiConferme: documenti di movimento con i
--    trasportatori previsti e i certificati (T presa in carico, D ricezione del destinatario, I ricezione
--    dell'impianto, C recupero o smaltimento completato), collegabili a una registrazione;
-- 3) funzione DWM (Allegati I-B DIWASS) nel modulo DWS, pagina e voce di menu Diwass > Allegati I-B (indirizzo
--    allegati-i-b), dopo Allegati VII.
-- Tutto in sola lettura: le righe le scrive solo l'importazione. Script idempotente.
SET NOCOUNT ON;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ===== 1. Notifiche
IF OBJECT_ID('dbo.tblDiwassNotifiche', 'U') IS NULL
BEGIN
	CREATE TABLE dbo.tblDiwassNotifiche (
		Id CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		IdAziendaInterna CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		Numero VARCHAR(50) COLLATE Latin1_General_CI_AS NOT NULL,
		Stato VARCHAR(20) COLLATE Latin1_General_CI_AS NULL,
		DataStato SMALLDATETIME NULL,
		DataPresentazione DATE NULL,
		TipoDestinazione CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		NumeroSpedizioni INT NULL,
		Quantita DECIMAL(18, 5) NULL,
		UnitaQuantita CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		PeriodoDal DATE NULL,
		PeriodoAl DATE NULL,
		IdEer CHAR(6) COLLATE Latin1_General_CI_AS NULL,
		Descrizione VARCHAR(500) COLLATE Latin1_General_CI_AS NULL,
		Operazioni VARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		ListaCodice VARCHAR(10) COLLATE Latin1_General_CI_AS NULL,
		Codice NVARCHAR(20) COLLATE Latin1_General_CI_AS NULL,
		CodiceDoganale VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		LuogoPartenza VARCHAR(300) COLLATE Latin1_General_CI_AS NULL,
		IdNazioneSpedizione CHAR(3) COLLATE Latin1_General_CI_AS NULL,
		IdNazioneDestinazione CHAR(3) COLLATE Latin1_General_CI_AS NULL,
		AutoritaSpedizione VARCHAR(20) COLLATE Latin1_General_CI_AS NULL,
		AutoritaDestinazione VARCHAR(20) COLLATE Latin1_General_CI_AS NULL,
		Ruoli VARCHAR(10) COLLATE Latin1_General_CI_AS NULL,
		DataLettura DATETIME2(0) NULL,
		CONSTRAINT PK_tblDiwassNotifiche PRIMARY KEY CLUSTERED (Id ASC),
		CONSTRAINT FK_tblDiwassNotifiche_tblSediInterne FOREIGN KEY (IdAziendaInterna) REFERENCES dbo.tblSediInterne (Id),
		CONSTRAINT FK_tblDiwassNotifiche_tblRifiutiEer FOREIGN KEY (IdEer) REFERENCES dbo.tblRifiutiEer (Id)
	);
	CREATE UNIQUE NONCLUSTERED INDEX IX_DiwassNotifiche_Numero ON dbo.tblDiwassNotifiche (IdAziendaInterna ASC, Numero ASC);
END
GO

IF OBJECT_ID('dbo.tblDiwassNotificheSoggetti', 'U') IS NULL
	CREATE TABLE dbo.tblDiwassNotificheSoggetti (
		Id CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		Ruolo CHAR(1) COLLATE Latin1_General_CI_AS NOT NULL,
		Pos TINYINT NOT NULL,
		IdSede CHAR(16) COLLATE Latin1_General_CI_AS NULL,
		OperatorInternalId BIGINT NULL,
		Nome NVARCHAR(250) COLLATE Latin1_General_CI_AS NULL,
		Indirizzo NVARCHAR(500) COLLATE Latin1_General_CI_AS NULL,
		Paese CHAR(2) COLLATE Latin1_General_CI_AS NULL,
		ContattoNome NVARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		ContattoTelefono VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		ContattoEmail VARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		MezzoTrasporto CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		ImpiantoIntermedio BIT NULL,
		CONSTRAINT PK_tblDiwassNotificheSoggetti PRIMARY KEY CLUSTERED (Id ASC, Ruolo ASC, Pos ASC),
		CONSTRAINT FK_tblDiwassNotificheSoggetti_tblDiwassNotifiche FOREIGN KEY (Id) REFERENCES dbo.tblDiwassNotifiche (Id),
		CONSTRAINT FK_tblDiwassNotificheSoggetti_tblSedi FOREIGN KEY (IdSede) REFERENCES dbo.tblSedi (Id)
	);
GO

-- ===== 2. Documenti di movimento
IF OBJECT_ID('dbo.tblDiwassMovimenti', 'U') IS NULL
BEGIN
	CREATE TABLE dbo.tblDiwassMovimenti (
		Id CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		IdNotifica CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		IdAziendaInterna CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		IdRegistrazione CHAR(16) COLLATE Latin1_General_CI_AS NULL,
		Numero VARCHAR(50) COLLATE Latin1_General_CI_AS NOT NULL,
		Stato VARCHAR(20) COLLATE Latin1_General_CI_AS NULL,
		DataStato SMALLDATETIME NULL,
		NumeroProgressivo INT NULL,
		DataInizio DATE NULL,
		Quantita DECIMAL(18, 5) NULL,
		UnitaQuantita CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		Contenitore VARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		Imballaggi VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		Colli INT NULL,
		Ruoli VARCHAR(10) COLLATE Latin1_General_CI_AS NULL,
		DataLettura DATETIME2(0) NULL,
		CONSTRAINT PK_tblDiwassMovimenti PRIMARY KEY CLUSTERED (Id ASC),
		CONSTRAINT FK_tblDiwassMovimenti_tblDiwassNotifiche FOREIGN KEY (IdNotifica) REFERENCES dbo.tblDiwassNotifiche (Id),
		CONSTRAINT FK_tblDiwassMovimenti_tblSediInterne FOREIGN KEY (IdAziendaInterna) REFERENCES dbo.tblSediInterne (Id),
		CONSTRAINT FK_tblDiwassMovimenti_tblRifiutiRegistrazioni FOREIGN KEY (IdRegistrazione) REFERENCES dbo.tblRifiutiRegistrazioni (Id)
	);
	CREATE UNIQUE NONCLUSTERED INDEX IX_DiwassMovimenti_Numero ON dbo.tblDiwassMovimenti (IdAziendaInterna ASC, Numero ASC);
	CREATE NONCLUSTERED INDEX IX_DiwassMovimenti_IdNotifica ON dbo.tblDiwassMovimenti (IdNotifica ASC);
END
GO

IF OBJECT_ID('dbo.tblDiwassMovimentiTrasportatori', 'U') IS NULL
	CREATE TABLE dbo.tblDiwassMovimentiTrasportatori (
		Id CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		Pos TINYINT NOT NULL,
		IdSede CHAR(16) COLLATE Latin1_General_CI_AS NULL,
		OperatorInternalId BIGINT NULL,
		Nome NVARCHAR(250) COLLATE Latin1_General_CI_AS NULL,
		Indirizzo NVARCHAR(500) COLLATE Latin1_General_CI_AS NULL,
		Paese CHAR(2) COLLATE Latin1_General_CI_AS NULL,
		ContattoNome NVARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		ContattoTelefono VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		ContattoEmail VARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		MezzoTrasporto CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		CONSTRAINT PK_tblDiwassMovimentiTrasportatori PRIMARY KEY CLUSTERED (Id ASC, Pos ASC),
		CONSTRAINT FK_tblDiwassMovimentiTrasportatori_tblDiwassMovimenti FOREIGN KEY (Id) REFERENCES dbo.tblDiwassMovimenti (Id),
		CONSTRAINT FK_tblDiwassMovimentiTrasportatori_tblSedi FOREIGN KEY (IdSede) REFERENCES dbo.tblSedi (Id)
	);
GO

IF OBJECT_ID('dbo.tblDiwassMovimentiConferme', 'U') IS NULL
	CREATE TABLE dbo.tblDiwassMovimentiConferme (
		Id CHAR(16) COLLATE Latin1_General_CI_AS NOT NULL,
		Tipo CHAR(1) COLLATE Latin1_General_CI_AS NOT NULL,
		Pos TINYINT NOT NULL,
		Numero VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		OperatorInternalId BIGINT NULL,
		Data DATE NULL,
		MezzoTrasporto CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		Targhe VARCHAR(200) COLLATE Latin1_General_CI_AS NULL,
		UnitaQuantita CHAR(1) COLLATE Latin1_General_CI_AS NULL,
		QuantitaAccettata DECIMAL(18, 5) NULL,
		QuantitaRespinta DECIMAL(18, 5) NULL,
		MotivoRespingimento NVARCHAR(500) COLLATE Latin1_General_CI_AS NULL,
		QuantitaRiutilizzo DECIMAL(18, 5) NULL,
		QuantitaRecupero DECIMAL(18, 5) NULL,
		QuantitaSmaltimento DECIMAL(18, 5) NULL,
		Operazioni VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		DataPrevistaTrattamento DATE NULL,
		ImpiantoIntermedio BIT NULL,
		Descrizione NVARCHAR(500) COLLATE Latin1_General_CI_AS NULL,
		ContattoNome NVARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		ContattoTelefono VARCHAR(50) COLLATE Latin1_General_CI_AS NULL,
		ContattoEmail VARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		FirmaNome NVARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		FirmaRuolo NVARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		FirmaData DATETIME2(0) NULL,
		FirmaEmail VARCHAR(100) COLLATE Latin1_General_CI_AS NULL,
		CONSTRAINT PK_tblDiwassMovimentiConferme PRIMARY KEY CLUSTERED (Id ASC, Tipo ASC, Pos ASC),
		CONSTRAINT FK_tblDiwassMovimentiConferme_tblDiwassMovimenti FOREIGN KEY (Id) REFERENCES dbo.tblDiwassMovimenti (Id)
	);
GO

-- ===== 3. Funzione, pagina e voce di menu (dopo Allegati VII: le voci successive scendono di una posizione)
IF NOT EXISTS (SELECT 1
FROM dbo.tblFunzioni
WHERE Id = 'DWM')
	INSERT INTO dbo.tblFunzioni (Id, Nome, Master, Admin, Attiva) VALUES ('DWM', 'Allegati I-B DIWASS', 0, 0, 1);
GO
IF NOT EXISTS (SELECT 1
FROM dbo.tblModuliFunzioni
WHERE
	Id = 'DWS'
	AND IdFunzione = 'DWM'
)
	INSERT INTO dbo.tblModuliFunzioni (Id, IdFunzione) VALUES ('DWS', 'DWM');
GO
IF NOT EXISTS (SELECT 1
FROM dbo.tblPagine
WHERE Id = 'DWM')
	INSERT INTO dbo.tblPagine (Id, IdFunzione, Nome, Url) VALUES ('DWM', 'DWM', 'Allegati I-B', 'allegati-i-b');
GO
IF NOT EXISTS (SELECT 1
FROM dbo.tblMenu
WHERE Id = 'AL5')
BEGIN
	UPDATE dbo.tblMenu
	SET Pos = Pos + 1
	WHERE
		IdParent = 'AL0'
		AND Pos >= 1;
	INSERT INTO dbo.tblMenu (Id, IdParent, IdArea, IdPagina, Pos) VALUES ('AL5', 'AL0', NULL, 'DWM', 1);
END
GO
GO

-- ===== sql\functions\ufnDiwassMovimenti_get_RuoliDescrizione.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Ruoli dell'azienda in un documento di movimento (tblDiwassMovimenti.Ruoli: N notificatore, P produttore,
-- D destinatario, I impianto, T trasportatore) in parole, nell'ordine del documento
CREATE OR ALTER FUNCTION [dbo].[ufnDiwassMovimenti_get_RuoliDescrizione] (
	@Ruoli VARCHAR(10))
RETURNS NVARCHAR(100)
AS
BEGIN
	DECLARE @testo NVARCHAR(100) = STUFF(
		IIF(@Ruoli LIKE '%N%', N', notificatore', N'')
		+ IIF(@Ruoli LIKE '%P%', N', produttore', N'')
		+ IIF(@Ruoli LIKE '%D%', N', destinatario', N'')
		+ IIF(@Ruoli LIKE '%I%', N', impianto', N'')
		+ IIF(@Ruoli LIKE '%T%', N', trasportatore', N''), 1, 2, N'');

	RETURN UPPER(LEFT(@testo, 1)) + SUBSTRING(@testo, 2, 100);
END;
GO
GO

-- ===== sql\functions\ufnDiwassMovimenti_get_StatoDescrizione.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Stato di un documento di movimento (Allegato I-B) o di una notifica DIWASS in italiano. @Tipo: M = movimento,
-- N = notifica. Uno stato sconosciuto resta com'è
CREATE OR ALTER FUNCTION [dbo].[ufnDiwassMovimenti_get_StatoDescrizione] (
	@Tipo CHAR(1),
	@Stato VARCHAR(20))
RETURNS VARCHAR(50)
WITH SCHEMABINDING
AS
BEGIN
	RETURN CASE
		WHEN @Tipo = 'N' THEN CASE @Stato
			WHEN 'DRAFT' THEN 'Bozza'
			WHEN 'SUBMITTED' THEN 'Presentata'
			WHEN 'SATISFIED' THEN 'Completa'
			WHEN 'CONSENT' THEN 'Autorizzata'
			WHEN 'INVALID' THEN 'Non valida'
			WHEN 'WITHDRAWN' THEN 'Ritirata'
			WHEN 'OBJECTED' THEN 'Respinta'
			WHEN 'CANCELLED' THEN 'Annullata'
			ELSE @Stato
		END
		ELSE CASE @Stato
			WHEN 'DRAFT' THEN 'Bozza'
			WHEN 'ANNOUNCED' THEN 'Annunciato'
			WHEN 'SUBMITTED' THEN 'Presentato'
			WHEN 'MOVING' THEN 'In viaggio'
			WHEN 'RECEIVED' THEN 'Ricevuto'
			WHEN 'ACCEPTED' THEN 'Accettato'
			WHEN 'REJECTED' THEN 'Respinto'
			WHEN 'COMPLETED' THEN 'Completato'
			WHEN 'CANCELLED' THEN 'Annullato'
			WHEN 'TAKE_BACK' THEN 'Ripresa'
			ELSE @Stato
		END
	END;
END;
GO
GO

-- ===== sql\functions\ufnDiwassMovimenti_get_Elenco.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Diwass > Allegati I-B: ricerca comune all'elenco (uspDiwassMovimenti_get_List) e all'esportazione
-- (uspDiwassMovimenti_get_Esportazione), che controllano il permesso e danno l'azienda del contesto. Per ogni
-- documento: dati della notifica, ruoli dell'azienda, avanzamento (presa in carico, ricezioni, recupero o smaltimento
-- completato) e registrazione collegata. @Stato: stato DIWASS del movimento; @Ruolo: uno dei ruoli dell'azienda
-- (N, P, D, I, T); @SenzaRegistrazione = 1: solo i documenti che l'azienda registra e non ancora registrati
-- (docs/regole/diwass.md D9)
CREATE OR ALTER FUNCTION [dbo].[ufnDiwassMovimenti_get_Elenco] (
	@IdAzienda CHAR(16),
	@Search VARCHAR(50),
	@Stato VARCHAR(20),
	@Ruolo CHAR(1),
	@SenzaRegistrazione BIT)
RETURNS TABLE
AS
RETURN
SELECT
	m.Id,
	m.Numero,
	NumeroNotifica = n.Numero,
	m.Stato,
	StatoNome = dbo.ufnDiwassMovimenti_get_StatoDescrizione('M', m.Stato),
	m.NumeroProgressivo,
	n.NumeroSpedizioni,
	m.DataInizio,
	m.Ruoli,
	RuoliNome = dbo.ufnDiwassMovimenti_get_RuoliDescrizione(m.Ruoli),
	n.TipoDestinazione,
	n.Operazioni,
	EerNome = e.Nome,
	n.Descrizione,
	NotificatoreNome = ISNULL(sn.NomeCompleto, xn.Nome),
	ImpiantoNome = ISNULL(si.NomeCompleto, xi.Nome),
	PaeseSpedizione = ns.Nome,
	PaeseDestinazione = nd.Nome,
	m.Quantita,
	m.UnitaQuantita,
	v.Trasportatori,
	v.PreseInCarico,
	v.PresaInCaricoData,
	v.RicezioneDestinatarioData,
	v.RicezioneImpiantoData,
	v.CompletamentoData,
	IdRegistrazione = r.Id,
	RegistrazioneNumero = r.Numero,
	RegistrazioneData = r.[Data],
	-- Documento che l'azienda registra: trasportatore, impianto, produttore o notificatore, non annullato
	Registrabile = CAST(IIF(ISNULL(m.Stato, '') <> 'CANCELLED' AND ISNULL(m.Ruoli, '') LIKE '%[TINP]%', 1, 0) AS BIT)
FROM
	dbo.tblDiwassMovimenti m
	INNER JOIN dbo.tblDiwassNotifiche n ON m.IdNotifica = n.Id
	LEFT JOIN dbo.tblRifiutiEer e ON n.IdEer = e.Id
	LEFT JOIN dbo.tblDiwassNotificheSoggetti xn ON n.Id = xn.Id AND xn.Ruolo = 'N' AND xn.Pos = 1
	LEFT JOIN dbo.tblSedi sn ON xn.IdSede = sn.Id
	LEFT JOIN dbo.tblDiwassNotificheSoggetti xi ON n.Id = xi.Id AND xi.Ruolo = 'I' AND xi.Pos = 1
	LEFT JOIN dbo.tblSedi si ON xi.IdSede = si.Id
	LEFT JOIN dbo.tblNazioni ns ON n.IdNazioneSpedizione = ns.Id
	LEFT JOIN dbo.tblNazioni nd ON n.IdNazioneDestinazione = nd.Id
	-- Registrazione collegata, solo se attiva
	LEFT JOIN dbo.tblRifiutiRegistrazioni r ON m.IdRegistrazione = r.Id AND r.Lock < 2
	OUTER APPLY (
		SELECT
			-- Trasportatori del movimento o, se non li indica, della notifica
			Trasportatori = ISNULL(NULLIF(( SELECT COUNT(*)
			FROM dbo.tblDiwassMovimentiTrasportatori t
			WHERE t.Id = m.Id), 0), ( SELECT COUNT(*)
			FROM dbo.tblDiwassNotificheSoggetti t
			WHERE
				t.Id = n.Id
				AND t.Ruolo = 'T'
			)),
			PreseInCarico = ( SELECT COUNT(*)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'T'
			),
			PresaInCaricoData = ( SELECT MIN(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'T'
			),
			RicezioneDestinatarioData = ( SELECT MIN(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'D'
			),
			RicezioneImpiantoData = ( SELECT MIN(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'I'
			),
			CompletamentoData = ( SELECT MAX(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'C'
			)
	) v
WHERE
	m.IdAziendaInterna = @IdAzienda
	AND
		(
		@Stato IS NULL
		OR m.Stato = @Stato
		)
	AND
		(
		@Search IS NULL
		OR m.Numero LIKE '%' + @Search + '%'
		OR n.Numero LIKE '%' + @Search + '%'
		OR n.Descrizione LIKE '%' + @Search + '%'
		OR e.Nome LIKE '%' + @Search + '%'
		OR ISNULL(sn.NomeCompleto, xn.Nome) LIKE '%' + @Search + '%'
		OR ISNULL(si.NomeCompleto, xi.Nome) LIKE '%' + @Search + '%'
		)
	AND
		(
		@Ruolo IS NULL
		OR m.Ruoli LIKE '%' + @Ruolo + '%'
		)
	AND
		(
		ISNULL(@SenzaRegistrazione, 0) = 0
		OR
			(
			ISNULL(m.Stato, '') <> 'CANCELLED'
			AND ISNULL(m.Ruoli, '') LIKE '%[TINP]%'
			AND r.Id IS NULL
			)
		);
GO
GO

-- ===== sql\procedures\uspDiwassMovimenti_upd_Sincronizza.sql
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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_IdDiwassCredenziale.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Id dell'hub della credenziale DIWASS dell'azienda interna del contesto, per la lettura dei documenti di movimento
-- (Azioni > DIWASS - Sincronizza, DIWASS - Leggi stato). Basta la funzione DWM: non serve DWC (configurazione)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_IdDiwassCredenziale]
	@IdSessione CHAR(16) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');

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

		DECLARE @idAzienda CHAR(16) = (
			SELECT IdAzienda
			FROM dbo.tblSessioni
			WHERE Id = @IdSessione);
		IF @idAzienda IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Selezionare l''azienda';
			GOTO BRANCH_END;
		END

		-- Credenziale associata all'azienda in Diwass > Aziende
		DECLARE @idDiwass CHAR(16) = (
			SELECT c.IdDiwass
			FROM
				dbo.tblDiwassCredenzialiAziende a
				INNER JOIN dbo.tblDiwassCredenziali c ON a.IdCredenziale = c.Id
			WHERE
				a.IdAziendaInterna = @idAzienda
				AND c.Lock = 0
		);
		IF @idDiwass IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''azienda non ha una credenziale DIWASS: chiedere all''amministratore di associarla in Diwass > Aziende';
			GOTO BRANCH_END;
		END

		SELECT rtn = @idDiwass;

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_List.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Diwass > Allegati I-B: documenti (Allegato I-B) letti da DIWASS per l'azienda del contesto, dal più recente,
-- con ruoli dell'azienda, avanzamento e registrazione collegata. Ricerca in ufnDiwassMovimenti_get_Elenco, comune
-- all'esportazione (docs/regole/diwass.md D9)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_List]
	@PageNumber INT = 1,
	@RowsPerPage INT = 50,
	@IdSessione CHAR(16) = NULL,
	@Search VARCHAR(50) = NULL,
	@Stato VARCHAR(20) = NULL,
	@Ruolo CHAR(1) = NULL,
	@SenzaRegistrazione BIT = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Search = dbo.ufnStringhe_get_SenzaSpazi(@Search, 0, 1);
		SET @Stato = NULLIF(LTRIM(RTRIM(@Stato)), '');
		SET @Ruolo = NULLIF(LTRIM(RTRIM(@Ruolo)), '');

		IF @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @IdSessione non può essere vuoto';
			GOTO BRANCH_END;
		END

		SET @PageNumber = ISNULL(@PageNumber, 1);
		SET @RowsPerPage = ISNULL(@RowsPerPage, 50);
		IF @PageNumber < 1 SET @PageNumber = 1;
		IF @RowsPerPage < 1 SET @RowsPerPage = 50;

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

		-- Scope: azienda del contesto (senza azienda nessuna riga)
		DECLARE @idAzienda CHAR(16) = (
			SELECT IdAzienda
			FROM dbo.tblSessioni
			WHERE Id = @IdSessione);

		SELECT
			l.*,
			StatoValore = IIF(l.Stato IN ('CANCELLED', 'REJECTED', 'TAKE_BACK'), 2, 0),
			StatoDescrizione = l.StatoNome,
			RowsCount = COUNT(*) OVER ()
		FROM dbo.ufnDiwassMovimenti_get_Elenco(@idAzienda, @Search, @Stato, @Ruolo, @SenzaRegistrazione) l
		ORDER BY l.DataInizio DESC, l.Numero DESC
		OFFSET (@PageNumber - 1) * @RowsPerPage ROWS
		FETCH NEXT @RowsPerPage ROWS ONLY
		OPTION (RECOMPILE);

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_Esportazione.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Esportazione in Excel e CSV di Diwass > Allegati I-B (docs/regole/esportazione.md): stesse righe e stesso
-- ordine dell'elenco (uspDiwassMovimenti_get_List), dalla stessa ricerca ufnDiwassMovimenti_get_Elenco; i nomi delle
-- colonne sono le intestazioni del file
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_Esportazione]
	@IdSessione CHAR(16) = NULL,
	@Search VARCHAR(50) = NULL,
	@Stato VARCHAR(20) = NULL,
	@Ruolo CHAR(1) = NULL,
	@SenzaRegistrazione BIT = NULL,
	@MaxRighe INT = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Search = dbo.ufnStringhe_get_SenzaSpazi(@Search, 0, 1);
		SET @Stato = NULLIF(LTRIM(RTRIM(@Stato)), '');
		SET @Ruolo = NULLIF(LTRIM(RTRIM(@Ruolo)), '');
		SET @MaxRighe = ISNULL(@MaxRighe, 50000);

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

		DECLARE @idAzienda CHAR(16) = (
			SELECT IdAzienda
			FROM dbo.tblSessioni
			WHERE Id = @IdSessione);

		SELECT TOP (@MaxRighe + 1)
			[Data di inizio] = l.DataInizio,
			[Numero DIWASS] = l.Numero,
			[Notifica] = l.NumeroNotifica,
			[Spedizione n.] = l.NumeroProgressivo,
			[Spedizioni previste] = l.NumeroSpedizioni,
			[Stato] = l.StatoNome,
			[Ruolo] = l.RuoliNome,
			[EER] = l.EerNome,
			[Descrizione] = l.Descrizione,
			[Operazioni] = l.Operazioni,
			[Notificatore] = l.NotificatoreNome,
			[Impianto] = l.ImpiantoNome,
			[Paese di spedizione] = l.PaeseSpedizione,
			[Paese di destinazione] = l.PaeseDestinazione,
			[Quantità] = l.Quantita,
			[Unità] = CASE l.UnitaQuantita WHEN 'T' THEN 't' WHEN 'M' THEN 'm³' END,
			[Presa in carico] = l.PresaInCaricoData,
			[Ricezione del destinatario] = l.RicezioneDestinatarioData,
			[Ricezione all'impianto] = l.RicezioneImpiantoData,
			[Trattamento completato] = l.CompletamentoData,
			[Registrazione n.] = l.RegistrazioneNumero,
			[Registrazione del] = l.RegistrazioneData
		FROM dbo.ufnDiwassMovimenti_get_Elenco(@idAzienda, @Search, @Stato, @Ruolo, @SenzaRegistrazione) l
		ORDER BY l.DataInizio DESC, l.Numero DESC
		OPTION (RECOMPILE);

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Scheda di un documento di movimento (Allegato I-B) dell'azienda del contesto con i dati della sua notifica, in sola
-- lettura (docs/regole/diwass.md D9)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get]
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

		IF @Id IS NULL OR @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'I parametri @Id e @IdSessione non possono essere vuoti';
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

		SELECT
			m.Id,
			m.Numero,
			m.Stato,
			StatoNome = dbo.ufnDiwassMovimenti_get_StatoDescrizione('M', m.Stato),
			m.DataStato,
			m.NumeroProgressivo,
			m.DataInizio,
			m.Quantita,
			m.UnitaQuantita,
			m.Contenitore,
			m.Imballaggi,
			m.Colli,
			m.Ruoli,
			RuoliNome = dbo.ufnDiwassMovimenti_get_RuoliDescrizione(m.Ruoli),
			m.DataLettura,
			IdRegistrazione = r.Id,
			RegistrazioneNumero = r.Numero,
			RegistrazioneData = r.[Data],
			NumeroNotifica = n.Numero,
			NotificaStato = n.Stato,
			NotificaStatoNome = dbo.ufnDiwassMovimenti_get_StatoDescrizione('N', n.Stato),
			n.DataPresentazione,
			n.TipoDestinazione,
			n.NumeroSpedizioni,
			NotificaQuantita = n.Quantita,
			NotificaUnitaQuantita = n.UnitaQuantita,
			n.PeriodoDal,
			n.PeriodoAl,
			n.IdEer,
			EerNome = e.Nome,
			n.Descrizione,
			n.Operazioni,
			n.ListaCodice,
			n.Codice,
			n.CodiceDoganale,
			n.LuogoPartenza,
			PaeseSpedizione = ns.Nome,
			PaeseDestinazione = nd.Nome,
			n.AutoritaSpedizione,
			n.AutoritaDestinazione
		FROM
			dbo.tblDiwassMovimenti m
			INNER JOIN dbo.tblSessioni s ON m.IdAziendaInterna = s.IdAzienda
			INNER JOIN dbo.tblDiwassNotifiche n ON m.IdNotifica = n.Id
			LEFT JOIN dbo.tblRifiutiEer e ON n.IdEer = e.Id
			LEFT JOIN dbo.tblNazioni ns ON n.IdNazioneSpedizione = ns.Id
			LEFT JOIN dbo.tblNazioni nd ON n.IdNazioneDestinazione = nd.Id
			LEFT JOIN dbo.tblRifiutiRegistrazioni r ON m.IdRegistrazione = r.Id AND r.Lock < 2
		WHERE
			m.Id = @Id
			AND s.Id = @IdSessione;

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_Soggetti.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Soggetti di un documento di movimento, nell'ordine del documento: notificatore, produttori, destinatario, impianti
-- dalla notifica; trasportatori dal movimento o, se il movimento non li indica, dalla notifica. Nome e indirizzo della
-- sede in anagrafica collegata allo stesso operatore, altrimenti quelli di DIWASS (docs/regole/diwass.md D9)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_Soggetti]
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

		IF @Id IS NULL OR @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'I parametri @Id e @IdSessione non possono essere vuoti';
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

		DECLARE @idNotifica CHAR(16);
		DECLARE @idAzienda CHAR(16);
		SELECT
			@idNotifica = m.IdNotifica,
			@idAzienda = m.IdAziendaInterna
		FROM
			dbo.tblDiwassMovimenti m
			INNER JOIN dbo.tblSessioni s ON m.IdAziendaInterna = s.IdAzienda
		WHERE
			m.Id = @Id
			AND s.Id = @IdSessione;

		DECLARE @trasportatoriMovimento BIT = IIF(EXISTS ( SELECT 1
		FROM dbo.tblDiwassMovimentiTrasportatori
		WHERE Id = @Id), 1, 0);

		WITH soggetti AS (
			SELECT x.Ruolo, x.Pos, x.IdSede, x.OperatorInternalId, x.Nome, x.Indirizzo, x.Paese, x.ContattoNome, x.ContattoTelefono, x.ContattoEmail, x.MezzoTrasporto, x.ImpiantoIntermedio
			FROM dbo.tblDiwassNotificheSoggetti x
			WHERE
				x.Id = @idNotifica
				AND
					(
					x.Ruolo <> 'T'
					OR @trasportatoriMovimento = 0
					)
			UNION ALL
			SELECT 'T', t.Pos, t.IdSede, t.OperatorInternalId, t.Nome, t.Indirizzo, t.Paese, t.ContattoNome, t.ContattoTelefono, t.ContattoEmail, t.MezzoTrasporto, NULL
			FROM dbo.tblDiwassMovimentiTrasportatori t
			WHERE t.Id = @Id)
		SELECT
			x.Ruolo,
			RuoloNome = CASE x.Ruolo
				WHEN 'N' THEN 'Notificatore'
				WHEN 'P' THEN 'Produttore'
				WHEN 'D' THEN 'Destinatario'
				WHEN 'I' THEN IIF(x.ImpiantoIntermedio = 1, 'Impianto intermedio', 'Impianto')
				ELSE 'Trasportatore'
			END,
			x.Pos,
			x.IdSede,
			x.OperatorInternalId,
			Nome = ISNULL(d.NomeCompleto, x.Nome),
			x.Indirizzo,
			x.Paese,
			x.ContattoNome,
			x.ContattoTelefono,
			x.ContattoEmail,
			MezzoTrasportoNome = CASE x.MezzoTrasporto
				WHEN 'R' THEN 'Strada'
				WHEN 'T' THEN 'Ferrovia'
				WHEN 'S' THEN 'Mare'
				WHEN 'A' THEN 'Aereo'
				WHEN 'W' THEN 'Acque interne'
			END,
			-- Soggetto dell'azienda del contesto (operatore di una sua sede interna)
			DellAzienda = CAST(IIF(EXISTS ( SELECT 1
			FROM dbo.tblDiwassOperatori o INNER JOIN dbo.tblSedi y ON o.Id = y.Id
			WHERE
				o.OperatorInternalId = x.OperatorInternalId
				AND y.InternaEsterna = 'I'
				AND y.IdAziendaInterna = @idAzienda
			), 1, 0) AS BIT)
		FROM
			soggetti x
			LEFT JOIN dbo.tblSedi d ON x.IdSede = d.Id
		ORDER BY CHARINDEX(x.Ruolo, 'NPDIT'), x.Pos;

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_Conferme.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Avanzamento di un documento di movimento: i certificati letti da DIWASS (T presa in carico, D ricezione del
-- destinatario, I ricezione dell'impianto, C recupero o smaltimento completato) nell'ordine della spedizione, con il
-- soggetto (dall'operatore) e i dettagli (docs/regole/diwass.md D9)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_Conferme]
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

		IF @Id IS NULL OR @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'I parametri @Id e @IdSessione non possono essere vuoti';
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

		DECLARE @idNotifica CHAR(16) = (
			SELECT m.IdNotifica
			FROM
				dbo.tblDiwassMovimenti m
				INNER JOIN dbo.tblSessioni s ON m.IdAziendaInterna = s.IdAzienda
			WHERE
				m.Id = @Id
				AND s.Id = @IdSessione
		);

		SELECT
			c.Tipo,
			TipoNome = CASE c.Tipo
				WHEN 'T' THEN 'Presa in carico'
				WHEN 'D' THEN 'Ricezione del destinatario'
				WHEN 'I' THEN 'Ricezione all''impianto'
				ELSE IIF(c.QuantitaSmaltimento > 0 AND ISNULL(c.QuantitaRecupero, 0) = 0, 'Smaltimento completato', 'Recupero completato')
			END,
			c.Pos,
			c.Numero,
			c.Data,
			Soggetto = ISNULL(ISNULL(d.NomeCompleto, sog.Nome), ISNULL(c.ContattoNome, '')),
			c.MezzoTrasporto,
			c.Targhe,
			c.UnitaQuantita,
			c.QuantitaAccettata,
			c.QuantitaRespinta,
			c.MotivoRespingimento,
			c.QuantitaRiutilizzo,
			c.QuantitaRecupero,
			c.QuantitaSmaltimento,
			c.Operazioni,
			c.DataPrevistaTrattamento,
			c.Descrizione,
			c.FirmaNome,
			c.FirmaRuolo,
			c.FirmaData
		FROM
			dbo.tblDiwassMovimentiConferme c
			OUTER APPLY (
				SELECT TOP 1 x.IdSede, x.Nome
				FROM (
					SELECT t.IdSede, t.Nome, t.OperatorInternalId, Ruolo = 'T'
					FROM dbo.tblDiwassMovimentiTrasportatori t
					WHERE t.Id = @Id
					UNION ALL
					SELECT s.IdSede, s.Nome, s.OperatorInternalId, s.Ruolo
					FROM dbo.tblDiwassNotificheSoggetti s
					WHERE s.Id = @idNotifica) x
				WHERE
					x.OperatorInternalId = c.OperatorInternalId
					AND x.Ruolo = CASE c.Tipo WHEN 'T' THEN 'T' WHEN 'D' THEN 'D' ELSE 'I' END
			) sog
					LEFT JOIN dbo.tblSedi d ON sog.IdSede = d.Id
		WHERE
			c.Id = @Id
			AND @idNotifica IS NOT NULL
		ORDER BY CHARINDEX(c.Tipo, 'TDIC'), c.Pos;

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_Registri_SelectList.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Registri in cui registrare un documento di movimento (Allegato I-B) dell'azienda del contesto (docs/regole/diwass.md
-- D9, come D8.2): registri attivi delle sedi interne dell'azienda visibili all'utente, prima quelli della sede che
-- compare nel documento (stesso operatore DIWASS di un soggetto della notifica o di un trasportatore del movimento), poi
-- per nome. Casella di ricerca a fianco della select (@Search sul testo): al massimo 20 voci, il registro scelto
-- (@IdSelected) resta sempre in elenco
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_Registri_SelectList]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@IdSelected CHAR(16) = NULL,
	@Search VARCHAR(50) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @IdSelected = NULLIF(LTRIM(RTRIM(@IdSelected)), '');
		SET @Search = dbo.ufnStringhe_get_SenzaSpazi(@Search, 0, 1);

		IF @Id IS NULL OR @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'I parametri @Id e @IdSessione non possono essere vuoti';
			GOTO BRANCH_END;
		END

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

		DECLARE @idAzienda CHAR(16), @idNotifica CHAR(16);
		SELECT
			@idAzienda = m.IdAziendaInterna,
			@idNotifica = m.IdNotifica
		FROM
			dbo.tblDiwassMovimenti m
			INNER JOIN dbo.tblSessioni e ON m.IdAziendaInterna = e.IdAzienda
		WHERE
			m.Id = @Id
			AND e.Id = @IdSessione;

		IF @idAzienda IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Allegato I-B non trovato nell''azienda del contesto';
			GOTO BRANCH_END;
		END

		SELECT TOP 20
			g.Id,
			[Text] = g.Nome + ' - ' + s.Nome + ' ' + s.IndirizzoCompleto
		FROM
			dbo.ufnSedi_get_SediInterneBySessione_List(@IdSessione) i
			INNER JOIN dbo.tblRifiutiRegistri g ON i.Id = g.IdSede
			INNER JOIN dbo.tblSedi s ON g.IdSede = s.Id
			LEFT JOIN dbo.tblDiwassOperatori os ON os.Id = s.Id
			OUTER APPLY (
				SELECT TOP 1 Nel = 1
				FROM (
					SELECT x.OperatorInternalId
					FROM dbo.tblDiwassNotificheSoggetti x
					WHERE x.Id = @idNotifica
					UNION ALL
					SELECT t.OperatorInternalId
					FROM dbo.tblDiwassMovimentiTrasportatori t
					WHERE t.Id = @Id
				) x
				WHERE x.OperatorInternalId = os.OperatorInternalId
			) d
		WHERE
			g.Lock = 0
			AND s.IdAziendaInterna = @idAzienda
			AND
				(
				@Search IS NULL
				OR g.Id = @IdSelected
				OR (g.Nome + ' - ' + s.Nome + ' ' + s.IndirizzoCompleto) LIKE '%' + @Search + '%'
				)
		ORDER BY IIF(g.Id = @IdSelected, 0, 1), ISNULL(d.Nel, 0) DESC, g.Nome, s.Nome
		OPTION (RECOMPILE);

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
GO

-- ===== sql\procedures\uspDiwassMovimenti_get_Operazioni_SelectList.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Causali proposte per registrare un documento di movimento (Allegato I-B) dell'azienda del contesto
-- (docs/regole/diwass.md D9, come D8.2), secondo il ruolo dell'azienda: trasporto T*aT (T) se è un trasportatore,
-- carico da terzi T* (Z) se è l'impianto, scarico a terzi aT (S) se è il produttore o il notificatore; prima la proposta
-- (nell'ordine T, Z, S). Lo stesso filtro lo ripete uspRifiutiMovimenti_ins_DaDiwass
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassMovimenti_get_Operazioni_SelectList]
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

		IF @Id IS NULL OR @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'I parametri @Id e @IdSessione non possono essere vuoti';
			GOTO BRANCH_END;
		END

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

		DECLARE @ruoli VARCHAR(10);
		SELECT @ruoli = ISNULL(m.Ruoli, '')
		FROM
			dbo.tblDiwassMovimenti m
			INNER JOIN dbo.tblSessioni e ON m.IdAziendaInterna = e.IdAzienda
		WHERE
			m.Id = @Id
			AND e.Id = @IdSessione;

		IF @ruoli IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Allegato I-B non trovato nell''azienda del contesto';
			GOTO BRANCH_END;
		END

		SELECT
			o.Id,
			[Text] = CAST(o.Pos AS VARCHAR(2)) + '. ' + o.Nome
		FROM dbo.tblRifiutiOperazioni o
		WHERE
			(
			o.Id = 'T'
			AND @ruoli LIKE '%T%'
			)
			OR
				(
				o.Id = 'Z'
				AND @ruoli LIKE '%I%'
				)
			OR
				(
				o.Id = 'S'
				AND @ruoli LIKE '%[PN]%'
				)
		ORDER BY CASE o.Id WHEN 'T' THEN 0 WHEN 'Z' THEN 1 ELSE 2 END;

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
GO

-- ===== sql\procedures\uspRifiutiMovimenti_ins_DaDiwass.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Parte comune della registrazione nel registro da un documento DIWASS (docs/regole/diwass.md D8 e D9): crea la bozza
-- (Lock = 2) di una registrazione dai dati del documento, come l'acquisizione da formulario digitale
-- (uspRifiutiMovimenti_ins_DaAcquisizioneFormulario): l'utente controlla la bozza in Rifiuti > Registrazioni, Salva la
-- finalizza con uspRifiutiRegistrazioni_upd, Annulla la cancella con uspRifiutiRegistrazioni_del.
-- La chiamano, dopo i controlli sul documento e con i permessi di lettura del documento già controllati:
-- - uspRifiutiMovimenti_ins_DaAllegatoVii (@Documento = 'D', Allegato VII, ruoli O P D I T);
-- - uspRifiutiMovimenti_ins_DaMovimentoDiwass (@Documento = 'M', documento di movimento / Allegato I-B, ruoli N P D I T).
-- @Documento è anche il tipo di documento transfrontaliero della registrazione (tblRifiutiTrasportiTransfrontalieriTipi).
-- Il chiamante prepara due tabelle temporanee:
-- - #diwassSoggetti (Ruolo, Pos, OperatorInternalId, Nome, MezzoTrasporto, IdSede, NSedi, DellAzienda): soggetti del
--   documento con la sede in anagrafica dell'azienda collegata allo stesso operatore (NSedi = quante; IdSede solo se
--   una) e se l'operatore è di una sede interna dell'azienda;
-- - #diwassConferme (Tipo, OperatorInternalId, Data, QuantitaRespinta): passaggi confermati su DIWASS (T presa in
--   carico, I ricezione all'impianto).
-- Causali ammesse (filtro proprio di questa funzione): trasporto T*aT (T) se l'azienda è un trasportatore, carico da
-- terzi T* (Z) se è l'impianto, scarico a terzi aT (S) se è il produttore, chi organizza o il notificatore. La
-- registrazione si fa solo dopo il passaggio su DIWASS che la giustifica: T*aT dopo la presa in carico del suo
-- trasportatore, T* dopo la ricezione al suo impianto, aT dopo la prima presa in carico (decisione dell'utente del
-- 2026-11-19). I soggetti si prendono dalle sedi in anagrafica collegate agli operatori DIWASS del documento, con
-- un'autorizzazione valida alla data del trasporto per il trasportatore e il destinatario: quelli non trovati restano
-- vuoti, l'utente li sceglie nella scheda della registrazione e gli avvisi restituiti con l'Id dicono quali sono.
-- Il numero DIWASS va nelle note del movimento (@Note), la registrazione resta collegata al documento (IdRegistrazione)
CREATE OR ALTER PROCEDURE [dbo].[uspRifiutiMovimenti_ins_DaDiwass]
	@IdSessione CHAR(16) = NULL,
	@IdRegistro CHAR(16) = NULL,
	@IdOperazione CHAR(1) = NULL,
	@Documento CHAR(1) = NULL,
	@IdDocumento CHAR(16) = NULL,
	@IdAzienda CHAR(16) = NULL,
	@Ruoli VARCHAR(10) = NULL,
	@DataSpedizione DATE = NULL,
	@Quantita DECIMAL(18, 5) = NULL,
	@UnitaQuantita CHAR(1) = NULL,
	@IdEer CHAR(6) = NULL,
	@Descrizione VARCHAR(500) = NULL,
	@IdAttivita CHAR(2) = NULL,
	@Note VARCHAR(500) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(2000) = NULL;
		DECLARE @returnId CHAR(16) = NULL;
		DECLARE @avvisi NVARCHAR(MAX) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @IdRegistro = NULLIF(LTRIM(RTRIM(@IdRegistro)), '');
		SET @IdOperazione = NULLIF(LTRIM(RTRIM(@IdOperazione)), '');
		SET @Ruoli = ISNULL(@Ruoli, '');

		IF @IdSessione IS NULL OR @IdDocumento IS NULL OR @IdAzienda IS NULL OR @Documento NOT IN ('D', 'M')
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Parametri non validi per la registrazione da DIWASS';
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

		-- Permesso: registrazioni in scrittura (la lettura del documento la controlla il chiamante)
		DECLARE @permesso TINYINT;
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

		-- Nome del documento nei messaggi
		DECLARE @docDi NVARCHAR(40) = IIF(@Documento = 'D', N'dell''Allegato VII', N'dell''Allegato I-B');
		DECLARE @docNel NVARCHAR(40) = IIF(@Documento = 'D', N'nell''Allegato VII', N'nell''Allegato I-B');
		DECLARE @docDa NVARCHAR(40) = IIF(@Documento = 'D', N'da Allegato VII', N'da Allegato I-B');

		-- Registro di una sede interna dell'azienda, visibile all'utente, del tipo che ammette la causale
		DECLARE @idSedeRegistro CHAR(16), @idTipoRegistro CHAR(1);
		SELECT
			@idSedeRegistro = g.IdSede,
			@idTipoRegistro = g.IdTipo
		FROM
			dbo.tblRifiutiRegistri g
			INNER JOIN dbo.ufnSedi_get_SediInterneBySessione_List(@IdSessione) i ON g.IdSede = i.Id
			INNER JOIN dbo.tblSedi s ON g.IdSede = s.Id
		WHERE
			g.Id = @IdRegistro
			AND g.Lock = 0
			AND s.IdAziendaInterna = @IdAzienda;

		IF @idSedeRegistro IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = N'Il registro non è di una sede dell''azienda ' + @docDi;
			GOTO BRANCH_END;
		END

		DECLARE
			@operazione CHAR(1), @codiceOperazione VARCHAR(5), @isProduttore BIT, @isTrasportatore BIT,
			@isDestinatario BIT, @isEsito BIT, @isAttivitaRs BIT, @produttoreSede BIT, @trasportatoreSede BIT,
			@destinatarioSede BIT;
		SELECT
			@operazione = o.Operazione,
			@codiceOperazione = o.Codice,
			@isProduttore = ISNULL(o.IsProduttore, 0),
			@isTrasportatore = ISNULL(o.IsTrasportatore, 0),
			@isDestinatario = ISNULL(o.IsDestinatario, 0),
			@isEsito = ISNULL(o.IsEsito, 0),
			@isAttivitaRs = ISNULL(o.IsAttivitaRs, 0),
			@produttoreSede = ISNULL(o.ProduttoreSede, 0),
			@trasportatoreSede = ISNULL(o.TrasportatoreSede, 0),
			@destinatarioSede = ISNULL(o.DestinatarioSede, 0)
		FROM dbo.tblRifiutiOperazioni o
		WHERE
			o.Id = @IdOperazione
			AND o.Id IN ('T', 'Z', 'S');

		IF @operazione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = N'La causale indicata non è valida per la registrazione ' + @docDa;
			GOTO BRANCH_END;
		END
		IF NOT EXISTS (
			SELECT 1
			FROM dbo.tblRifiutiOperazioniRegistriTipi
			WHERE
				Id = @IdOperazione
				AND IdTipo = @idTipoRegistro
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La causale indicata non è ammessa nel registro selezionato';
			GOTO BRANCH_END;
		END

		-- Ruolo dell'azienda richiesto dalla causale
		IF (@IdOperazione = 'T' AND @Ruoli NOT LIKE '%T%')
			OR (@IdOperazione = 'Z' AND @Ruoli NOT LIKE '%I%')
			OR (@IdOperazione = 'S' AND @Ruoli NOT LIKE '%[PON]%')
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = N'Con la causale ' + @codiceOperazione + N' l''azienda deve essere '
				+ CASE @IdOperazione
					WHEN 'T' THEN N'un trasportatore'
					WHEN 'Z' THEN N'l''impianto'
					ELSE IIF(@Documento = 'D', N'il produttore o chi organizza la spedizione', N'il produttore o il notificatore')
				END + N' ' + @docNel;
			GOTO BRANCH_END;
		END

		-- Passaggio su DIWASS che giustifica la registrazione (le ricezioni e il recupero lette prima della correzione
		-- dell'hub del 2026-11-09 hanno l'operatore 0: valgono per l'unico impianto)
		DECLARE @dataPresaInCarico DATE, @dataRicezione DATE, @quantitaRespinta DECIMAL(18, 5);
		IF @IdOperazione = 'T'
			SELECT @dataPresaInCarico = MIN(k.Data)
			FROM
				#diwassSoggetti s
				INNER JOIN #diwassConferme k ON k.Tipo = 'T' AND k.OperatorInternalId = s.OperatorInternalId
			WHERE
				s.Ruolo = 'T'
				AND s.DellAzienda = 1;
		ELSE
			SELECT @dataPresaInCarico = MIN(k.Data)
			FROM #diwassConferme k
			WHERE k.Tipo = 'T';

		SELECT TOP 1
			@dataRicezione = k.Data,
			@quantitaRespinta = k.QuantitaRespinta
		FROM
			#diwassSoggetti s
			INNER JOIN #diwassConferme k ON k.Tipo = 'I' AND (k.OperatorInternalId = s.OperatorInternalId OR ISNULL(k.OperatorInternalId, 0) = 0)
		WHERE
			s.Ruolo = 'I'
			AND k.Data IS NOT NULL
			AND
				(
				@IdOperazione <> 'Z'
				OR s.DellAzienda = 1
				)
		ORDER BY s.Pos;

		IF @IdOperazione IN ('T', 'S') AND @dataPresaInCarico IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = IIF(@IdOperazione = 'T', N'La presa in carico del trasportatore', N'La presa in carico')
				+ N' non risulta ancora su DIWASS: la registrazione si fa dopo (Azioni > DIWASS – Leggi stato la aggiorna)';
			GOTO BRANCH_END;
		END
		IF @IdOperazione = 'Z' AND @dataRicezione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = N'La ricezione all''impianto non risulta ancora su DIWASS: la registrazione si fa dopo (Azioni > DIWASS – Leggi stato la aggiorna)';
			GOTO BRANCH_END;
		END

		DECLARE @dataTrasporto DATE = ISNULL(@dataPresaInCarico, @DataSpedizione);

		-- ── Soggetti della registrazione ────────────────────────────────────────────────────────────────────────────
		-- Un soggetto per riga: la sede (fissa, quella del registro o dell'azienda, oppure dal documento) e
		-- l'autorizzazione del ruolo valida alla data del trasporto. Si compila solo con una corrispondenza unica; con
		-- nessuna o più corrispondenze il campo resta vuoto e l'avviso dice quale e perché (lo sceglie l'utente nella
		-- registrazione, come nell'acquisizione da formulario digitale)
		DECLARE @idAziendaRegistro CHAR(16) = (SELECT IdAziendaInterna
		FROM dbo.tblSedi
		WHERE Id = @idSedeRegistro);
		DECLARE @dataTesto NVARCHAR(10) = CONVERT(NVARCHAR(10), @dataTrasporto, 103);

		DECLARE @req TABLE (
			Ordine INT IDENTITY(1, 1),
			Tipo CHAR(1),
			PosTrasportatore TINYINT,
			Etichetta NVARCHAR(60),
			Nome NVARCHAR(250),
			OperatorInternalId BIGINT,
			MezzoTrasporto CHAR(1),
			IdSede CHAR(16),
			NSedi INT,
			IdAutorizzazione CHAR(16),
			NAutorizzazioni INT
		);

		-- Produttore: la sede del registro (scarico a terzi) o il produttore del documento, se manca chi organizza o il
		-- notificatore
		IF @isProduttore = 1
		BEGIN
			IF @produttoreSede = 1
				INSERT INTO @req (Tipo, Etichetta, Nome, IdSede, NSedi)
				SELECT 'P', N'Produttore', NomeCompleto, Id, 1
				FROM dbo.tblSedi
				WHERE Id = @idSedeRegistro;
			ELSE
				INSERT INTO @req (Tipo, Etichetta, Nome, OperatorInternalId, IdSede, NSedi)
				SELECT TOP 1
					'P',
					CASE Ruolo
						WHEN 'P' THEN N'Produttore'
						WHEN 'O' THEN N'Chi organizza la spedizione (produttore)'
						ELSE N'Notificatore (produttore)'
					END,
					Nome,
					OperatorInternalId,
					IdSede,
					NSedi
				FROM #diwassSoggetti
				WHERE Ruolo IN ('P', 'O', 'N')
				ORDER BY IIF(Ruolo = 'P', 0, 1), Pos;
		END

		-- Destinatario: la sede del registro (carico da terzi) o il primo impianto del documento
		IF @isDestinatario = 1
		BEGIN
			IF @destinatarioSede = 1
				INSERT INTO @req (Tipo, Etichetta, Nome, IdSede, NSedi)
				SELECT 'D', N'Destinatario', NomeCompleto, Id, 1
				FROM dbo.tblSedi
				WHERE Id = @idSedeRegistro;
			ELSE
				INSERT INTO @req (Tipo, Etichetta, Nome, OperatorInternalId, IdSede, NSedi)
				SELECT TOP 1 'D', N'Impianto', Nome, OperatorInternalId, IdSede, NSedi
				FROM #diwassSoggetti
				WHERE Ruolo = 'I'
				ORDER BY Pos;
		END

		-- Trasportatori: l'azienda del registro (trasporto) o fino a tre trasportatori del documento; mezzo dal documento
		IF @isTrasportatore = 1
		BEGIN
			IF @trasportatoreSede = 1
				INSERT INTO @req (Tipo, PosTrasportatore, Etichetta, Nome, MezzoTrasporto, IdSede, NSedi)
				SELECT TOP 1 'T', 0, N'Trasportatore', z.NomeCompleto, s.MezzoTrasporto, @idAziendaRegistro, 1
				FROM
					#diwassSoggetti s
					INNER JOIN dbo.tblSedi z ON z.Id = @idAziendaRegistro
				WHERE
					s.Ruolo = 'T'
					AND s.DellAzienda = 1
				ORDER BY s.Pos;
			ELSE
				INSERT INTO @req (Tipo, PosTrasportatore, Etichetta, Nome, OperatorInternalId, MezzoTrasporto, IdSede, NSedi)
				SELECT TOP 3 'T', ROW_NUMBER() OVER (ORDER BY Pos) - 1, N'Trasportatore', Nome, OperatorInternalId, MezzoTrasporto, IdSede, NSedi
				FROM #diwassSoggetti
				WHERE Ruolo = 'T'
				ORDER BY Pos;
		END

		-- Autorizzazione del ruolo valida alla data del trasporto (non "Nessuna"): della sede o, se la sede non ne ha,
		-- della sua azienda (per destinatario e trasportatore); compilata solo se è una
		UPDATE q
		SET
			NAutorizzazioni = au.N,
			IdAutorizzazione = IIF(au.N = 1, au.IdUnico, NULL)
		FROM
			@req q
			INNER JOIN dbo.tblSedi z ON q.IdSede = z.Id
			CROSS APPLY (
				SELECT TOP 1
					N = COUNT(*),
					IdUnico = MIN(a.Id)
				FROM dbo.tblRifiutiAutorizzazioni a
				WHERE
					(
					a.IdSede = z.Id
					OR
						(
						q.Tipo IN ('D', 'T')
						AND a.IdSede = z.IdParent
						)
					)
					AND a.IdRuolo = q.Tipo
					AND a.Lock = 0
					AND ISNULL(a.Disabilitata, 0) = 0
					AND ISNULL(a.Nessuna, 0) = 0
					AND @dataTrasporto BETWEEN a.DataInizio AND a.DataFine
				GROUP BY IIF(a.IdSede = z.Id, 0, 1)
				ORDER BY IIF(a.IdSede = z.Id, 0, 1)
			) au
		WHERE q.NSedi = 1;

		UPDATE @req
		SET NAutorizzazioni = 0
		WHERE
			NSedi = 1
			AND NAutorizzazioni IS NULL;

		-- Produttore senza autorizzazioni da produttore: l'autorizzazione "Nessuna" della sede (creata se manca)
		DECLARE @idSedeProduttoreNessuna CHAR(16) = NULL;
		UPDATE q
		SET IdAutorizzazione = ( SELECT TOP 1 a.Id FROM dbo.tblRifiutiAutorizzazioni a WHERE a.IdSede = q.IdSede AND a.IdRuolo = 'P' AND a.Nessuna = 1 AND a.Lock = 0 )
		FROM @req q
		WHERE
			q.Tipo = 'P'
			AND q.NSedi = 1
			AND q.NAutorizzazioni = 0;

		SELECT @idSedeProduttoreNessuna = IdSede
		FROM @req
		WHERE
			Tipo = 'P'
			AND NSedi = 1
			AND NAutorizzazioni = 0
			AND IdAutorizzazione IS NULL;

		-- Avvisi, uno per soggetto da completare: ruolo (in grassetto nella finestra) e testo "soggetto – motivo"
		DECLARE @mancanti TABLE (Pos INT IDENTITY(1, 1), Ruolo NVARCHAR(60), Testo NVARCHAR(400), Mancante BIT);
		-- Mancante = 1: soggetto o autorizzazione da inserire in anagrafica; 0: più corrispondenze, solo da scegliere
		INSERT INTO @mancanti (Ruolo, Testo, Mancante)
		SELECT
			q.Etichetta,
			ISNULL(q.Nome, N'') + ISNULL(N' (operatore DIWASS ' + CAST(q.OperatorInternalId AS NVARCHAR(20)) + N')', N'') + N' – '
			+ CASE
				WHEN ISNULL(q.NSedi, 0) = 0 THEN N'non è in anagrafica'
				WHEN q.NSedi > 1 THEN CAST(q.NSedi AS NVARCHAR(10)) + N' soggetti in anagrafica collegati allo stesso operatore, sceglierne uno'
				WHEN q.NAutorizzazioni = 0 THEN N'nessuna autorizzazione da ' + IIF(q.Tipo = 'D', N'destinatario', N'trasportatore') + N' valida al ' + @dataTesto
				ELSE CAST(q.NAutorizzazioni AS NVARCHAR(10)) + N' autorizzazioni valide al ' + @dataTesto + N', sceglierne una'
			END,
			CAST(IIF(ISNULL(q.NSedi, 0) = 0 OR (q.NSedi = 1 AND q.NAutorizzazioni = 0), 1, 0) AS BIT)
		FROM @req q
		WHERE
			q.IdAutorizzazione IS NULL
			AND NOT (q.Tipo = 'P' AND q.NSedi = 1 AND q.NAutorizzazioni = 0)
		ORDER BY q.Ordine;

		IF @isTrasportatore = 1 AND NOT EXISTS (SELECT 1
		FROM @req
		WHERE Tipo = 'T')
			INSERT INTO @mancanti (Ruolo, Testo, Mancante)
			VALUES (N'Trasportatore', N'il documento non ne indica nessuno', 0);

		-- Elenco per la finestra "Da completare" della scheda della registrazione
		SET @avvisi = (SELECT Ruolo, Testo, Mancante
		FROM @mancanti
		ORDER BY Pos
		FOR JSON PATH);

		DECLARE @idAutorizzazioneProduttore CHAR(16) = (SELECT IdAutorizzazione
		FROM @req
		WHERE Tipo = 'P');
		DECLARE @idAutorizzazioneDestinatario CHAR(16) = (SELECT IdAutorizzazione
		FROM @req
		WHERE Tipo = 'D');
		DECLARE @trasportatori TABLE (Pos TINYINT, IdAutorizzazione CHAR(16), IdTipo CHAR(1));
		INSERT INTO @trasportatori (Pos, IdAutorizzazione, IdTipo)
		SELECT
			PosTrasportatore,
			IdAutorizzazione,
			CASE MezzoTrasporto
				WHEN 'R' THEN 'G'
				WHEN 'T' THEN 'T'
				WHEN 'S' THEN 'N'
			END
		FROM @req
		WHERE
			Tipo = 'T'
			AND IdAutorizzazione IS NOT NULL;

		-- ── Dati del movimento e della registrazione ────────────────────────────────────────────────────────────────
		-- DIWASS in tonnellate o metri cubi, il registro solo in kg o litri (uspRifiutiUnitaMisura_get_SelectList): × 1000
		DECLARE @idUnitaMisura CHAR(2) = IIF(@UnitaQuantita = 'M', 'LT', 'KG');
		DECLARE @quantitaMovimento DECIMAL(18, 3) = ISNULL(@Quantita, 0) * 1000;
		IF @isAttivitaRs = 0 SET @IdAttivita = NULL;
		-- Esito solo se l'impianto ha accettato tutto: con una quantità respinta lo completa l'utente
		DECLARE @idEsito CHAR(1) = IIF(@isEsito = 1 AND @dataRicezione IS NOT NULL AND ISNULL(@quantitaRespinta, 0) = 0, 'A', NULL);
		DECLARE @dataFineTrasporto SMALLDATETIME = IIF(@IdOperazione IN ('T', 'Z') OR @idEsito IS NOT NULL, @dataRicezione, NULL);

		-- Data di registrazione proposta: oggi, come nell'acquisizione da formulario digitale
		DECLARE @registrazioneData DATE = CAST(GETDATE() AS DATE);
		CREATE TABLE #numero (Rtn INT);
		INSERT #numero EXEC dbo.uspRifiutiRegistrazioni_get_UltimoNumero @IdRegistro = @IdRegistro, @Data = @registrazioneData, @IdSessione = @IdSessione;
		DECLARE @registrazioneNumero INT = (SELECT TOP 1 Rtn + 1
		FROM #numero);

		-- uspId_get FUORI dalla transazione
		DECLARE @idMovimento CHAR(16);
		EXEC dbo.uspId_get @IdSessione = @IdSessione, @NoLog = 1, @Id = @idMovimento OUTPUT;
		EXEC dbo.uspId_get @IdSessione = @IdSessione, @Id = @returnId OUTPUT;
		IF @idSedeProduttoreNessuna IS NOT NULL
			EXEC dbo.uspId_get @IdSessione = @IdSessione, @NoLog = 1, @Id = @idAutorizzazioneProduttore OUTPUT;

		BEGIN TRANSACTION;

			IF @idSedeProduttoreNessuna IS NOT NULL
				INSERT INTO dbo.tblRifiutiAutorizzazioni (Id, IdSede, IdRuolo, DataInizio, DataFine, Nessuna, Disabilitata, Lock)
				VALUES (@idAutorizzazioneProduttore, @idSedeProduttoreNessuna, 'P', '19000101', '20501231', 1, 0, 0);

			INSERT INTO dbo.tblRifiutiMovimenti (Id, IdRegistro, IdOperazione, IdEer, EerDescrizione, IdAttivita, IdUnitaMisura, Quantita, DataInizioTrasporto, Note)
			VALUES (@idMovimento, @IdRegistro, @IdOperazione, @IdEer, LEFT(@Descrizione, 200), @IdAttivita, @idUnitaMisura, @quantitaMovimento, @dataTrasporto, @Note);

			IF @idAutorizzazioneProduttore IS NOT NULL
				INSERT INTO dbo.tblRifiutiMovimentiProduttori (Id, IdAutorizzazione, Quantita, Pos)
				VALUES (@idMovimento, @idAutorizzazioneProduttore, @quantitaMovimento, 0);

			IF @idAutorizzazioneDestinatario IS NOT NULL
				INSERT INTO dbo.tblRifiutiMovimentiDestinatari (Id, IdAutorizzazione, Pos)
				VALUES (@idMovimento, @idAutorizzazioneDestinatario, 0);

			INSERT INTO dbo.tblRifiutiMovimentiTrasportatori (Id, IdAutorizzazione, IdTipo, Pos)
			SELECT @idMovimento, IdAutorizzazione, IdTipo, ROW_NUMBER() OVER (ORDER BY Pos) - 1
			FROM @trasportatori;

			INSERT INTO dbo.tblRifiutiRegistrazioni (Id, IdMovimento, Operazione, [Data], Numero, IdEsito, DataFineTrasporto, IdTrasportoTransfrontalieroTipo, Lock)
			VALUES (@returnId, @idMovimento, @operazione, @registrazioneData, @registrazioneNumero, @idEsito, @dataFineTrasporto, @Documento, 2);

			-- Collegamento del documento alla registrazione
			IF @Documento = 'D'
				UPDATE dbo.tblDiwassAllegatiVii
				SET IdRegistrazione = @returnId
				WHERE Id = @IdDocumento;
			ELSE
				UPDATE dbo.tblDiwassMovimenti
				SET IdRegistrazione = @returnId
				WHERE Id = @IdDocumento;

		COMMIT TRANSACTION;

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

	SELECT
		Id = @returnId,
		Avvisi = @avvisi;

END;
GO
GO

-- ===== sql\procedures\uspRifiutiMovimenti_ins_DaMovimentoDiwass.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Crea la bozza (Lock = 2) di una registrazione dai dati di un documento di movimento DIWASS (Allegato I-B) dell'azienda
-- del contesto (Diwass > Allegati I-B, Azioni > Registra nel registro; docs/regole/diwass.md D9), con le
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
			SET @returnMessage = 'Allegato I-B non trovato nell''azienda del contesto';
			GOTO BRANCH_END;
		END
		IF @stato = 'CANCELLED'
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''Allegato I-B è annullato su DIWASS: non si registra';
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
			SET @returnMessage = 'L''Allegato I-B ha già la registrazione n. ' + CAST(@esistenteNumero AS VARCHAR(10)) + ' del ' + CONVERT(VARCHAR(10), @esistenteData, 103);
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
GO

-- ===== sql\procedures\uspRifiutiMovimenti_ins_DaAllegatoVii.sql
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
GO

-- ===== sql\procedures\uspRifiutiRegistrazioni_del.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE [dbo].[uspRifiutiRegistrazioni_del]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@Reset BIT = 0,
	@IsMultipla BIT = 0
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

		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		DECLARE @lock INT = (SELECT Lock
		FROM dbo.tblRifiutiRegistrazioni
		WHERE Id = @Id);

		-- Se @Id è una registrazione di rettifica, @idOriginaleRettifica è l'Id della registrazione
		-- rettificata (tblRentriRegistrazioniRettifiche.Id) - NULL per una registrazione normale.
		DECLARE @idOriginaleRettifica CHAR(16) = (SELECT Id
		FROM dbo.tblRentriRegistrazioniRettifiche
		WHERE IdRettifica = @Id);

		IF @lock IS NULL
		BEGIN
			-- Idempotenza: registrazione mai esistita o già cancellata (es. doppio invio della
			-- richiesta di annullamento lato UI) — trattata come cancellazione già avvenuta con
			-- successo, non come errore. Salta anche il controllo di titolarità sottostante e
			-- l'intera catena Lock, che non hanno senso su un record inesistente.
			SET @returnValue = 0;
		END
		ELSE
		BEGIN

		IF NOT EXISTS (
			SELECT 1
			FROM
				dbo.tblRifiutiRegistrazioni r
				INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
				INNER JOIN dbo.tblRifiutiRegistri g ON m.IdRegistro = g.Id
				INNER JOIN dbo.ufnSedi_get_SediInterneBySessione_List(@IdSessione) i ON g.IdSede = i.Id
			WHERE r.Id = @Id)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Una registrazione di rettifica non ancora inviata al RENTRI è sempre cancellata in modo
		-- irreversibile (mai soft-delete/Undo, vedi sotto) tramite una modale dedicata con conferma
		-- esplicita: la cancellazione multipla (checkbox in elenco) non è ammessa su di essa.
		IF @IsMultipla = 1 AND @idOriginaleRettifica IS NOT NULL AND NOT EXISTS (
			SELECT 1
			FROM dbo.tblRifiutiRegistrazioni
			WHERE
				Id = @Id
				AND RentriIdentificativo IS NOT NULL
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Una registrazione di rettifica non ancora inviata al RENTRI va cancellata singolarmente';
			GOTO BRANCH_END;
		END

		DECLARE @idMovimento CHAR(16);
		DECLARE @idFormulario CHAR(16);
		DECLARE @operazione CHAR(1);
		DECLARE @idOperazione CHAR(1);
		DECLARE @isFormulario BIT;
		DECLARE @rentriIdentificativo VARCHAR(20);
		DECLARE @rentriData DATETIME2(0);
		DECLARE @conservazioneSostitutiva BIT;

		-- ── CASO 1: registrazione attiva (Lock = 0) → soft delete, o hard delete se è una rettifica ──
		IF @lock = 0
		BEGIN
			SELECT @rentriIdentificativo = RentriIdentificativo, @rentriData = RentriData, @conservazioneSostitutiva = ConservazioneSostitutiva
			FROM dbo.tblRifiutiRegistrazioni
			WHERE Id = @Id;

			-- Una registrazione già trasmessa a RENTRI non può più essere cancellata (vale anche per una rettifica)
			IF @rentriIdentificativo IS NOT NULL OR @rentriData IS NOT NULL
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'La registrazione è già stata inviata al RENTRI: non può più essere cancellata';
				GOTO BRANCH_END;
			END

			-- Una registrazione bloccata per la conservazione sostitutiva non può più essere cancellata
			IF ISNULL(@conservazioneSostitutiva, 0) = 1
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'La registrazione è bloccata per la conservazione sostitutiva: non può più essere cancellata';
				GOTO BRANCH_END;
			END

			IF EXISTS (
				SELECT 1
				FROM dbo.tblRifiutiRegistrazioniRelazioni a
				INNER JOIN dbo.tblRifiutiRegistrazioni r ON a.IdParent = r.Id
				WHERE
					a.Id = @Id
					AND r.Lock < 2
			)
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'Una registrazione associata ad altre non può essere cancellata';
				GOTO BRANCH_END;
			END

			-- Recupero dati registrazione
			SELECT
				@idMovimento = r.IdMovimento,
				@idFormulario = f.Id,
				@operazione = r.Operazione,
				@idOperazione = m.IdOperazione
			FROM
				dbo.tblRifiutiRegistrazioni r
				INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
				LEFT JOIN dbo.tblRifiutiFormulari f ON m.Id = f.IdMovimento
			WHERE r.Id = @Id;

			IF @idOriginaleRettifica IS NOT NULL
			BEGIN
				-- Rettifica confermata (Lock = 0) ma non ancora inviata al RENTRI: cancellazione sempre
				-- irreversibile (punto 6 della specifica, mai passa da Lock = 4/Undo), hard delete completo
				-- della rettifica, stessa sequenza del CASO 3 sotto. L'originale non e' mai stato modificato:
				-- cancellando la rettifica tornano operativi i valori precedenti (quelli scritti dalla rettifica
				-- confermata precedente o i valori propri dell'originale; per un annullamento, la quantita'
				-- piena). Va quindi rifiutata se nel frattempo le relazioni carico/scarico si sono basate sui
				-- valori rettificati e con i valori precedenti una giacenza andrebbe sotto zero. Una rettifica
				-- non applicata a Ecomatico (valori operativi = precedenti) si cancella sempre.
				BEGIN TRANSACTION;

					DECLARE @isAnnullamentoRettifica BIT = (SELECT ISNULL(Annullata, 0)
					FROM dbo.tblRentriRegistrazioniRettifiche
					WHERE
						Id = @idOriginaleRettifica
						AND IdRettifica = @Id
					);

					-- Relazioni attive dell'originale (controparte non in bozza e non annullata), bloccate fino
					-- alla fine della transazione: nessuna nuova associazione puo' nascere durante il controllo
					DECLARE @relazioni TABLE (Id CHAR(16), IdParent CHAR(16), Quantita DECIMAL(18, 2));
					INSERT @relazioni (Id, IdParent, Quantita)
					SELECT l.Id, l.IdParent, l.Quantita
					FROM
						dbo.tblRifiutiRegistrazioniRelazioni l WITH (UPDLOCK, HOLDLOCK)
						INNER JOIN dbo.tblRifiutiRegistrazioni r ON l.Id = r.Id
						INNER JOIN dbo.tblRifiutiRegistrazioni rp ON l.IdParent = rp.Id
						INNER JOIN dbo.viewRifiutiRegistrazioniEffettive v ON l.Id = v.Id
						INNER JOIN dbo.viewRifiutiRegistrazioniEffettive vp ON l.IdParent = vp.Id
					WHERE
						(
						l.Id = @idOriginaleRettifica
						OR l.IdParent = @idOriginaleRettifica
						)
						AND l.Quantita > 0
						AND r.Lock < 2
						AND rp.Lock < 2
						AND
							(
							v.IsAnnullata = 0
							OR l.Id = @idOriginaleRettifica
							)
						AND
							(
							vp.IsAnnullata = 0
							OR l.IdParent = @idOriginaleRettifica
							);

					IF @isAnnullamentoRettifica = 0 AND EXISTS (SELECT 1
					FROM @relazioni)
					BEGIN
						-- Correzione: valori operativi senza questa rettifica = quelli scritti dall'ultima altra
						-- rettifica confermata, altrimenti i valori propri dell'originale
						DECLARE @precIdEer CHAR(6), @precIdStatoFisico CHAR(1), @precIdUnitaMisura CHAR(2), @precQuantita DECIMAL(18, 2);

						SELECT
							@precIdEer = IdEer,
							@precIdStatoFisico = IdStatoFisico,
							@precIdUnitaMisura = IdUnitaMisura,
							@precQuantita = Quantita
						FROM dbo.ufnRifiutiRegistrazioni_get_RettificaOperativa(@Id, NULL, NULL, NULL, NULL);

						IF EXISTS (
							SELECT 1
							FROM dbo.viewRifiutiRegistrazioniEffettive
							WHERE
								Id = @idOriginaleRettifica
								AND
									(
									ISNULL(@precIdEer, '') <> ISNULL(IdEer, '')
									OR ISNULL(@precIdStatoFisico, '') <> ISNULL(IdStatoFisico, '')
									OR ISNULL(@precIdUnitaMisura, '') <> ISNULL(IdUnitaMisura, '')
									)
						)
						OR ISNULL(@precQuantita, 0) < (SELECT ISNULL(SUM(Quantita), 0)
						FROM @relazioni
						WHERE Id = @idOriginaleRettifica)
						OR ISNULL(@precQuantita, 0) < (SELECT ISNULL(SUM(Quantita), 0)
						FROM @relazioni
						WHERE IdParent = @idOriginaleRettifica)
						BEGIN
							ROLLBACK TRANSACTION;
							SET @returnValue = -1;
							SET @returnMessage = 'La registrazione rettificata è stata associata ad altre con i valori corretti: la rettifica non può più essere cancellata';
							GOTO BRANCH_END;
						END
					END

					-- Annullamento di uno scarico: cancellandolo lo scarico torna a consumare i suoi carichi, che
					-- nel frattempo potrebbero essere stati scaricati da altre registrazioni. (Un carico annullato
					-- invece non poteva essere consumato ne' associato: torna disponibile senza problemi.)
					IF @isAnnullamentoRettifica = 1 AND EXISTS (
						SELECT 1
						FROM
							@relazioni l
							INNER JOIN dbo.viewRifiutiRegistrazioniEffettive vc ON l.Id = vc.Id
							INNER JOIN dbo.tblRifiutiRegistrazioni ro ON l.IdParent = ro.Id
						WHERE
							l.IdParent = @idOriginaleRettifica
							AND ro.Operazione = 'S'
							AND vc.Quantita < l.Quantita + ( SELECT ISNULL(SUM(l2.Quantita), 0) FROM dbo.tblRifiutiRegistrazioniRelazioni l2 INNER JOIN dbo.tblRifiutiRegistrazioni rp2 ON l2.IdParent = rp2.Id INNER JOIN dbo.viewRifiutiRegistrazioniEffettive vp2 ON l2.IdParent = vp2.Id WHERE l2.Id = l.Id AND rp2.Operazione = 'S' AND l2.IdParent <> @idOriginaleRettifica AND l2.Quantita > 0 AND rp2.Lock < 2 AND vp2.IsAnnullata = 0 )
					)
					BEGIN
						ROLLBACK TRANSACTION;
						SET @returnValue = -1;
						SET @returnMessage = 'I carichi dello scarico annullato sono stati scaricati da altre registrazioni: l''annullamento non può più essere cancellato';
						GOTO BRANCH_END;
					END

					DELETE dbo.tblRifiutiRegistrazioniRelazioni
					WHERE
						Id = @Id
						OR IdParent = @Id;
					DELETE dbo.tblRifiutiMovimentiClassiPericolo
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					-- Indirizzi di intervento del formulario unico (art. 230, comma 5): restano con il formulario
					DELETE dbo.tblRifiutiMovimentiSediProduzione
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiMovimentiProduttori
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiMovimentiDestinatari
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiMovimentiTrasportatori
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiMovimentiIntermediari
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiMovimentiLog
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiRegistrazioniEtichette
					WHERE Id = @Id;
					-- Gestione EoW: tblEoWLottiRifiutiRegistrazioni.IdRegistrazione è NOT NULL (fa parte
					-- della PK composta con IdLotto) - non si può azzerare come il vecchio
					-- tblEoWMovimenti.IdRegistrazione (nullable), va rimossa la riga di collegamento.
					DELETE dbo.tblEoWLottiRifiutiRegistrazioni
					WHERE IdRegistrazione = @Id;
					DELETE dbo.tblRentriRegistrazioniRettifiche
					WHERE
						Id = @idOriginaleRettifica
						AND IdRettifica = @Id;
					-- Allegato VII collegato (nato dalla registrazione o che l'ha creata, docs/regole/diwass.md D5.3 e
					-- D8.6): l'Allegato VII resta e perde la registrazione; così il documento di movimento (D9)
					UPDATE dbo.tblDiwassAllegatiVii
					SET IdRegistrazione = NULL
					WHERE IdRegistrazione = @Id;
					UPDATE dbo.tblDiwassMovimenti
					SET IdRegistrazione = NULL
					WHERE IdRegistrazione = @Id;
					DELETE dbo.tblRifiutiRegistrazioni
					WHERE Id = @Id;
					DELETE dbo.tblRifiutiFormulari
					WHERE
						IdMovimento = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblRifiutiMovimenti
					WHERE
						Id = @idMovimento
						AND @idFormulario IS NULL;
					DELETE dbo.tblIdLog
					WHERE
						Id = @Id
						OR
							(
							Id = @idMovimento
							AND @idFormulario IS NULL
							);
					DELETE dbo.tblId
					WHERE
						Id = @Id
						OR
							(
							Id = @idMovimento
							AND @idFormulario IS NULL
							);

					-- Magazzino EoW allineato al registro operativo: senza questa rettifica l'originale torna ai
					-- valori operativi precedenti; se sono piu' bassi (la correzione cancellata aveva aumentato
					-- una M) le sue allocazioni sui lotti si riducono
					EXEC dbo.uspEoWLottiRifiutiRegistrazioni_upd_Allinea @IdRegistrazione = @idOriginaleRettifica;

				COMMIT TRANSACTION;
			END
			ELSE
			BEGIN
				BEGIN TRANSACTION;
					UPDATE dbo.tblRifiutiRegistrazioni
					SET Lock = 4
					WHERE
						Id = @Id
						AND Lock = 0;

					IF @@ROWCOUNT = 0
					BEGIN
						ROLLBACK TRANSACTION;
						SET @returnValue = -1;
						SET @returnMessage = 'Registrazione non trovata o già eliminata';
						GOTO BRANCH_END;
					END

					IF @Reset = 1
						DELETE dbo.tblIdCancellati
						WHERE IdSessione = @IdSessione;
					ELSE
						DELETE dbo.tblIdCancellati
						WHERE Id = @Id;

					INSERT INTO dbo.tblIdCancellati (Id, IdSessione, [Data])
					VALUES (@Id, @IdSessione, GETDATE());

				COMMIT TRANSACTION;

				EXEC dbo.uspId_upd @Id = @Id, @IdSessione = @IdSessione, @Operazione = 'D';
			END
		END

		-- ── CASO 2: registrazione non confermata (Lock = 1) ──────────────────
		ELSE IF @lock = 1
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Una registrazione non confermata non può essere cancellata';
			GOTO BRANCH_END;
		END

		-- ── CASO 3: registrazione in bozza (Lock = 2) → hard delete ──────────
		ELSE IF @lock = 2
		BEGIN
			SELECT
				@idMovimento = r.IdMovimento,
				@idFormulario = f.Id
			FROM
				dbo.tblRifiutiRegistrazioni r
				LEFT JOIN dbo.tblRifiutiFormulari f ON r.IdMovimento = f.IdMovimento
			WHERE r.Id = @Id;

			BEGIN TRANSACTION;
				DELETE dbo.tblRifiutiRegistrazioniRelazioni
				WHERE
					Id = @Id
					OR IdParent = @Id;
				DELETE dbo.tblRifiutiMovimentiClassiPericolo
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				-- Indirizzi di intervento del formulario unico (art. 230, comma 5): restano con il formulario
				DELETE dbo.tblRifiutiMovimentiSediProduzione
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblRifiutiMovimentiProduttori
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblRifiutiMovimentiDestinatari
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblRifiutiMovimentiTrasportatori
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblRifiutiMovimentiIntermediari
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				-- Mancante in precedenza: dettaglio 1:1 a chiave condivisa (Id NOT NULL) di
				-- tblRifiutiMovimenti, blocca la DELETE su tblRifiutiMovimenti se esistono righe
				-- (stesso gap trovato e corretto in uspRifiutiFormulari_del il 2026-08-21)
				DELETE dbo.tblRifiutiMovimentiLog
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblRifiutiRegistrazioniEtichette
				WHERE Id = @Id;
				-- Gestione EoW: tblEoWLottiRifiutiRegistrazioni.IdRegistrazione è NOT NULL (fa parte
				-- della PK composta con IdLotto) - non si può azzerare come il vecchio
				-- tblEoWMovimenti.IdRegistrazione (nullable), va rimossa la riga di collegamento.
				DELETE dbo.tblEoWLottiRifiutiRegistrazioni
				WHERE IdRegistrazione = @Id;
				-- Bozza di rettifica mai confermata: non ha mai contato nei valori effettivi
				-- (viewRifiutiRegistrazioniEffettive considera solo Lock = 0), basta rimuovere il collegamento.
				DELETE dbo.tblRentriRegistrazioniRettifiche
				WHERE IdRettifica = @Id;
				-- Bozza creata da un Allegato VII (Diwass > Allegati VII, Registra nel registro, docs/regole/diwass.md
				-- D8.6): l'Allegato VII resta e perde la registrazione; così il documento di movimento (D9)
				UPDATE dbo.tblDiwassAllegatiVii
				SET IdRegistrazione = NULL
				WHERE IdRegistrazione = @Id;
				UPDATE dbo.tblDiwassMovimenti
				SET IdRegistrazione = NULL
				WHERE IdRegistrazione = @Id;
				DELETE dbo.tblRifiutiRegistrazioni
				WHERE Id = @Id;
				DELETE dbo.tblRifiutiFormulari
				WHERE
					IdMovimento = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblRifiutiMovimenti
				WHERE
					Id = @idMovimento
					AND @idFormulario IS NULL;
				DELETE dbo.tblIdLog
				WHERE
					Id = @Id
					OR
						(
						Id = @idMovimento
						AND @idFormulario IS NULL
						);
				DELETE dbo.tblId
				WHERE
					Id = @Id
					OR
						(
						Id = @idMovimento
						AND @idFormulario IS NULL
						);
			COMMIT TRANSACTION;
		END

		-- ── CASO 4: Lock in stato non gestito ────────────────────────────────
		ELSE
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La registrazione è già in uno stato non modificabile (Lock = ' + CAST(@lock AS VARCHAR(5)) + ')';
			GOTO BRANCH_END;
		END

		END

		SELECT @returnValue AS ReturnValue;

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
GO

-- ===== sql\procedures\uspSYS_del_RegistroCascade.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE dbo.uspSYS_del_RegistroCascade
    @IdRegistro CHAR(16)    = NULL,
    @Conferma   VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    BEGIN TRY
        DECLARE @returnValue   INT           = 0;
        DECLARE @returnMessage NVARCHAR(200) = NULL;

        SET @IdRegistro = NULLIF(LTRIM(RTRIM(@IdRegistro)), '');
        SET @Conferma   = NULLIF(LTRIM(RTRIM(@Conferma)),   '');

        IF @IdRegistro IS NULL
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Il parametro @IdRegistro non può essere vuoto';
            GOTO BRANCH_END;
        END

        IF NOT EXISTS (SELECT 1 FROM dbo.tblRifiutiRegistri WHERE Id = @IdRegistro)
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Il registro indicato non esiste';
            GOTO BRANCH_END;
        END

        -- Protezione: richiede conferma esplicita per evitare cancellazione accidentale (SP dev-only, non chiamata dall'app)
        IF ISNULL(@Conferma, '') <> 'conferma'
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Passare @Conferma = ''conferma'' per procedere con la cancellazione definitiva';
            GOTO BRANCH_END;
        END

        -- --------------------------------------------------------------------------------------
        -- Fase 1: raccolta degli Id da cancellare (nessuna DELETE eseguita qui). A differenza di
        -- una sede, un registro non possiede etichette/autorizzazioni proprie (sono risorse della
        -- sede, non del registro): non vengono quindi mai toccate da questa SP, solo scollegate
        -- dalle proprie righe di giunzione (che appartengono ai record cancellati, non alla
        -- risorsa condivisa).
        -- --------------------------------------------------------------------------------------
        SELECT Id INTO #RifiutiModelli FROM dbo.tblRifiutiModelli WHERE IdRegistro = @IdRegistro;
        SELECT Id INTO #RifiutiMovimenti FROM dbo.tblRifiutiMovimenti WHERE IdRegistro = @IdRegistro;
        SELECT Id INTO #RifiutiFormulari FROM dbo.tblRifiutiFormulari WHERE IdMovimento IN (SELECT Id FROM #RifiutiMovimenti);
        SELECT Id INTO #RifiutiRegistrazioni FROM dbo.tblRifiutiRegistrazioni WHERE IdMovimento IN (SELECT Id FROM #RifiutiMovimenti);

        -- --------------------------------------------------------------------------------------
        -- Fase 2: cancellazione fisica, dalle foglie verso le radici
        -- --------------------------------------------------------------------------------------
        BEGIN TRANSACTION;

            DELETE FROM dbo.tblRifiutiModelliClassiPericolo WHERE Id IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelliEtichette       WHERE Id IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelli                WHERE Id IN (SELECT Id FROM #RifiutiModelli);

            DELETE FROM dbo.tblRifiutiMovimentiClassiPericolo WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiDestinatari    WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiIntermediari   WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiLog            WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiProduttori     WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiTrasportatori  WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiSediProduzione WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);

            DELETE FROM dbo.tblRifiutiFormulariEtichette           WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiFerroviari WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiMarittimi  WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiTerresti   WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulari                    WHERE Id IN (SELECT Id FROM #RifiutiFormulari);

            -- Gestione EoW: il registro non ha più alcun legame con lotti/allocazioni EoW (che
            -- referenziano solo Sede+Materiale), ma le sue Registrazioni in cancellazione possono
            -- essere referenziate da tblEoWLottiRifiutiRegistrazioni.IdRegistrazione (NOT NULL,
            -- parte della PK composta con IdLotto) - non azzerabile, va rimossa la riga di collegamento.
            DELETE FROM dbo.tblEoWLottiRifiutiRegistrazioni WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);

            DELETE FROM dbo.tblRifiutiRegistrazioniEtichette WHERE Id IN (SELECT Id FROM #RifiutiRegistrazioni);

            -- tblRentriRegistrazioniRettifiche: FK su Id/IdRettifica verso tblRifiutiRegistrazioni,
            -- nessun ON DELETE CASCADE - va rimossa prima, altrimenti la DELETE sottostante fallisce
            -- per violazione FK se una registrazione in cancellazione è coinvolta in una rettifica.
            DELETE FROM dbo.tblRentriRegistrazioniRettifiche
            WHERE Id          IN (SELECT Id FROM #RifiutiRegistrazioni)
               OR IdRettifica IN (SELECT Id FROM #RifiutiRegistrazioni);

            -- tblRifiutiRegistrazioniRelazioni.IdParent è NOT NULL: una registrazione di un ALTRO
            -- registro (non in cancellazione) può avere come genitore una registrazione di questo
            -- registro. Non essendo azzerabile, la riga di relazione va cancellata anche quando
            -- appartiene a quell'altra registrazione - perde il collegamento e la relativa
            -- Quantita/Pos. Stessa logica "UPDATE=NULL dove possibile, DELETE dove NOT NULL"
            -- applicata alle risorse condivise di uspSYS_del_SedeInternaCascade.
            DECLARE @relazioniEsterneRimosse INT = (
                SELECT COUNT(*) FROM dbo.tblRifiutiRegistrazioniRelazioni
                WHERE IdParent IN (SELECT Id FROM #RifiutiRegistrazioni)
                  AND Id NOT IN (SELECT Id FROM #RifiutiRegistrazioni)
            );
            DELETE FROM dbo.tblRifiutiRegistrazioniRelazioni
            WHERE Id       IN (SELECT Id FROM #RifiutiRegistrazioni)
               OR IdParent IN (SELECT Id FROM #RifiutiRegistrazioni);

            -- tblDiwassAllegatiVii.IdRegistrazione: l'Allegato VII resta, perde solo la registrazione di partenza
            UPDATE dbo.tblDiwassAllegatiVii SET IdRegistrazione = NULL WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            -- tblDiwassMovimenti.IdRegistrazione: il documento di movimento resta, perde la registrazione
            UPDATE dbo.tblDiwassMovimenti SET IdRegistrazione = NULL WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            DELETE FROM dbo.tblRifiutiRegistrazioni WHERE Id IN (SELECT Id FROM #RifiutiRegistrazioni);

            DELETE FROM dbo.tblRifiutiMovimenti WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);

            -- tblRifiutiLimiti.IdRegistro è nullable e il Limite appartiene alla Sede (non al
            -- Registro, non toccato da questa SP): cancellando solo il Registro il Limite resta
            -- valido, perde solo lo scoping specifico al registro (torna a valere sull'intera sede).
            DECLARE @limitiScollegati INT;
            UPDATE dbo.tblRifiutiLimiti SET IdRegistro = NULL WHERE IdRegistro = @IdRegistro;
            SET @limitiScollegati = @@ROWCOUNT;

            -- Importazioni da RENTRI del registro (FK su IdRegistro, nessun ON DELETE CASCADE): anteprime e storico;
            -- le tabelle figlie (movimenti, anomalie, soggetti, relazioni, causali) si cancellano a cascata
            DELETE FROM dbo.tblRentriImportazioni WHERE IdRegistro = @IdRegistro;

            -- tblRentriRegistri è 1:1 a chiave condivisa (Id NOT NULL, nessun ON DELETE CASCADE):
            -- va rimosso prima, altrimenti la DELETE sottostante fallisce per violazione FK.
            DELETE FROM dbo.tblRentriRegistri WHERE Id = @IdRegistro;

            DELETE FROM dbo.tblRifiutiRegistri WHERE Id = @IdRegistro;

            -- Pulizia del generatore di Id condiviso (dbo.uspId_get)
            SELECT Id INTO #IdDaRipulire FROM (
                SELECT Id FROM #RifiutiModelli
                UNION SELECT Id FROM #RifiutiMovimenti
                UNION SELECT Id FROM #RifiutiFormulari
                UNION SELECT Id FROM #RifiutiRegistrazioni
                UNION SELECT @IdRegistro
            ) x;

            DELETE dbo.tblIdCancellati WHERE Id IN (SELECT Id FROM #IdDaRipulire);
            DELETE dbo.tblIdLog        WHERE Id IN (SELECT Id FROM #IdDaRipulire);
            DELETE dbo.tblId           WHERE Id IN (SELECT Id FROM #IdDaRipulire);

        COMMIT TRANSACTION;

        SET @returnMessage = CONCAT(
            'Cancellazione completata. Movimenti rimossi: ', (SELECT COUNT(*) FROM #RifiutiMovimenti),
            ', Modelli rimossi: ', (SELECT COUNT(*) FROM #RifiutiModelli),
            ', Formulari rimossi: ', (SELECT COUNT(*) FROM #RifiutiFormulari),
            ', Registrazioni rimosse: ', (SELECT COUNT(*) FROM #RifiutiRegistrazioni),
            '. Relazioni di altre registrazioni scollegate: ', @relazioniEsterneRimosse,
            '. Limiti rifiuti scollegati dal registro: ', @limitiScollegati, '.');

        SELECT @returnValue AS ReturnValue, @returnMessage AS ReturnMessage;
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

-- ===== sql\procedures\uspSYS_del_RifiutiMovimentiCascade.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE dbo.uspSYS_del_RifiutiMovimentiCascade
    @Conferma VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    BEGIN TRY
        DECLARE @returnValue   INT           = 0;
        DECLARE @returnMessage NVARCHAR(200) = NULL;

        SET @Conferma = dbo.ufnStringhe_get_SenzaSpazi(@Conferma, 0, 1);

        -- Protezione: richiede conferma esplicita per evitare cancellazione accidentale
        IF ISNULL(@Conferma, '') <> 'conferma'
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Passare @Conferma = ''conferma'' per procedere con la cancellazione definitiva';
            GOTO BRANCH_END;
        END

        SELECT Id INTO #tm FROM dbo.tblRifiutiMovimenti;
        SELECT Id INTO #tr FROM dbo.tblRifiutiRegistrazioni;
        SELECT Id INTO #tf FROM dbo.tblRifiutiFormulari;

        BEGIN TRANSACTION;
            DELETE dbo.tblRifiutiRegistrazioniRelazioni  WHERE Id       IN (SELECT Id FROM #tr) OR IdParent IN (SELECT Id FROM #tr);
            DELETE dbo.tblRifiutiMovimentiClassiPericolo WHERE Id       IN (SELECT Id FROM #tm);
            DELETE dbo.tblRifiutiMovimentiTrasportatori  WHERE Id       IN (SELECT Id FROM #tm);
            DELETE dbo.tblRifiutiMovimentiDestinatari    WHERE Id       IN (SELECT Id FROM #tm);
            DELETE dbo.tblRifiutiMovimentiIntermediari   WHERE Id       IN (SELECT Id FROM #tm);
            DELETE dbo.tblRifiutiMovimentiProduttori     WHERE Id       IN (SELECT Id FROM #tm);
            DELETE dbo.tblRifiutiMovimentiSediProduzione WHERE Id       IN (SELECT Id FROM #tm);
            DELETE dbo.tblRifiutiFormulariEtichette      WHERE Id       IN (SELECT Id FROM #tf);
            -- Mancanti nell'originale uspRifiutiMovimenti_del_All: sono dettagli 1:1 a chiave
            -- condivisa (Id NOT NULL) di tblRifiutiFormulari, quindi bloccano la DELETE successiva
            -- su tblRifiutiFormulari con un errore FK se anche una sola riga esiste.
            DELETE dbo.tblRifiutiFormulariTrasportiFerroviari WHERE Id  IN (SELECT Id FROM #tf);
            DELETE dbo.tblRifiutiFormulariTrasportiMarittimi  WHERE Id  IN (SELECT Id FROM #tf);
            DELETE dbo.tblRifiutiFormulariTrasportiTerresti   WHERE Id  IN (SELECT Id FROM #tf);
            DELETE dbo.tblRifiutiRegistrazioniEtichette  WHERE Id       IN (SELECT Id FROM #tr);
            -- Gestione EoW: tblEoWLottiRifiutiRegistrazioni.IdRegistrazione referenzia le
            -- Registrazioni che stanno per essere cancellate ed è NOT NULL (parte della PK
            -- composta con IdLotto) - non azzerabile come il vecchio tblEoWMovimenti.IdRegistrazione
            -- (nullable), va rimossa la riga di collegamento; i Lotti/Allocazioni restano intatti.
            DELETE dbo.tblEoWLottiRifiutiRegistrazioni WHERE IdRegistrazione IN (SELECT Id FROM #tr);
            -- tblRentriRegistrazioniRettifiche: FK su Id/IdRettifica verso tblRifiutiRegistrazioni,
            -- nessun ON DELETE CASCADE - va svuotata prima, altrimenti la DELETE sottostante fallisce
            -- per violazione FK se esiste anche una sola rettifica.
            DELETE dbo.tblRentriRegistrazioniRettifiche;
            DELETE dbo.tblRifiutiFormulari;
            -- tblDiwassAllegatiVii.IdRegistrazione: gli Allegati VII restano, perdono la registrazione di partenza
            UPDATE dbo.tblDiwassAllegatiVii SET IdRegistrazione = NULL WHERE IdRegistrazione IS NOT NULL;
            -- tblDiwassMovimenti.IdRegistrazione: i documenti di movimento restano, perdono la registrazione
            UPDATE dbo.tblDiwassMovimenti SET IdRegistrazione = NULL WHERE IdRegistrazione IS NOT NULL;
            DELETE dbo.tblRifiutiRegistrazioni;
            DELETE dbo.tblRifiutiMovimentiLog;
            DELETE dbo.tblRifiutiMovimenti;
            DELETE dbo.tblIdCancellati WHERE Id IN (SELECT Id FROM #tr) OR Id IN (SELECT Id FROM #tm) OR Id IN (SELECT Id FROM #tf);
            DELETE dbo.tblIdLog        WHERE Id IN (SELECT Id FROM #tr) OR Id IN (SELECT Id FROM #tm) OR Id IN (SELECT Id FROM #tf);
            DELETE dbo.tblId           WHERE Id IN (SELECT Id FROM #tr) OR Id IN (SELECT Id FROM #tm) OR Id IN (SELECT Id FROM #tf);
        COMMIT TRANSACTION;

        SET @returnMessage = CONCAT(
            'Cancellazione completata. Movimenti rimossi: ', (SELECT COUNT(*) FROM #tm),
            ', Registrazioni rimosse: ', (SELECT COUNT(*) FROM #tr),
            ', Formulari rimossi: ', (SELECT COUNT(*) FROM #tf), '.');

        SELECT @returnValue AS ReturnValue, @returnMessage AS ReturnMessage;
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

-- ===== sql\procedures\uspSYS_del_SedeEsternaCascade.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE dbo.uspSYS_del_SedeEsternaCascade
    @IdSede   CHAR(16)    = NULL,
    @Conferma VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    BEGIN TRY
        DECLARE @returnValue   INT           = 0;
        DECLARE @returnMessage NVARCHAR(200) = NULL;

        SET @IdSede   = NULLIF(LTRIM(RTRIM(@IdSede)),   '');
        SET @Conferma = NULLIF(LTRIM(RTRIM(@Conferma)), '');

        IF @IdSede IS NULL
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Il parametro @IdSede non può essere vuoto';
            GOTO BRANCH_END;
        END

        IF NOT EXISTS (SELECT 1 FROM dbo.tblSedi WHERE Id = @IdSede AND InternaEsterna = 'E')
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'La sede indicata non esiste o non è una sede esterna';
            GOTO BRANCH_END;
        END

        -- Protezione: richiede conferma esplicita per evitare cancellazione accidentale (SP dev-only, non chiamata dall'app)
        IF ISNULL(@Conferma, '') <> 'conferma'
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Passare @Conferma = ''conferma'' per procedere con la cancellazione definitiva';
            GOTO BRANCH_END;
        END

        -- Sede di partenza + eventuali sotto-sedi collegate tramite tblSedi.IdParent (es. altre
        -- sedi/filiali dello stesso cliente/fornitore esterno), a qualunque profondità. A
        -- differenza di una sede interna, da una sede esterna NON si scende mai tramite
        -- IdAziendaInterna (punta sempre in alto verso la sede interna che la gestisce, mai verso
        -- un'altra sede da cancellare) né tramite tblSediEsterne.IdSedeInterna (stesso concetto).
        -- COLLATE DATABASE_DEFAULT esplicito: senza, la colonna erediterebbe la collation di tempdb
        -- (non convertita insieme al DB, vedi project_collation_conversion), in conflitto con le
        -- colonne CHAR(16) del database nei confronti/JOIN sottostanti.
        CREATE TABLE #Sedi (Id CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY);
        INSERT INTO #Sedi (Id) VALUES (@IdSede);

        DECLARE @nuoveRighe INT = 1;
        WHILE @nuoveRighe > 0
        BEGIN
            INSERT INTO #Sedi (Id)
            SELECT DISTINCT s.Id
            FROM dbo.tblSedi s
            INNER JOIN #Sedi c ON s.IdParent = c.Id
            WHERE NOT EXISTS (SELECT 1 FROM #Sedi t WHERE t.Id = s.Id);

            SET @nuoveRighe = @@ROWCOUNT;
        END

        DECLARE @totaleSedi INT = (SELECT COUNT(*) FROM #Sedi);

        -- --------------------------------------------------------------------------------------
        -- Fase 1: raccolta degli Id da cancellare (nessuna DELETE eseguita qui). Stessa struttura
        -- generica di uspSYS_del_SedeInternaCascade: tutte queste tabelle referenziano tblSedi.Id
        -- indipendentemente dal tipo (interna/esterna), anche se in pratica per una sede esterna
        -- oggi solo Autorizzazioni e Movimenti risultano popolati (verificato). Gestione EoW esclusa:
        -- i Magazzini EoW sono di sede interna (confermato dall'utente), una sede esterna non ne ha
        -- di propri - può però avere un proprio Registro/Registrazioni referenziati da movimenti EoW
        -- di un magazzino interno, gestiti più sotto.
        -- --------------------------------------------------------------------------------------
        SELECT Id INTO #Etichette FROM dbo.tblEtichette WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #Calendari FROM dbo.tblCalendari WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #Eventi FROM dbo.tblEventi WHERE IdCalendario IN (SELECT Id FROM #Calendari);
        SELECT Id INTO #Tipi FROM dbo.tblTipi WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #TipiProprieta FROM dbo.tblTipiProprieta WHERE Id IN (SELECT Id FROM #Tipi);
        SELECT Id INTO #Persone FROM dbo.tblPersone WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #Oggetti FROM dbo.tblOggetti WHERE IdSede IN (SELECT Id FROM #Sedi);

        -- Anagrafica estesa: schede cliente/fornitore sul soggetto
        SELECT Id INTO #ClientiFornitori FROM dbo.tblClientiFornitori WHERE IdSede IN (SELECT Id FROM #Sedi);
        -- Fatture delle schede cliente/fornitore del soggetto
        SELECT Id INTO #Fatture FROM dbo.tblFatture WHERE IdClienteFornitore IN (SELECT Id FROM #ClientiFornitori);        SELECT Id INTO #Amministratori FROM dbo.tblAmministratori WHERE IdSede IN (SELECT Id FROM #Sedi);

        -- tblSedi/tblPersone/tblOggetti sono sottotipi a chiave condivisa di tblOsepe (stesso Id)
        SELECT Id INTO #OsepeIds FROM (
            SELECT Id FROM #Sedi
            UNION
            SELECT Id FROM #Persone
            UNION
            SELECT Id FROM #Oggetti
        ) x;

        SELECT Id INTO #RifiutiRegistri FROM dbo.tblRifiutiRegistri WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #RifiutiAutorizzazioni FROM dbo.tblRifiutiAutorizzazioni WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #RifiutiModelli FROM dbo.tblRifiutiModelli WHERE IdRegistro IN (SELECT Id FROM #RifiutiRegistri);

        -- tblRifiutiLimiti* non è mai popolato per una sede esterna (i Limiti si possono creare
        -- solo su sedi interne, confermato dall'utente): a differenza di uspSYS_del_SedeInternaCascade,
        -- qui non serve raccoglierlo/cancellarlo.

        SELECT Id INTO #RifiutiMovimenti
        FROM dbo.tblRifiutiMovimenti
        WHERE IdSedeProduttoreDetentore IN (SELECT Id FROM #Sedi)
           OR IdSedeDestinatario        IN (SELECT Id FROM #Sedi)
           OR IdSedeTrasportatore1      IN (SELECT Id FROM #Sedi)
           OR IdSedeIntermediario1      IN (SELECT Id FROM #Sedi)
           OR IdRegistro                IN (SELECT Id FROM #RifiutiRegistri);

        SELECT Id INTO #RifiutiFormulari FROM dbo.tblRifiutiFormulari WHERE IdMovimento IN (SELECT Id FROM #RifiutiMovimenti);
        SELECT Id INTO #RifiutiRegistrazioni FROM dbo.tblRifiutiRegistrazioni WHERE IdMovimento IN (SELECT Id FROM #RifiutiMovimenti);

        SELECT Id INTO #Scadenze
        FROM dbo.tblScadenze
        WHERE IdEvento IN (SELECT Id FROM #Eventi)
           OR IdTipo   IN (SELECT Id FROM #Tipi);

        SELECT Id INTO #Servizi
        FROM dbo.tblServizi
        WHERE IdEvento      IN (SELECT Id FROM #Eventi)
           OR IdRichiedente IN (SELECT Id FROM #Sedi)
           OR IdTipo        IN (SELECT Id FROM #Tipi);

        -- tblAreeSediInterne/tblAreeOsepe sono giunzioni a chiave composita verso risorse condivise
        -- a livello di Dominio (tblAree), non di proprietà della sede: si cancellano solo le righe
        -- di giunzione, mai tblAree stessa.
        SELECT Id, IdSede  INTO #AreeSediInterne FROM dbo.tblAreeSediInterne WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id, IdOsepe INTO #AreeOsepe       FROM dbo.tblAreeOsepe       WHERE IdOsepe IN (SELECT Id FROM #OsepeIds);

        -- Fatturazione: righe e rate delle fatture della cascata e pagamenti che coprono le loro
        -- rate, raccolti qui per la pulizia finale degli Id. Un pagamento che copre anche rate di
        -- altre fatture non viene cancellato: la pulizia toglie solo gli Id dei pagamenti che alla
        -- fine non esistono più
        SELECT Id INTO #FattureRighe FROM dbo.tblFattureRighe WHERE IdFattura IN (SELECT Id FROM #Fatture);
        SELECT Id INTO #FattureRate FROM dbo.tblFattureRate WHERE IdFattura IN (SELECT Id FROM #Fatture);
        SELECT DISTINCT rp.IdPagamento AS Id INTO #PagamentiCandidati
        FROM dbo.tblFattureRatePagamenti rp
        WHERE rp.IdRata IN (SELECT Id FROM #FattureRate);

        -- Offerte e contratti: offerte e contratti delle schede cliente del soggetto
        SELECT Id INTO #OfferteContratti FROM dbo.tblOfferteContratti
        WHERE IdClienteFornitore IN (SELECT Id FROM #ClientiFornitori);

        -- --------------------------------------------------------------------------------------
        -- Fase 2: cancellazione fisica, dalle foglie verso le radici
        -- --------------------------------------------------------------------------------------
        BEGIN TRANSACTION;

            -- Offerte e contratti, per primi: referenziano fatture, schede cliente, etichette, tipi e
            -- sedi cancellati più sotto. I documenti fatturabili (registrazioni, servizi) hanno lo
            -- stesso Id del documento. Gli importi dei contratti cancellati restano all'azienda
            -- interna, senza contratto
            DELETE FROM dbo.tblFattureDocumenti
            WHERE
                Id IN (SELECT Id FROM #RifiutiRegistrazioni)
                OR Id IN (SELECT Id FROM #Servizi)
                OR IdFattura IN (SELECT Id FROM #Fatture)
                OR IdClienteFornitore IN (SELECT Id FROM #ClientiFornitori)
                OR IdOffertaContratto IN (SELECT Id FROM #OfferteContratti);
            DELETE FROM dbo.tblOfferteContrattiImporti WHERE IdOffertaContratto IN (SELECT Id FROM #OfferteContratti);
            DELETE FROM dbo.tblOfferteContratti WHERE Id IN (SELECT Id FROM #OfferteContratti);
            -- Importi che citano una sede, un'etichetta o un tipo della cascata: perdono solo la variabile
            UPDATE dbo.tblImportiRifiuti SET IdProduttoreParent = NULL WHERE IdProduttoreParent IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdProduttore = NULL WHERE IdProduttore IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdTrasportatore = NULL WHERE IdTrasportatore IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdDestinatario = NULL WHERE IdDestinatario IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdIntermediario = NULL WHERE IdIntermediario IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdEtichetta = NULL WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            UPDATE dbo.tblImportiMagazzino SET IdDestinatarioParent = NULL WHERE IdDestinatarioParent IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiMagazzino SET IdDestinatario = NULL WHERE IdDestinatario IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiMagazzino SET IdEtichetta = NULL WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            UPDATE dbo.tblImportiServizi SET IdRichiedenteParent = NULL WHERE IdRichiedenteParent IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiServizi SET IdRichiedente = NULL WHERE IdRichiedente IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiServizi SET IdEtichetta = NULL WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            UPDATE dbo.tblImportiServizi SET IdTipo = NULL WHERE IdTipo IN (SELECT Id FROM #Tipi);
            -- Righe di listino su una persona o un oggetto della cascata: perdono la risorsa
            DELETE FROM dbo.tblImportiRigheServizi WHERE IdOsepe IN (SELECT Id FROM #OsepeIds);

            DELETE FROM dbo.tblRifiutiAutorizzazioniAttivita         WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniConducenti       WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniEer              WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniTarghe           WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniTargheEerEsclusi WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);

            DELETE FROM dbo.tblRifiutiModelliClassiPericolo WHERE Id IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelliEtichette       WHERE Id IN (SELECT Id FROM #RifiutiModelli);
            -- FK NO_ACTION verso tblRifiutiModelli: righe della generazione automatica dei carichi
            -- (IdModello NOT NULL, si cancellano) e movimenti creati dal modello (IdModello nullable,
            -- perdono solo il collegamento)
            DELETE ae
            FROM dbo.tblRifiutiModelliRegistrazioniAutoEtichette ae
            INNER JOIN dbo.tblRifiutiModelliRegistrazioniAuto a ON ae.Id = a.Id
            WHERE a.IdModello IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelliRegistrazioniAuto WHERE IdModello IN (SELECT Id FROM #RifiutiModelli);
            UPDATE dbo.tblRifiutiMovimenti SET IdModello = NULL WHERE IdModello IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelli                WHERE Id IN (SELECT Id FROM #RifiutiModelli);

            DELETE FROM dbo.tblRifiutiMovimentiClassiPericolo WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiDestinatari    WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiIntermediari   WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiLog            WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiProduttori     WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiTrasportatori  WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            -- Indirizzi di intervento dei formulari unici: dei movimenti cancellati e, negli altri movimenti, quelli
            -- che sono una delle sedi cancellate
            DELETE FROM dbo.tblRifiutiMovimentiSediProduzione WHERE Id IN (SELECT Id FROM #RifiutiMovimenti) OR IdSede IN (SELECT Id FROM #Sedi);

            DELETE FROM dbo.tblRifiutiFormulariEtichette             WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiFerroviari   WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiMarittimi    WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiTerresti     WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulari                      WHERE Id IN (SELECT Id FROM #RifiutiFormulari);

            -- Gestione EoW: questa sede esterna non ha lotti/allocazioni EoW propri (che referenziano
            -- solo Sede Interna), ma le sue Registrazioni possono essere referenziate da
            -- tblEoWLottiRifiutiRegistrazioni.IdRegistrazione (NOT NULL, parte della PK composta con
            -- IdLotto) - non azzerabile come il vecchio tblEoWMovimenti.IdRegistrazione (nullable),
            -- va rimossa la riga di collegamento; il Lotto di una sede interna resta intatto.
            DELETE FROM dbo.tblEoWLottiRifiutiRegistrazioni WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);

            DELETE FROM dbo.tblRifiutiRegistrazioniEtichette WHERE Id IN (SELECT Id FROM #RifiutiRegistrazioni);

            -- tblRentriRegistrazioniRettifiche: FK su Id/IdRettifica verso tblRifiutiRegistrazioni,
            -- nessun ON DELETE CASCADE - va rimossa prima, altrimenti la DELETE sottostante fallisce
            -- per violazione FK se una registrazione in cancellazione è coinvolta in una rettifica.
            DELETE FROM dbo.tblRentriRegistrazioniRettifiche
            WHERE Id          IN (SELECT Id FROM #RifiutiRegistrazioni)
               OR IdRettifica IN (SELECT Id FROM #RifiutiRegistrazioni);

            DELETE FROM dbo.tblRifiutiRegistrazioniRelazioni
            WHERE Id       IN (SELECT Id FROM #RifiutiRegistrazioni)
               OR IdParent IN (SELECT Id FROM #RifiutiRegistrazioni);
            -- tblDiwassAllegatiVii.IdRegistrazione: l'Allegato VII resta, perde solo la registrazione di partenza
            UPDATE dbo.tblDiwassAllegatiVii SET IdRegistrazione = NULL WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            -- tblDiwassAllegatiViiSoggetti.IdSede: le sedi cancellate escono dagli Allegati VII DIWASS preparati in Ecomatico;
            -- in quelli ricevuti da DIWASS il soggetto resta con nome e indirizzo letti da DIWASS
            UPDATE x SET IdSede = NULL FROM dbo.tblDiwassAllegatiViiSoggetti x INNER JOIN dbo.tblDiwassAllegatiVii a ON x.Id = a.Id WHERE x.IdSede IN (SELECT Id FROM #Sedi) AND a.Ricevuto = 1;
            DELETE FROM dbo.tblDiwassAllegatiViiSoggetti WHERE IdSede IN (SELECT Id FROM #Sedi);
            -- Documenti di movimento DIWASS: perdono la registrazione; i soggetti restano con nome e indirizzo letti da DIWASS
            UPDATE dbo.tblDiwassMovimenti SET IdRegistrazione = NULL WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            UPDATE dbo.tblDiwassNotificheSoggetti SET IdSede = NULL WHERE IdSede IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblDiwassMovimentiTrasportatori SET IdSede = NULL WHERE IdSede IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblRifiutiRegistrazioni WHERE Id IN (SELECT Id FROM #RifiutiRegistrazioni);

            DELETE FROM dbo.tblRifiutiMovimenti WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);

            -- tblRentriRegistri è 1:1 a chiave condivisa su tblRifiutiRegistri.Id (NOT NULL, nessun
            -- ON DELETE CASCADE): va rimosso prima, altrimenti la DELETE sottostante fallisce per FK.
            -- In pratica un Registro RENTRI appartiene sempre a una sede interna, ma la SP resta
            -- generica per coerenza con la raccolta #RifiutiRegistri già fatta sopra. Lo stesso per le
            -- importazioni da RENTRI (FK su IdRegistro; le tabelle figlie si cancellano a cascata).
            DELETE FROM dbo.tblRentriImportazioni WHERE IdRegistro IN (SELECT Id FROM #RifiutiRegistri);
            DELETE FROM dbo.tblRentriRegistri  WHERE Id IN (SELECT Id FROM #RifiutiRegistri);
            DELETE FROM dbo.tblRifiutiRegistri WHERE Id IN (SELECT Id FROM #RifiutiRegistri);

            DELETE FROM dbo.tblScadenzeOsepe
            WHERE Id      IN (SELECT Id FROM #Scadenze)
               OR IdOsepe IN (SELECT Id FROM #OsepeIds);
            DELETE FROM dbo.tblScadenze WHERE Id IN (SELECT Id FROM #Scadenze);

            DELETE FROM dbo.tblServiziOsepe
            WHERE Id      IN (SELECT Id FROM #Servizi)
               OR IdOsepe IN (SELECT Id FROM #OsepeIds);
            DELETE FROM dbo.tblServizi WHERE Id IN (SELECT Id FROM #Servizi);

            DELETE FROM dbo.tblTipiProprietaVoci WHERE Id IN (SELECT Id FROM #TipiProprieta);
            DELETE FROM dbo.tblTipiProprieta WHERE Id IN (SELECT Id FROM #TipiProprieta);
            DELETE FROM dbo.tblTipi          WHERE Id IN (SELECT Id FROM #Tipi);

            DELETE FROM dbo.tblEventiFirme      WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblEventiProprieta  WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblEventiUtenti     WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblRicorrenzeEccezioni
            WHERE Id       IN (SELECT Id FROM #Eventi)
               OR IdEvento IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblRicorrenze WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblEventi     WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblCalendari  WHERE Id IN (SELECT Id FROM #Calendari);

            -- Risorse riutilizzabili di proprietà della sede: prima di cancellarle si liberano da
            -- eventuali riferimenti di ALTRE sedi non coinvolte nella cascata (stessa logica
            -- ibrida di uspSYS_del_SedeInternaCascade: UPDATE=NULL dove la colonna è nullable,
            -- DELETE della riga di giunzione dove è NOT NULL).
            DECLARE @rifEsterniRimossi INT = 0;

            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneDestinatario = NULL         WHERE IdAutorizzazioneDestinatario         IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneIntermediario1 = NULL       WHERE IdAutorizzazioneIntermediario1       IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneProduttoreDetentore = NULL  WHERE IdAutorizzazioneProduttoreDetentore  IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneTrasportatore1 = NULL       WHERE IdAutorizzazioneTrasportatore1       IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneTrasportatore2 = NULL       WHERE IdAutorizzazioneTrasportatore2       IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;

            DELETE FROM dbo.tblRifiutiMovimentiDestinatari   WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiMovimentiIntermediari  WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiMovimentiProduttori    WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiMovimentiTrasportatori WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;

            DELETE FROM dbo.tblRifiutiFormulariEtichette     WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiModelliEtichette       WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiModelliRegistrazioniAutoEtichette WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiRegistrazioniEtichette WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;

            DELETE FROM dbo.tblEtichette             WHERE Id IN (SELECT Id FROM #Etichette);
            DELETE FROM dbo.tblRifiutiAutorizzazioni WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);

            DELETE FROM dbo.tblPersoneRuoli WHERE Id IN (SELECT Id FROM #Persone);
            DELETE FROM dbo.tblPersone      WHERE Id IN (SELECT Id FROM #Persone);
            DELETE FROM dbo.tblOggetti      WHERE Id IN (SELECT Id FROM #Oggetti);

            -- Modulo Magazzino: una sede esterna può comparire su un DDT come mittente (es. il
            -- fornitore di un DDT ricevuto), destinatario, destinazione o trasportatore
            -- (Articoli/Lotti/Movimenti/Righe sono sempre su sedi interne). Il DDT viene rimosso,
            -- il movimento di magazzino della sede interna resta.
            DELETE FROM dbo.tblMagazziniDdt
            WHERE
                IdMittente IN (SELECT Id FROM #Sedi)
                OR IdDestinatario IN (SELECT Id FROM #Sedi)
                OR IdDestinazione IN (SELECT Id FROM #Sedi)
                OR IdTrasportatore IN (SELECT Id FROM #Sedi);

            -- Anagrafica estesa: schede cliente/fornitore sul soggetto
            -- Fatturazione: fatture con righe, rate e pagamenti (prima delle schede, delle banche e
            -- delle aliquote, che le fatture referenziano)
            DELETE FROM dbo.tblFattureRigheImporti WHERE Id IN (SELECT Id FROM dbo.tblFattureRighe WHERE IdFattura IN (SELECT Id FROM #Fatture));
            DELETE FROM dbo.tblFattureRighe WHERE IdFattura IN (SELECT Id FROM #Fatture);
            SELECT DISTINCT rp.IdPagamento AS Id INTO #Pagamenti
            FROM dbo.tblFattureRatePagamenti rp INNER JOIN dbo.tblFattureRate r ON rp.IdRata = r.Id
            WHERE r.IdFattura IN (SELECT Id FROM #Fatture);
            DELETE FROM dbo.tblFattureRatePagamenti WHERE IdRata IN (SELECT Id FROM dbo.tblFattureRate WHERE IdFattura IN (SELECT Id FROM #Fatture));
            DELETE FROM dbo.tblPagamenti
            WHERE Id IN (SELECT Id FROM #Pagamenti) AND Id NOT IN (SELECT IdPagamento FROM dbo.tblFattureRatePagamenti);
            DELETE FROM dbo.tblFattureRate WHERE IdFattura IN (SELECT Id FROM #Fatture);
            UPDATE dbo.tblFatture SET IdFatturaRiferimento = NULL WHERE IdFatturaRiferimento IN (SELECT Id FROM #Fatture);
            DELETE FROM dbo.tblFatture WHERE Id IN (SELECT Id FROM #Fatture);
            DELETE FROM dbo.tblClientiFornitori WHERE Id IN (SELECT Id FROM #ClientiFornitori);

            -- Anagrafica estesa: schede amministratore del soggetto con i loro amministrati, e il
            -- soggetto tolto dagli amministrati delle altre schede
            DELETE FROM dbo.tblAmministratoriSedi
            WHERE Id IN (SELECT Id FROM #Amministratori) OR IdSede IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblAmministratori WHERE Id IN (SELECT Id FROM #Amministratori);

            -- Giunzioni a chiave composita verso risorse condivise (tblAree non toccata)
            DELETE asi FROM dbo.tblAreeSediInterne asi INNER JOIN #AreeSediInterne t ON t.Id = asi.Id AND t.IdSede  = asi.IdSede;
            DELETE ao  FROM dbo.tblAreeOsepe       ao  INNER JOIN #AreeOsepe       t ON t.Id = ao.Id  AND t.IdOsepe = ao.IdOsepe;
            DELETE FROM dbo.tblUtentiSediInterne WHERE IdSede IN (SELECT Id FROM #Sedi);

            -- tblRentriCredenzialiSedi: giunzione Sede/Credenziale RENTRI, IdSede NOT NULL (nessuna
            -- colonna da azzerare). In pratica associata solo a sedi interne, ma la SP resta generica
            -- per lo stesso motivo della raccolta #RifiutiRegistri sopra.
            DELETE FROM dbo.tblRentriCredenzialiSedi WHERE IdSede IN (SELECT Id FROM #Sedi);

            -- tblDiwassOperatori: collegamento della sede all'operatore DIWASS (FK su tblSedi)
            DELETE FROM dbo.tblDiwassOperatori WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediDatiEstesi WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediIndirizzi WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediRecapiti  WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediEsterne   WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediInterne   WHERE Id IN (SELECT Id FROM #Sedi);

            -- Radice e sotto-sedi cancellate in un'unica istruzione set-based: il vincolo
            -- auto-referenziato IdParent è verificato a fine istruzione (non riga per riga), quindi
            -- non si blocca da solo anche su gerarchie a più livelli.
            DELETE FROM dbo.tblSedi WHERE Id IN (SELECT Id FROM #Sedi);

            -- tblOsepe: supertipo condiviso di Sedi/Persone/Oggetti, cancellato per ultimo
            DELETE FROM dbo.tblOsepe WHERE Id IN (SELECT Id FROM #OsepeIds);

            -- Pulizia del generatore di Id condiviso (dbo.uspId_get), solo per le entità con Id
            -- proprio (non per le tabelle a chiave condivisa/giunzione, già coperte a monte)
            SELECT Id INTO #IdDaRipulire FROM (
                SELECT Id FROM #OsepeIds
                UNION SELECT Id FROM #Calendari
                UNION SELECT Id FROM #Etichette
                UNION SELECT Id FROM #Eventi
                UNION SELECT Id FROM #ClientiFornitori
                UNION SELECT Id FROM #Fatture
                UNION SELECT Id FROM #FattureRighe
                UNION SELECT Id FROM #FattureRate
                UNION SELECT Id FROM #PagamentiCandidati WHERE Id NOT IN (SELECT Id FROM dbo.tblPagamenti)
                UNION SELECT Id FROM #OfferteContratti
                UNION SELECT Id FROM #Amministratori
                UNION SELECT Id FROM #RifiutiAutorizzazioni
                UNION SELECT Id FROM #RifiutiFormulari
                UNION SELECT Id FROM #RifiutiModelli
                UNION SELECT Id FROM #RifiutiMovimenti
                UNION SELECT Id FROM #RifiutiRegistri
                UNION SELECT Id FROM #RifiutiRegistrazioni
                UNION SELECT Id FROM #Scadenze
                UNION SELECT Id FROM #Servizi
                UNION SELECT Id FROM #Tipi
                UNION SELECT Id FROM #TipiProprieta
            ) x;

            DELETE dbo.tblIdCancellati WHERE Id IN (SELECT Id FROM #IdDaRipulire);
            DELETE dbo.tblIdLog        WHERE Id IN (SELECT Id FROM #IdDaRipulire);
            DELETE dbo.tblId           WHERE Id IN (SELECT Id FROM #IdDaRipulire);

        COMMIT TRANSACTION;

        SET @returnMessage = CONCAT('Cancellazione completata. Sedi rimosse: ', @totaleSedi, '. Riferimenti esterni azzerati/rimossi su Etichette/Autorizzazioni condivise: ', @rifEsterniRimossi, '.');

        SELECT @returnValue AS ReturnValue, @returnMessage AS ReturnMessage;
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

-- ===== sql\procedures\uspSYS_del_SedeInternaCascade.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE dbo.uspSYS_del_SedeInternaCascade
    @IdSede   CHAR(16)    = NULL,
    @Conferma VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    BEGIN TRY
        DECLARE @returnValue   INT           = 0;
        DECLARE @returnMessage NVARCHAR(200) = NULL;

        SET @IdSede   = NULLIF(LTRIM(RTRIM(@IdSede)),   '');
        SET @Conferma = NULLIF(LTRIM(RTRIM(@Conferma)), '');

        IF @IdSede IS NULL
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Il parametro @IdSede non può essere vuoto';
            GOTO BRANCH_END;
        END

        IF NOT EXISTS (SELECT 1 FROM dbo.tblSedi WHERE Id = @IdSede AND InternaEsterna = 'I')
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'La sede indicata non esiste o non è una sede interna';
            GOTO BRANCH_END;
        END

        -- Protezione: richiede conferma esplicita per evitare cancellazione accidentale (SP dev-only, non chiamata dall'app)
        IF ISNULL(@Conferma, '') <> 'conferma'
        BEGIN
            SET @returnValue = -1; SET @returnMessage = 'Passare @Conferma = ''conferma'' per procedere con la cancellazione definitiva';
            GOTO BRANCH_END;
        END

        -- Sede di partenza + tutte le sotto-sedi collegate (tblSedi.IdParent, tblSedi.IdAziendaInterna,
        -- tblSediEsterne.IdSedeInterna), a qualunque profondità. Ciclo con deduplica esplicita anziché
        -- CTE ricorsiva: le tre relazioni unite possono formare cicli sui dati reali, e una CTE
        -- ricorsiva pura non deduplica tra un livello e l'altro, rischiando MAXRECURSION anche in
        -- assenza di un vero ciclo logico.
        -- COLLATE DATABASE_DEFAULT esplicito: senza, la colonna erediterebbe la collation di tempdb
        -- (non convertita insieme al DB, vedi project_collation_conversion), in conflitto con le
        -- colonne CHAR(16) del database nei confronti/JOIN sottostanti.
        CREATE TABLE #Sedi (Id CHAR(16) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY);
        INSERT INTO #Sedi (Id) VALUES (@IdSede);

        DECLARE @nuoveRighe INT = 1;
        WHILE @nuoveRighe > 0
        BEGIN
            INSERT INTO #Sedi (Id)
            SELECT DISTINCT x.Id
            FROM (
                SELECT s.Id FROM dbo.tblSedi s INNER JOIN #Sedi c ON s.IdParent = c.Id
                UNION
                SELECT s.Id FROM dbo.tblSedi s INNER JOIN #Sedi c ON s.IdAziendaInterna = c.Id
                UNION
                SELECT se.Id FROM dbo.tblSediEsterne se INNER JOIN #Sedi c ON se.IdSedeInterna = c.Id
            ) x
            WHERE NOT EXISTS (SELECT 1 FROM #Sedi t WHERE t.Id = x.Id);

            SET @nuoveRighe = @@ROWCOUNT;
        END

        DECLARE @totaleSedi INT = (SELECT COUNT(*) FROM #Sedi);

        -- --------------------------------------------------------------------------------------
        -- Fase 1: raccolta degli Id da cancellare (nessuna DELETE eseguita qui)
        -- --------------------------------------------------------------------------------------
        SELECT Id INTO #Etichette FROM dbo.tblEtichette WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #Calendari FROM dbo.tblCalendari WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #Eventi FROM dbo.tblEventi WHERE IdCalendario IN (SELECT Id FROM #Calendari);
        SELECT Id INTO #Tipi FROM dbo.tblTipi WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #TipiProprieta FROM dbo.tblTipiProprieta WHERE Id IN (SELECT Id FROM #Tipi);
        SELECT Id INTO #Persone FROM dbo.tblPersone WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #Oggetti FROM dbo.tblOggetti WHERE IdSede IN (SELECT Id FROM #Sedi);

        -- Gestione EoW: lotti/allocazioni/magazzini specifici EoW di proprietà della sede (solo sedi
        -- interne, IdSede diretto su tutte e tre le tabelle) - vedi project_eow_module_design in
        -- memoria persistente.
        SELECT Id INTO #EoWLotti FROM dbo.tblEoWLotti WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #EoWAllocazioni FROM dbo.tblEoWAllocazioni WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #EoWMagazzini FROM dbo.tblEoWMagazzini WHERE IdSede IN (SELECT Id FROM #Sedi);

        -- Modulo Magazzino: Articoli/Movimenti hanno IdSede = Azienda; Lotti hanno IdSede = sede
        -- operativa (può essere una sede figlia diversa dall'Azienda) - vedi project_magazzino
        -- in memoria persistente.
        SELECT Id INTO #MagArticoli FROM dbo.tblMagazziniArticoli WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #MagLotti FROM dbo.tblMagazziniLotti WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #MagMovimenti FROM dbo.tblMagazziniMovimenti WHERE IdSede IN (SELECT Id FROM #Sedi);

        -- Anagrafica estesa e Fatturazione: schede dell'azienda (o sul soggetto, se nella cascata),
        -- banche/casse e aliquote IVA proprie dell'azienda
        SELECT Id INTO #ClientiFornitori FROM dbo.tblClientiFornitori
        WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi) OR IdSede IN (SELECT Id FROM #Sedi);
        -- Schede amministratore dell'azienda (o su un soggetto della cascata)
        SELECT Id INTO #Amministratori FROM dbo.tblAmministratori
        WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi) OR IdSede IN (SELECT Id FROM #Sedi);
        -- Fatture dell'azienda (o di una scheda della cascata) e conti dell'azienda
        SELECT Id INTO #Fatture FROM dbo.tblFatture
        WHERE IdSede IN (SELECT Id FROM #Sedi) OR IdClienteFornitore IN (SELECT Id FROM #ClientiFornitori);
        SELECT Id INTO #FattureConti FROM dbo.tblFattureConti WHERE IdSede IN (SELECT Id FROM #Sedi);        SELECT Id INTO #BancheCasse FROM dbo.tblBancheCasse WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #AliquoteIva FROM dbo.tblAliquoteIva WHERE IdSede IN (SELECT Id FROM #Sedi);

        -- Dichiarazioni MUD dell'azienda o che citano una sede della cascata
        SELECT Id INTO #RifiutiMud FROM dbo.tblRifiutiMud
        WHERE IdSede IN (SELECT Id FROM #Sedi) OR IdSedeLegale IN (SELECT Id FROM #Sedi) OR IdSedeUnitaLocale IN (SELECT Id FROM #Sedi);

        -- tblSedi/tblPersone/tblOggetti sono sottotipi a chiave condivisa di tblOsepe (stesso Id)
        SELECT Id INTO #OsepeIds FROM (
            SELECT Id FROM #Sedi
            UNION
            SELECT Id FROM #Persone
            UNION
            SELECT Id FROM #Oggetti
        ) x;

        SELECT Id INTO #RifiutiRegistri FROM dbo.tblRifiutiRegistri WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #RifiutiAutorizzazioni FROM dbo.tblRifiutiAutorizzazioni WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #RifiutiModelli FROM dbo.tblRifiutiModelli WHERE IdRegistro IN (SELECT Id FROM #RifiutiRegistri);

        -- tblRifiutiLimiti.IdSede è NOT NULL (proprietà della sede) e IdRegistro è nullable (scoping
        -- opzionale a un registro specifico della stessa sede) - entrambi i rami coperti per sicurezza.
        SELECT Id INTO #RifiutiLimiti FROM dbo.tblRifiutiLimiti
        WHERE IdSede IN (SELECT Id FROM #Sedi) OR IdRegistro IN (SELECT Id FROM #RifiutiRegistri);


        SELECT Id INTO #RifiutiMovimenti
        FROM dbo.tblRifiutiMovimenti
        WHERE IdSedeProduttoreDetentore IN (SELECT Id FROM #Sedi)
           OR IdSedeDestinatario        IN (SELECT Id FROM #Sedi)
           OR IdSedeTrasportatore1      IN (SELECT Id FROM #Sedi)
           OR IdSedeIntermediario1      IN (SELECT Id FROM #Sedi)
           OR IdRegistro                IN (SELECT Id FROM #RifiutiRegistri);

        SELECT Id INTO #RifiutiFormulari FROM dbo.tblRifiutiFormulari WHERE IdMovimento IN (SELECT Id FROM #RifiutiMovimenti);
        SELECT Id INTO #RifiutiRegistrazioni FROM dbo.tblRifiutiRegistrazioni WHERE IdMovimento IN (SELECT Id FROM #RifiutiMovimenti);

        SELECT Id INTO #Scadenze
        FROM dbo.tblScadenze
        WHERE IdEvento IN (SELECT Id FROM #Eventi)
           OR IdTipo   IN (SELECT Id FROM #Tipi);

        SELECT Id INTO #Servizi
        FROM dbo.tblServizi
        WHERE IdEvento      IN (SELECT Id FROM #Eventi)
           OR IdRichiedente IN (SELECT Id FROM #Sedi)
           OR IdTipo        IN (SELECT Id FROM #Tipi);

        -- tblAreeSediInterne/tblAreeOsepe/tblUtentiSediInterne sono giunzioni a chiave composita
        -- verso risorse condivise a livello di Dominio (tblAree, tblUtenti), non di proprietà della
        -- sede: si cancellano solo le righe di giunzione, mai tblAree/tblUtenti stesse.
        SELECT Id, IdSede  INTO #AreeSediInterne FROM dbo.tblAreeSediInterne WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id, IdOsepe INTO #AreeOsepe       FROM dbo.tblAreeOsepe       WHERE IdOsepe IN (SELECT Id FROM #OsepeIds);

        -- Fatturazione: righe e rate delle fatture della cascata e pagamenti che potrebbero essere
        -- cancellati (quelli dell'azienda o delle sue banche e casse, e quelli che coprono rate di
        -- queste fatture), raccolti qui per la pulizia finale degli Id. Un pagamento che copre anche
        -- rate di altre fatture non viene cancellato: la pulizia toglie solo gli Id dei pagamenti
        -- che alla fine non esistono più
        SELECT Id INTO #FattureRighe FROM dbo.tblFattureRighe WHERE IdFattura IN (SELECT Id FROM #Fatture);
        SELECT Id INTO #FattureRate FROM dbo.tblFattureRate WHERE IdFattura IN (SELECT Id FROM #Fatture);
        SELECT Id INTO #PagamentiCandidati FROM (
            SELECT Id FROM dbo.tblPagamenti
            WHERE IdBancaCassa IN (SELECT Id FROM #BancheCasse) OR IdSede IN (SELECT Id FROM #Sedi)
            UNION
            SELECT rp.IdPagamento FROM dbo.tblFattureRatePagamenti rp
            WHERE rp.IdRata IN (SELECT Id FROM #FattureRate)
        ) x;

        -- Offerte e contratti: importi (con le righe) e offerte o contratti dell'azienda, o di una
        -- scheda cliente della cascata
        SELECT Id INTO #Importi FROM dbo.tblImporti WHERE IdSede IN (SELECT Id FROM #Sedi);
        SELECT Id INTO #ImportiRighe FROM dbo.tblImportiRighe WHERE IdImporto IN (SELECT Id FROM #Importi);
        SELECT Id INTO #OfferteContratti FROM dbo.tblOfferteContratti
        WHERE IdSede IN (SELECT Id FROM #Sedi) OR IdClienteFornitore IN (SELECT Id FROM #ClientiFornitori);

        -- --------------------------------------------------------------------------------------
        -- Fase 2: cancellazione fisica, dalle foglie verso le radici
        -- --------------------------------------------------------------------------------------
        BEGIN TRANSACTION;

            -- Offerte e contratti, per primi: referenziano fatture, schede cliente, conti, aliquote,
            -- etichette, tipi e sedi cancellati più sotto. I documenti fatturabili (registrazioni,
            -- movimenti di magazzino, servizi) hanno lo stesso Id del documento
            DELETE FROM dbo.tblFattureDocumenti
            WHERE
                Id IN (SELECT Id FROM #RifiutiRegistrazioni)
                OR Id IN (SELECT Id FROM #MagMovimenti)
                OR Id IN (SELECT Id FROM #Servizi)
                OR IdFattura IN (SELECT Id FROM #Fatture)
                OR IdClienteFornitore IN (SELECT Id FROM #ClientiFornitori)
                OR IdImporto IN (SELECT Id FROM #Importi)
                OR IdOffertaContratto IN (SELECT Id FROM #OfferteContratti);
            DELETE FROM dbo.tblOfferteContrattiImporti
            WHERE IdOffertaContratto IN (SELECT Id FROM #OfferteContratti) OR IdImporto IN (SELECT Id FROM #Importi);
            DELETE FROM dbo.tblOfferteContratti WHERE Id IN (SELECT Id FROM #OfferteContratti);
            DELETE FROM dbo.tblImportiRigheDettagli WHERE Id IN (SELECT Id FROM #ImportiRighe);
            DELETE FROM dbo.tblImportiRighe WHERE Id IN (SELECT Id FROM #ImportiRighe);
            DELETE FROM dbo.tblImportiRifiuti WHERE Id IN (SELECT Id FROM #Importi);
            DELETE FROM dbo.tblImportiMagazzino WHERE Id IN (SELECT Id FROM #Importi);
            DELETE FROM dbo.tblImportiServizi WHERE Id IN (SELECT Id FROM #Importi);
            DELETE FROM dbo.tblImporti WHERE Id IN (SELECT Id FROM #Importi);
            -- Importi di ALTRE aziende che citano una sede, un'etichetta, un tipo, un conto o
            -- un'aliquota della cascata (non previsto dalle regole): perdono solo il collegamento
            UPDATE dbo.tblImportiRifiuti SET IdProduttoreParent = NULL WHERE IdProduttoreParent IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdProduttore = NULL WHERE IdProduttore IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdTrasportatore = NULL WHERE IdTrasportatore IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdDestinatario = NULL WHERE IdDestinatario IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdIntermediario = NULL WHERE IdIntermediario IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiRifiuti SET IdEtichetta = NULL WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            UPDATE dbo.tblImportiMagazzino SET IdSedePartenza = NULL WHERE IdSedePartenza IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiMagazzino SET IdDestinatarioParent = NULL WHERE IdDestinatarioParent IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiMagazzino SET IdDestinatario = NULL WHERE IdDestinatario IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiMagazzino SET IdEtichetta = NULL WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            UPDATE dbo.tblImportiServizi SET IdRichiedenteParent = NULL WHERE IdRichiedenteParent IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiServizi SET IdRichiedente = NULL WHERE IdRichiedente IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiServizi SET IdSedeInterna = NULL WHERE IdSedeInterna IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblImportiServizi SET IdEtichetta = NULL WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            UPDATE dbo.tblImportiServizi SET IdTipo = NULL WHERE IdTipo IN (SELECT Id FROM #Tipi);
            -- Righe di listino di ALTRE aziende su un articolo della cascata (non previsto): perdono l'articolo
            DELETE FROM dbo.tblImportiRigheMagazzino WHERE IdArticolo IN (SELECT Id FROM #MagArticoli);
            -- Righe di listino di ALTRE aziende su una persona o un oggetto della cascata (condivisi): perdono la risorsa
            DELETE FROM dbo.tblImportiRigheServizi WHERE IdOsepe IN (SELECT Id FROM #OsepeIds);
            UPDATE dbo.tblImportiRigheDettagli SET IdConto = NULL WHERE IdConto IN (SELECT Id FROM #FattureConti);
            UPDATE dbo.tblImportiRigheDettagli SET IdAliquotaIva = NULL WHERE IdAliquotaIva IN (SELECT Id FROM #AliquoteIva);

            DELETE FROM dbo.tblRifiutiAutorizzazioniAttivita         WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniConducenti       WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniEer              WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniTarghe           WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);
            DELETE FROM dbo.tblRifiutiAutorizzazioniTargheEerEsclusi WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);

            DELETE FROM dbo.tblRifiutiModelliClassiPericolo WHERE Id IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelliEtichette       WHERE Id IN (SELECT Id FROM #RifiutiModelli);
            -- FK NO_ACTION verso tblRifiutiModelli: righe della generazione automatica dei carichi
            -- (IdModello NOT NULL, si cancellano) e movimenti creati dal modello (IdModello nullable,
            -- perdono solo il collegamento)
            DELETE ae
            FROM dbo.tblRifiutiModelliRegistrazioniAutoEtichette ae
            INNER JOIN dbo.tblRifiutiModelliRegistrazioniAuto a ON ae.Id = a.Id
            WHERE a.IdModello IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelliRegistrazioniAuto WHERE IdModello IN (SELECT Id FROM #RifiutiModelli);
            UPDATE dbo.tblRifiutiMovimenti SET IdModello = NULL WHERE IdModello IN (SELECT Id FROM #RifiutiModelli);
            DELETE FROM dbo.tblRifiutiModelli                WHERE Id IN (SELECT Id FROM #RifiutiModelli);

            DELETE FROM dbo.tblRifiutiMovimentiClassiPericolo WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiDestinatari    WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiIntermediari   WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiLog            WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiProduttori     WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            DELETE FROM dbo.tblRifiutiMovimentiTrasportatori  WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);
            -- Indirizzi di intervento dei formulari unici: dei movimenti cancellati e, negli altri movimenti, quelli
            -- che sono una delle sedi cancellate
            DELETE FROM dbo.tblRifiutiMovimentiSediProduzione WHERE Id IN (SELECT Id FROM #RifiutiMovimenti) OR IdSede IN (SELECT Id FROM #Sedi);

            DELETE FROM dbo.tblRifiutiFormulariEtichette             WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiFerroviari   WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiMarittimi    WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulariTrasportiTerresti     WHERE Id IN (SELECT Id FROM #RifiutiFormulari);
            DELETE FROM dbo.tblRifiutiFormulari                      WHERE Id IN (SELECT Id FROM #RifiutiFormulari);

            -- Modulo Magazzino: cascata figlio->genitore (FK NO_ACTION, nessun ON DELETE CASCADE).
            -- Va fatta prima della Gestione EoW: le righe EoW di scarico referenziano tblEoWLotti.
            -- Relazioni carico/scarico in entrambi i versi (righe della sede, dei suoi movimenti o
            -- dei suoi lotti): FK NO_ACTION su Id e IdParent verso tblMagazziniMovimentiRighe.
            DELETE rel
            FROM dbo.tblMagazziniMovimentiRigheRelazioni rel
            INNER JOIN dbo.tblMagazziniMovimentiRighe r ON rel.Id = r.Id OR rel.IdParent = r.Id
            WHERE r.IdSede IN (SELECT Id FROM #Sedi) OR r.IdMovimento IN (SELECT Id FROM #MagMovimenti) OR r.IdLotto IN (SELECT Id FROM #MagLotti);

            DELETE rel
            FROM dbo.tblMagazziniMovimentiRigheEoWLotti rel
            INNER JOIN dbo.tblMagazziniMovimentiRigheEoW re ON rel.Id = re.Id
            WHERE
                re.IdSede IN (SELECT Id FROM #Sedi)
                OR re.IdMovimento IN (SELECT Id FROM #MagMovimenti)
                OR re.IdLotto IN (SELECT Id FROM #EoWLotti)
                OR rel.IdLotto IN (SELECT Id FROM #EoWLotti);

            DELETE FROM dbo.tblMagazziniDdt
            WHERE
                IdSede IN (SELECT Id FROM #Sedi)
                OR IdMittente IN (SELECT Id FROM #Sedi)
                OR IdDestinatario IN (SELECT Id FROM #Sedi)
                OR IdDestinazione IN (SELECT Id FROM #Sedi)
                OR IdTrasportatore IN (SELECT Id FROM #Sedi)
                OR IdMovimento IN (SELECT Id FROM #MagMovimenti);

            DELETE FROM dbo.tblMagazziniMovimentiRighe
            WHERE IdSede IN (SELECT Id FROM #Sedi) OR IdMovimento IN (SELECT Id FROM #MagMovimenti) OR IdLotto IN (SELECT Id FROM #MagLotti);
            DELETE FROM dbo.tblMagazziniMovimentiRigheEoW
            WHERE IdSede IN (SELECT Id FROM #Sedi) OR IdMovimento IN (SELECT Id FROM #MagMovimenti) OR IdLotto IN (SELECT Id FROM #EoWLotti);

            DELETE FROM dbo.tblMagazziniMovimenti WHERE Id IN (SELECT Id FROM #MagMovimenti);
            DELETE FROM dbo.tblMagazziniLotti WHERE Id IN (SELECT Id FROM #MagLotti);
            DELETE FROM dbo.tblMagazziniArticoli WHERE Id IN (SELECT Id FROM #MagArticoli);

            -- Gestione EoW: va fatta prima di cancellare Registrazioni sottostanti, per rispettare
            -- la FK di tblEoWLottiRifiutiRegistrazioni.IdRegistrazione (NOT NULL, parte della PK
            -- composta con IdLotto - non azzerabile, la riga di collegamento va sempre rimossa,
            -- anche quando referenzia una Registrazione di questa sede legata a un Lotto di un'altra:
            -- stesso motivo dell'OR su #RifiutiRegistrazioni). I lotti/allocazioni EoW di questa sede
            -- vengono invece cancellati per intero (non azzerati) perché sono risorse di proprietà
            -- esclusiva della sede stessa, non condivise con altre sedi.
            DELETE FROM dbo.tblEoWLottiRifiutiRegistrazioni
            WHERE IdLotto        IN (SELECT Id FROM #EoWLotti)
               OR IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            DELETE FROM dbo.tblEoWLottiAllocazioni
            WHERE IdLotto      IN (SELECT Id FROM #EoWLotti)
               OR IdAllocazione IN (SELECT Id FROM #EoWAllocazioni);
            DELETE FROM dbo.tblEoWLotti       WHERE Id IN (SELECT Id FROM #EoWLotti);
            DELETE FROM dbo.tblEoWAllocazioni WHERE Id IN (SELECT Id FROM #EoWAllocazioni);

            -- tblEoWLotti.IdMagazzino (nullable, nessun vincolo strutturale che lo leghi allo stesso
            -- IdSede del Lotto) può referenziare un Magazzino di questa sede anche da un Lotto esterno
            -- alla cascata - i Lotti di questa sede sono già stati cancellati sopra, quindi qui restano
            -- solo eventuali riferimenti esterni: azzerati, non cancellati (stessa logica "UPDATE=NULL
            -- dove possibile" delle risorse condivise più sotto).
            DECLARE @eoWLottiScollegati INT;
            UPDATE dbo.tblEoWLotti SET IdMagazzino = NULL WHERE IdMagazzino IN (SELECT Id FROM #EoWMagazzini);
            SET @eoWLottiScollegati = @@ROWCOUNT;
            DELETE FROM dbo.tblEoWMagazzini WHERE Id IN (SELECT Id FROM #EoWMagazzini);

            DELETE FROM dbo.tblRifiutiRegistrazioniEtichette WHERE Id IN (SELECT Id FROM #RifiutiRegistrazioni);

            -- tblRentriRegistrazioniRettifiche: FK su Id/IdRettifica verso tblRifiutiRegistrazioni,
            -- nessun ON DELETE CASCADE - va rimossa prima, altrimenti la DELETE sottostante fallisce
            -- per violazione FK se una registrazione in cancellazione è coinvolta in una rettifica.
            DELETE FROM dbo.tblRentriRegistrazioniRettifiche
            WHERE Id          IN (SELECT Id FROM #RifiutiRegistrazioni)
               OR IdRettifica IN (SELECT Id FROM #RifiutiRegistrazioni);

            DELETE FROM dbo.tblRifiutiRegistrazioniRelazioni
            WHERE Id       IN (SELECT Id FROM #RifiutiRegistrazioni)
               OR IdParent IN (SELECT Id FROM #RifiutiRegistrazioni);
            -- tblDiwassAllegatiVii.IdRegistrazione: l'Allegato VII resta, perde solo la registrazione di partenza
            UPDATE dbo.tblDiwassAllegatiVii SET IdRegistrazione = NULL WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            -- Allegati VII DIWASS delle aziende cancellate (con i soggetti), soggetti delle sedi cancellate negli altri
            -- Allegati VII, codici e ruoli di firma ricordati per le aziende
            SELECT Id INTO #DiwassAllegatiVii FROM dbo.tblDiwassAllegatiVii WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblDiwassAllegatiViiConferme WHERE Id IN (SELECT Id FROM #DiwassAllegatiVii);
            DELETE FROM dbo.tblDiwassAllegatiViiSoggetti WHERE Id IN (SELECT Id FROM #DiwassAllegatiVii) OR IdSede IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblDiwassAllegatiVii WHERE Id IN (SELECT Id FROM #DiwassAllegatiVii);
            -- Documenti di movimento e notifiche DIWASS delle aziende cancellate (con soggetti, trasportatori e
            -- certificati); negli altri perdono la registrazione e le sedi cancellate (restano nome e indirizzo letti da DIWASS)
            UPDATE dbo.tblDiwassMovimenti SET IdRegistrazione = NULL WHERE IdRegistrazione IN (SELECT Id FROM #RifiutiRegistrazioni);
            SELECT Id INTO #DiwassMovimenti FROM dbo.tblDiwassMovimenti WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblDiwassMovimentiConferme WHERE Id IN (SELECT Id FROM #DiwassMovimenti);
            DELETE FROM dbo.tblDiwassMovimentiTrasportatori WHERE Id IN (SELECT Id FROM #DiwassMovimenti);
            DELETE FROM dbo.tblDiwassMovimenti WHERE Id IN (SELECT Id FROM #DiwassMovimenti);
            SELECT Id INTO #DiwassNotifiche FROM dbo.tblDiwassNotifiche WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblDiwassNotificheSoggetti WHERE Id IN (SELECT Id FROM #DiwassNotifiche);
            DELETE FROM dbo.tblDiwassNotifiche WHERE Id IN (SELECT Id FROM #DiwassNotifiche);
            UPDATE dbo.tblDiwassNotificheSoggetti SET IdSede = NULL WHERE IdSede IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblDiwassMovimentiTrasportatori SET IdSede = NULL WHERE IdSede IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblDiwassCodiciRifiutiUsati WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblDiwassFirmeRuoli WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblRifiutiRegistrazioni WHERE Id IN (SELECT Id FROM #RifiutiRegistrazioni);

            -- tblRifiutiLimiti* va rimosso prima di tblRifiutiRegistri: FK NO_ACTION su IdRegistro
            -- bloccherebbe altrimenti la cancellazione del registro sottostante.
            DELETE FROM dbo.tblRifiutiLimitiEer        WHERE IdLimite IN (SELECT Id FROM #RifiutiLimiti);
            DELETE FROM dbo.tblRifiutiLimitiEtichette  WHERE IdLimite IN (SELECT Id FROM #RifiutiLimiti);
            DELETE FROM dbo.tblRifiutiLimitiOperazioni WHERE IdLimite IN (SELECT Id FROM #RifiutiLimiti);
            DELETE FROM dbo.tblRifiutiLimiti           WHERE Id IN (SELECT Id FROM #RifiutiLimiti);

            DELETE FROM dbo.tblRifiutiMovimenti WHERE Id IN (SELECT Id FROM #RifiutiMovimenti);

            -- Importazioni da RENTRI dei registri (FK su IdRegistro, nessun ON DELETE CASCADE): anteprime e storico;
            -- le tabelle figlie (movimenti, anomalie, soggetti, relazioni, causali) si cancellano a cascata
            DELETE FROM dbo.tblRentriImportazioni WHERE IdRegistro IN (SELECT Id FROM #RifiutiRegistri);

            -- tblRentriRegistri è 1:1 a chiave condivisa su tblRifiutiRegistri.Id (NOT NULL, nessun
            -- ON DELETE CASCADE): va rimosso prima, altrimenti la DELETE sottostante fallisce per FK.
            DELETE FROM dbo.tblRentriRegistri  WHERE Id IN (SELECT Id FROM #RifiutiRegistri);

            -- Dichiarazioni MUD: registri della dichiarazione (FK su tblRifiutiMud e su
            -- tblRifiutiRegistri), poi la dichiarazione
            DELETE FROM dbo.tblRifiutiMudRegistri
            WHERE Id IN (SELECT Id FROM #RifiutiMud) OR IdRegistro IN (SELECT Id FROM #RifiutiRegistri);
            DELETE FROM dbo.tblRifiutiMud WHERE Id IN (SELECT Id FROM #RifiutiMud);

            DELETE FROM dbo.tblRifiutiRegistri WHERE Id IN (SELECT Id FROM #RifiutiRegistri);

            DELETE FROM dbo.tblScadenzeOsepe
            WHERE Id      IN (SELECT Id FROM #Scadenze)
               OR IdOsepe IN (SELECT Id FROM #OsepeIds);
            DELETE FROM dbo.tblScadenze WHERE Id IN (SELECT Id FROM #Scadenze);

            DELETE FROM dbo.tblServiziOsepe
            WHERE Id      IN (SELECT Id FROM #Servizi)
               OR IdOsepe IN (SELECT Id FROM #OsepeIds);
            DELETE FROM dbo.tblServizi WHERE Id IN (SELECT Id FROM #Servizi);

            DELETE FROM dbo.tblTipiProprietaVoci WHERE Id IN (SELECT Id FROM #TipiProprieta);
            DELETE FROM dbo.tblTipiProprieta WHERE Id IN (SELECT Id FROM #TipiProprieta);
            DELETE FROM dbo.tblTipi          WHERE Id IN (SELECT Id FROM #Tipi);

            DELETE FROM dbo.tblEventiFirme      WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblEventiProprieta  WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblEventiUtenti     WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblRicorrenzeEccezioni
            WHERE Id       IN (SELECT Id FROM #Eventi)
               OR IdEvento IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblRicorrenze WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblEventi     WHERE Id IN (SELECT Id FROM #Eventi);
            DELETE FROM dbo.tblCalendari  WHERE Id IN (SELECT Id FROM #Calendari);

            -- Risorse riutilizzabili di proprietà della sede: prima di cancellarle si liberano da
            -- eventuali riferimenti di ALTRE sedi non coinvolte nella cascata. Dove la colonna è
            -- nullable si azzera il riferimento (la riga esterna resta, perde solo il collegamento);
            -- dove è NOT NULL non è possibile azzerarla, quindi si cancella la riga di giunzione
            -- esterna stessa. Scelta esplicita dell'utente: tocca dati di altre sedi pur di
            -- garantire che Etichette/Autorizzazioni di questa sede vengano sempre rimosse.
            DECLARE @rifEsterniRimossi INT = 0;

            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneDestinatario = NULL         WHERE IdAutorizzazioneDestinatario         IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneIntermediario1 = NULL       WHERE IdAutorizzazioneIntermediario1       IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneProduttoreDetentore = NULL  WHERE IdAutorizzazioneProduttoreDetentore  IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneTrasportatore1 = NULL       WHERE IdAutorizzazioneTrasportatore1       IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            UPDATE dbo.tblRifiutiModelli SET IdAutorizzazioneTrasportatore2 = NULL       WHERE IdAutorizzazioneTrasportatore2       IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;

            DELETE FROM dbo.tblRifiutiMovimentiDestinatari   WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiMovimentiIntermediari  WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiMovimentiProduttori    WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiMovimentiTrasportatori WHERE IdAutorizzazione IN (SELECT Id FROM #RifiutiAutorizzazioni);
            SET @rifEsterniRimossi += @@ROWCOUNT;

            DELETE FROM dbo.tblRifiutiFormulariEtichette     WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiModelliEtichette       WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiModelliRegistrazioniAutoEtichette WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;
            DELETE FROM dbo.tblRifiutiRegistrazioniEtichette WHERE IdEtichetta IN (SELECT Id FROM #Etichette);
            SET @rifEsterniRimossi += @@ROWCOUNT;

            DELETE FROM dbo.tblEtichette             WHERE Id IN (SELECT Id FROM #Etichette);
            DELETE FROM dbo.tblRifiutiAutorizzazioni WHERE Id IN (SELECT Id FROM #RifiutiAutorizzazioni);

            DELETE FROM dbo.tblPersoneRuoli WHERE Id IN (SELECT Id FROM #Persone);
            DELETE FROM dbo.tblPersone      WHERE Id IN (SELECT Id FROM #Persone);
            DELETE FROM dbo.tblOggetti      WHERE Id IN (SELECT Id FROM #Oggetti);

            -- Anagrafica estesa e Fatturazione: prima le schede, che referenziano banche/casse e
            -- aliquote; le schede di ALTRE aziende che usano un'aliquota o una banca di questa
            -- (non previsto dalle regole) perdono solo il collegamento
            -- Fatturazione: fatture con righe, rate e pagamenti (prima delle schede, delle banche e
            -- delle aliquote, che le fatture referenziano)
            DELETE FROM dbo.tblFattureRigheImporti WHERE Id IN (SELECT Id FROM dbo.tblFattureRighe WHERE IdFattura IN (SELECT Id FROM #Fatture));
            DELETE FROM dbo.tblFattureRighe WHERE IdFattura IN (SELECT Id FROM #Fatture);
            SELECT DISTINCT rp.IdPagamento AS Id INTO #Pagamenti
            FROM dbo.tblFattureRatePagamenti rp INNER JOIN dbo.tblFattureRate r ON rp.IdRata = r.Id
            WHERE r.IdFattura IN (SELECT Id FROM #Fatture);
            DELETE FROM dbo.tblFattureRatePagamenti WHERE IdRata IN (SELECT Id FROM dbo.tblFattureRate WHERE IdFattura IN (SELECT Id FROM #Fatture));
            DELETE FROM dbo.tblPagamenti
            WHERE Id IN (SELECT Id FROM #Pagamenti) AND Id NOT IN (SELECT IdPagamento FROM dbo.tblFattureRatePagamenti);
            DELETE FROM dbo.tblFattureRate WHERE IdFattura IN (SELECT Id FROM #Fatture);
            UPDATE dbo.tblFatture SET IdFatturaRiferimento = NULL WHERE IdFatturaRiferimento IN (SELECT Id FROM #Fatture);
            DELETE FROM dbo.tblFatture WHERE Id IN (SELECT Id FROM #Fatture);
            DELETE FROM dbo.tblClientiFornitori WHERE Id IN (SELECT Id FROM #ClientiFornitori);
            DELETE FROM dbo.tblAmministratoriSedi
            WHERE Id IN (SELECT Id FROM #Amministratori) OR IdSede IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblAmministratori WHERE Id IN (SELECT Id FROM #Amministratori);
            UPDATE dbo.tblClientiFornitori SET IdBancaCassa = NULL WHERE IdBancaCassa IN (SELECT Id FROM #BancheCasse);
            UPDATE dbo.tblClientiFornitori SET IdAliquotaIva = NULL WHERE IdAliquotaIva IN (SELECT Id FROM #AliquoteIva);
            -- Conti: le righe di ALTRE aziende che li usano (non previsto dalle regole) perdono solo il
            -- collegamento, come per banche/casse e aliquote
            UPDATE dbo.tblFattureRigheImporti SET IdConto = NULL WHERE IdConto IN (SELECT Id FROM #FattureConti);
            DELETE FROM dbo.tblFattureConti WHERE Id IN (SELECT Id FROM #FattureConti);
            DELETE FROM dbo.tblFattureDatiFiscali WHERE Id IN (SELECT Id FROM #Sedi);
            UPDATE dbo.tblFattureRigheImporti SET IdAliquotaIva = NULL WHERE IdAliquotaIva IN (SELECT Id FROM #AliquoteIva);
            UPDATE dbo.tblFatture SET IdBancaCassa = NULL WHERE IdBancaCassa IN (SELECT Id FROM #BancheCasse);
            DELETE FROM dbo.tblFattureRatePagamenti
            WHERE IdPagamento IN (SELECT Id FROM dbo.tblPagamenti WHERE IdBancaCassa IN (SELECT Id FROM #BancheCasse) OR IdSede IN (SELECT Id FROM #Sedi));
            DELETE FROM dbo.tblPagamenti WHERE IdBancaCassa IN (SELECT Id FROM #BancheCasse) OR IdSede IN (SELECT Id FROM #Sedi);            DELETE FROM dbo.tblBancheCasse WHERE Id IN (SELECT Id FROM #BancheCasse);
            DELETE FROM dbo.tblAliquoteIva WHERE Id IN (SELECT Id FROM #AliquoteIva);

            -- Giunzioni a chiave composita verso risorse condivise (tblAree/tblUtenti non toccate)
            DELETE asi FROM dbo.tblAreeSediInterne asi INNER JOIN #AreeSediInterne t ON t.Id = asi.Id AND t.IdSede  = asi.IdSede;
            DELETE ao  FROM dbo.tblAreeOsepe       ao  INNER JOIN #AreeOsepe       t ON t.Id = ao.Id  AND t.IdOsepe = ao.IdOsepe;
            DELETE FROM dbo.tblUtentiSediInterne WHERE IdSede IN (SELECT Id FROM #Sedi);

            -- tblRentriCredenzialiSedi: giunzione Sede/Credenziale RENTRI, IdSede NOT NULL (nessuna
            -- colonna da azzerare) - si cancella la riga di associazione, mai tblRentriCredenziali stessa.
            DELETE FROM dbo.tblRentriCredenzialiSedi WHERE IdSede IN (SELECT Id FROM #Sedi);

            -- tblDiwassOperatori: collegamento della sede all'operatore DIWASS (FK su tblSedi)
            DELETE FROM dbo.tblDiwassOperatori WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediDatiEstesi WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediReport WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediIndirizzi WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediRecapiti  WHERE Id IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediEsterne   WHERE Id IN (SELECT Id FROM #Sedi);
            -- Associazione alla credenziale DIWASS prima di tblSediInterne (FK su IdAziendaInterna): la credenziale
            -- è del dominio e resta
            DELETE FROM dbo.tblDiwassCredenzialiAziende WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            -- Lo stesso per la credenziale Vi.Vi.FIR (formulario unico degli spurghisti)
            DELETE FROM dbo.tblViviFirCredenzialiAziende WHERE IdAziendaInterna IN (SELECT Id FROM #Sedi);
            DELETE FROM dbo.tblSediInterne   WHERE Id IN (SELECT Id FROM #Sedi);

            -- Radice e sotto-sedi cancellate in un'unica istruzione set-based: i vincoli
            -- auto-referenziati IdParent/IdAziendaInterna sono verificati a fine istruzione (non
            -- riga per riga), quindi non si bloccano a vicenda anche su gerarchie a più livelli.
            DELETE FROM dbo.tblSedi WHERE Id IN (SELECT Id FROM #Sedi);

            -- tblOsepe: supertipo condiviso di Sedi/Persone/Oggetti, cancellato per ultimo
            DELETE FROM dbo.tblOsepe WHERE Id IN (SELECT Id FROM #OsepeIds);

            -- Pulizia del generatore di Id condiviso (dbo.uspId_get), solo per le entità con Id
            -- proprio (non per le tabelle a chiave condivisa/giunzione, già coperte a monte)
            SELECT Id INTO #IdDaRipulire FROM (
                SELECT Id FROM #OsepeIds
                UNION SELECT Id FROM #Calendari
                UNION SELECT Id FROM #Etichette
                UNION SELECT Id FROM #Eventi
                UNION SELECT Id FROM #MagArticoli
                UNION SELECT Id FROM #MagLotti
                UNION SELECT Id FROM #MagMovimenti
                UNION SELECT Id FROM #ClientiFornitori
                UNION SELECT Id FROM #Fatture
                UNION SELECT Id FROM #FattureRighe
                UNION SELECT Id FROM #FattureRate
                UNION SELECT Id FROM #FattureConti
                UNION SELECT Id FROM #PagamentiCandidati WHERE Id NOT IN (SELECT Id FROM dbo.tblPagamenti)
                UNION SELECT Id FROM #Importi
                UNION SELECT Id FROM #ImportiRighe
                UNION SELECT Id FROM #OfferteContratti
                UNION SELECT Id FROM #Amministratori
                UNION SELECT Id FROM #BancheCasse
                UNION SELECT Id FROM #AliquoteIva
                UNION SELECT Id FROM #RifiutiMud
                UNION SELECT Id FROM #EoWLotti
                UNION SELECT Id FROM #EoWAllocazioni
                UNION SELECT Id FROM #EoWMagazzini
                UNION SELECT Id FROM #RifiutiAutorizzazioni
                UNION SELECT Id FROM #RifiutiFormulari
                UNION SELECT Id FROM #RifiutiModelli
                UNION SELECT Id FROM #RifiutiMovimenti
                UNION SELECT Id FROM #RifiutiRegistri
                UNION SELECT Id FROM #RifiutiRegistrazioni
                UNION SELECT Id FROM #RifiutiLimiti
                UNION SELECT Id FROM #DiwassAllegatiVii
                UNION SELECT Id FROM #Scadenze
                UNION SELECT Id FROM #Servizi
                UNION SELECT Id FROM #Tipi
                UNION SELECT Id FROM #TipiProprieta
            ) x;

            DELETE dbo.tblIdCancellati WHERE Id IN (SELECT Id FROM #IdDaRipulire);
            DELETE dbo.tblIdLog        WHERE Id IN (SELECT Id FROM #IdDaRipulire);
            DELETE dbo.tblId           WHERE Id IN (SELECT Id FROM #IdDaRipulire);

        COMMIT TRANSACTION;

        SET @returnMessage = CONCAT('Cancellazione completata. Sedi rimosse: ', @totaleSedi, '. Riferimenti esterni azzerati/rimossi su Etichette/Autorizzazioni condivise: ', @rifEsterniRimossi, '. Lotti EoW rimossi: ', (SELECT COUNT(*) FROM #EoWLotti), ', Allocazioni EoW rimosse: ', (SELECT COUNT(*) FROM #EoWAllocazioni), ', Magazzini EoW rimossi: ', (SELECT COUNT(*) FROM #EoWMagazzini), ' (Lotti esterni scollegati: ', @eoWLottiScollegati, ')', ', Limiti rifiuti rimossi: ', (SELECT COUNT(*) FROM #RifiutiLimiti), '.');

        SELECT @returnValue AS ReturnValue, @returnMessage AS ReturnMessage;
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

-- ===== sql\procedures\uspDiwassCredenziali_upd.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Salva la credenziale DIWASS del dominio, che si associa poi alle aziende interne in Diwass > Aziende
-- (uspDiwassAziende_upd). I dati di accesso (utente EU Login, chiave di autenticazione, client id) vanno nella riga
-- dell'hub [1_0_diwass]..tblCredenziali, creata al primo salvataggio, come per le credenziali RENTRI
-- (uspRentriCredenziali_upd)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassCredenziali_upd]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@Nome VARCHAR(50) = NULL,
	@Username VARCHAR(50) = NULL,
	@AuthKey VARCHAR(200) = NULL,
	@ClientId VARCHAR(50) = NULL,
	-- Ambiente dell'Ecomatico che salva: 1 = produzione (DIWASS ENV-TRACES), 0 = 40-demo e sviluppo (collaudo)
	@Produzione BIT = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Nome = dbo.ufnStringhe_get_SenzaSpazi(@Nome, 0, 1);
		SET @Username = NULLIF(LTRIM(RTRIM(@Username)), '');
		SET @AuthKey = NULLIF(LTRIM(RTRIM(@AuthKey)), '');
		SET @ClientId = NULLIF(LTRIM(RTRIM(@ClientId)), '');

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
		IF @Nome IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare un nome per la credenziale';
			GOTO BRANCH_END;
		END
		IF @Username IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare il nome utente EU Login';
			GOTO BRANCH_END;
		END
		IF @AuthKey IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare la chiave di autenticazione';
			GOTO BRANCH_END;
		END
		IF @ClientId IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare il client id';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sulla funzione
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'DWC',
			@Permesso = @permesso OUTPUT;
		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sul record (titolarità) e recupera IdDominio/IdDiwass correnti
		DECLARE @idDominio CHAR(16);
		DECLARE @idDiwass CHAR(16);
		SELECT
			@idDominio = c.IdDominio,
			@idDiwass = c.IdDiwass
		FROM
			dbo.tblDiwassCredenziali c
			INNER JOIN dbo.tblSessioni e ON c.IdDominio = e.IdDominio
		WHERE
			c.Id = @Id
			AND e.Id = @IdSessione;

		IF @idDominio IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Controlla che non esista un'altra credenziale con lo stesso nome nel dominio
		IF EXISTS (
			SELECT 1
			FROM dbo.tblDiwassCredenziali
			WHERE
				Id <> @Id
				AND IdDominio = @idDominio
				AND Lock = 0
				AND Nome = @Nome
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Un''altra credenziale con lo stesso nome è già presente';
			GOTO BRANCH_END;
		END

		BEGIN TRANSACTION;
			-- Crea la riga hub al primo salvataggio, altrimenti la aggiorna
			IF @idDiwass IS NULL
			BEGIN
				SET @idDiwass = LOWER(REPLACE(LEFT(CONVERT(VARCHAR(36), NEWID()), 18), '-', ''));
				INSERT INTO [1_0_diwass]..tblCredenziali (Id, Username, AuthKey, ClientId, Produzione)
				VALUES (@idDiwass, @Username, @AuthKey, @ClientId, ISNULL(@Produzione, 0));
			END
			ELSE
			BEGIN
				UPDATE [1_0_diwass]..tblCredenziali
				SET
					Username = @Username,
					AuthKey = @AuthKey,
					ClientId = @ClientId,
					Produzione = ISNULL(@Produzione, Produzione)
				WHERE Id = @idDiwass;
			END

			UPDATE dbo.tblDiwassCredenziali
			SET
				Lock = 0,
				IdDiwass = @idDiwass,
				Nome = @Nome
			WHERE
				Id = @Id
				AND Lock <= 2;

			IF @@ROWCOUNT = 0
			BEGIN
				ROLLBACK TRANSACTION;
				SET @returnValue = -1;
				SET @returnMessage = 'Credenziale non trovata o già eliminata';
				GOTO BRANCH_END;
			END
		COMMIT TRANSACTION;

		-- Log FUORI dalla transazione
		EXEC dbo.uspId_upd @Id = @Id, @IdSessione = @IdSessione, @Operazione = 'U';

		SELECT ReturnValue = @returnValue;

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
GO

-- ===== sql\procedures\uspDiwassCredenziali_get.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassCredenziali_get]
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

		-- Controlla il permesso sulla funzione
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'DWC',
			@Permesso = @permesso OUTPUT;
		IF 1 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sul record (titolarità)
		IF NOT EXISTS (
			SELECT 1
			FROM
				dbo.tblDiwassCredenziali c
				INNER JOIN dbo.tblSessioni e ON c.IdDominio = e.IdDominio
			WHERE
				c.Id = @Id
				AND e.Id = @IdSessione
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		IF NOT EXISTS (SELECT 1
		FROM dbo.tblDiwassCredenziali
		WHERE
			Id = @Id
			AND Lock <= 2
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Credenziale non trovata';
			GOTO BRANCH_END;
		END

		SELECT
			c.Id,
			Nome = ISNULL(c.Nome, ''),
			h.Username,
			h.AuthKey,
			h.ClientId,
			h.Produzione,
			c.Lock
		FROM
			dbo.tblDiwassCredenziali c
			LEFT JOIN [1_0_diwass]..tblCredenziali h ON c.IdDiwass = h.Id
		WHERE c.Id = @Id;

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
GO

-- ===== Verifica: 5 tabelle, voce di menu, 3 funzioni e 19 SP con QUOTED_IDENTIFIER = 1
SELECT name FROM sys.tables WHERE name LIKE 'tblDiwassNotifiche%' OR name LIKE 'tblDiwassMovimenti%' ORDER BY name;
SELECT f.Id, f.Attiva, Modulo = mf.Id, Pagina = p.Url, Menu = m.Id, m.Pos
FROM dbo.tblFunzioni f
	LEFT JOIN dbo.tblModuliFunzioni mf ON mf.IdFunzione = f.Id
	LEFT JOIN dbo.tblPagine p ON p.IdFunzione = f.Id
	LEFT JOIN dbo.tblMenu m ON m.IdPagina = p.Id
WHERE f.Id = 'DWM';
SELECT o.name, o.type, o.modify_date, QuotedIdentifier = OBJECTPROPERTY(o.object_id, 'ExecIsQuotedIdentOn')
FROM sys.objects o
WHERE o.name LIKE 'ufnDiwassMovimenti[_]%' OR o.name LIKE 'uspDiwassMovimenti[_]%' OR o.name IN ('uspRifiutiMovimenti_ins_DaDiwass', 'uspRifiutiMovimenti_ins_DaMovimentoDiwass', 'uspRifiutiMovimenti_ins_DaAllegatoVii', 'uspRifiutiRegistrazioni_del', 'uspSYS_del_RegistroCascade', 'uspSYS_del_RifiutiMovimentiCascade', 'uspSYS_del_SedeEsternaCascade', 'uspSYS_del_SedeInternaCascade', 'uspDiwassCredenziali_upd', 'uspDiwassCredenziali_get')
ORDER BY o.name;
GO
