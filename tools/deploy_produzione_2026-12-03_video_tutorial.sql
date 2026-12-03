/*
	Deploy produzione - 2026-12-03 - Home > Video tutorial e finestra di benvenuto

	Solo 4_0_ecomatico (DB comune a 40-demo e produzione). Rieseguibile. Da eseguire da SSMS sul database
	4_0_ecomatico PRIMA di pubblicare l'app con la pagina /home/video-tutorial (la login legge la SP nuova).

	1. tblUtenti.VideoTutorialNascosto (BIT NULL) e voce di menu Home > Video tutorial: funzione VTU del modulo
	   Base, pagina VTU (Url video-tutorial), menu AA2. La funzione nasce SPENTA (Attiva = 0): niente voce di menu
	   e niente finestra di benvenuto finché i video non sono pubblicati sul sito (www.ecomatico.it/video/tutorial).
	2. uspUtenti_get_VideoTutorial: al login, 1 = mostra la finestra di benvenuto.
	3. uspUtenti_upd_VideoTutorial: "Guarda i video" e "Non mostrare più".

	Per ACCENDERE (dopo la pubblicazione dei video sul sito), da SSMS:
		UPDATE dbo.tblFunzioni SET Attiva = 1 WHERE Id = 'VTU';
	La voce di menu compare subito (il menu si rilegge); la finestra compare al login successivo di ogni utente.

	In fondo la verifica: colonna, voce di menu, SP e QUOTED_IDENTIFIER.
*/

-- ===== 1. Colonna e voce di menu (funzione spenta)
IF COL_LENGTH('dbo.tblUtenti', 'VideoTutorialNascosto') IS NULL
	ALTER TABLE dbo.tblUtenti ADD VideoTutorialNascosto BIT NULL;
GO

IF NOT EXISTS (SELECT 1 FROM dbo.tblFunzioni WHERE Id = 'VTU')
	INSERT INTO dbo.tblFunzioni (Id, Nome, [Master], [Admin], Attiva) VALUES ('VTU', 'Video tutorial', 0, 0, 0);
IF NOT EXISTS (SELECT 1 FROM dbo.tblModuliFunzioni WHERE Id = 'BAS' AND IdFunzione = 'VTU')
	INSERT INTO dbo.tblModuliFunzioni (Id, IdFunzione) VALUES ('BAS', 'VTU');
IF NOT EXISTS (SELECT 1 FROM dbo.tblPagine WHERE Id = 'VTU')
	INSERT INTO dbo.tblPagine (Id, IdFunzione, Nome, Url, Note) VALUES ('VTU', 'VTU', 'Video tutorial', 'video-tutorial', NULL);
IF NOT EXISTS (SELECT 1 FROM dbo.tblMenu WHERE Id = 'AA2')
	INSERT INTO dbo.tblMenu (Id, IdParent, IdArea, IdPagina, Pos) VALUES ('AA2', 'AA0', NULL, 'VTU', 1);
GO

-- ===== 2. uspUtenti_get_VideoTutorial
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE [dbo].[uspUtenti_get_VideoTutorial]
	@IdSessione CHAR(16) = NULL
AS
BEGIN
	-- Finestra di benvenuto dei video tutorial (letta al login): 1 = da mostrare. Non compare a chi l'ha chiusa con
	-- "Non mostrare più" o ha scelto "Guarda i video" (tblUtenti.VideoTutorialNascosto = 1), all'utente Master di un
	-- dominio (tblUtenti.Master = 1) e agli utenti del dominio Master (supporto e amministrazione). Con la funzione
	-- VTU non attiva (video non ancora pubblicati sul sito) non compare a nessuno, come la voce di menu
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

		IF EXISTS (
			SELECT 1
			FROM
				dbo.tblSessioni s
				INNER JOIN dbo.tblUtenti u ON s.IdUtente = u.Id
				INNER JOIN dbo.tblDomini d ON u.IdDominio = d.Id
			WHERE
				s.Id = @IdSessione
				AND ISNULL(u.VideoTutorialNascosto, 0) = 0
				AND ISNULL(u.[Master], 0) = 0
				AND ISNULL(d.[Master], 0) = 0
				AND EXISTS ( SELECT 1 FROM dbo.tblFunzioni f WHERE f.Id = 'VTU' AND f.Attiva = 1 )
		)
			SELECT CAST(1 AS BIT) AS rtn;
		ELSE
			SELECT CAST(0 AS BIT) AS rtn;

	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
	BRANCH_END:
	SET NOCOUNT, XACT_ABORT OFF;
	IF @returnValue < 0
	BEGIN
		SET @returnMessage = ISNULL(@returnMessage, 'Database exception');
		THROW 50001, @returnMessage, 1
	END
END;
GO

-- ===== 3. uspUtenti_upd_VideoTutorial
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE [dbo].[uspUtenti_upd_VideoTutorial]
	@IdSessione CHAR(16) = NULL
AS
BEGIN
	-- Finestra di benvenuto dei video tutorial: "Non mostrare più" o "Guarda i video". Vale per l'utente della
	-- sessione, da qualunque browser; i video restano in Home > Video tutorial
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

		UPDATE u
		SET VideoTutorialNascosto = 1
		FROM
			dbo.tblUtenti u
			INNER JOIN dbo.tblSessioni s ON u.Id = s.IdUtente
		WHERE
			s.Id = @IdSessione
			AND ISNULL(u.VideoTutorialNascosto, 0) = 0;

		SELECT rtn = @@ROWCOUNT;

	END TRY
	BEGIN CATCH
		THROW;
	END CATCH
	BRANCH_END:
	SET NOCOUNT, XACT_ABORT OFF;
	IF @returnValue < 0
	BEGIN
		SET @returnMessage = ISNULL(@returnMessage, 'Database exception');
		THROW 50001, @returnMessage, 1
	END
END;
GO

-- ===== Verifica

SELECT Colonna = COL_LENGTH('dbo.tblUtenti', 'VideoTutorialNascosto');

SELECT f.Id, f.Nome, f.Attiva, mf.Id AS Modulo, p.Url, m.Id AS Menu, m.Pos

FROM dbo.tblFunzioni f

	LEFT JOIN dbo.tblModuliFunzioni mf ON mf.IdFunzione = f.Id

	LEFT JOIN dbo.tblPagine p ON p.IdFunzione = f.Id

	LEFT JOIN dbo.tblMenu m ON m.IdPagina = p.Id

WHERE f.Id = 'VTU';

SELECT o.name, o.modify_date, QuotedIdentifier = OBJECTPROPERTY(o.object_id, 'ExecIsQuotedIdentOn')

FROM sys.objects o WHERE o.name IN ('uspUtenti_get_VideoTutorial', 'uspUtenti_upd_VideoTutorial');

GO
