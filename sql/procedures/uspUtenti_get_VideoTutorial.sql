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
