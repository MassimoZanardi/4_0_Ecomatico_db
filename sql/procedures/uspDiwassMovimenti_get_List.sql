SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Diwass > Documenti di movimento: documenti (Allegato I-B) letti da DIWASS per l'azienda del contesto, dal più recente,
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
