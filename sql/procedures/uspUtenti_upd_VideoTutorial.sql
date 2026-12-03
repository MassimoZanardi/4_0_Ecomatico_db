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
