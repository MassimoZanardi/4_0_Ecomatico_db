-- DIWASS: documenti di movimento (Allegato I-B, spedizioni con notifica), letti da DIWASS per registrarli nel registro
-- (2026-12-03, docs/regole/diwass.md D9). Prima va eseguito sul DB dell'hub
-- 1_0_diwass\tools\movimenti_sincronizzazione_struttura.sql (tblNotifiche e tblMovimenti dell'hub, lette da
-- uspDiwassMovimenti_upd_Sincronizza).
-- 1) tblDiwassNotifiche e tblDiwassNotificheSoggetti: notifiche (soggetti, rifiuto, operazioni) per azienda interna;
-- 2) tblDiwassMovimenti, tblDiwassMovimentiTrasportatori e tblDiwassMovimentiConferme: documenti di movimento con i
--    trasportatori previsti e i certificati (T presa in carico, D ricezione del destinatario, I ricezione
--    dell'impianto, C recupero o smaltimento completato), collegabili a una registrazione;
-- 3) funzione DWM (Documenti di movimento DIWASS) nel modulo DWS, pagina e voce di menu Diwass > Documenti di
--    movimento, dopo Allegati VII.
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
	INSERT INTO dbo.tblFunzioni (Id, Nome, Master, Admin, Attiva) VALUES ('DWM', 'Documenti di movimento DIWASS', 0, 0, 1);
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
	INSERT INTO dbo.tblPagine (Id, IdFunzione, Nome, Url) VALUES ('DWM', 'DWM', 'Documenti di movimento', 'documenti-movimento');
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
