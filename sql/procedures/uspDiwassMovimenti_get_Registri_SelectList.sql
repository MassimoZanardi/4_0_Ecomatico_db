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
			SET @returnMessage = 'Documento di movimento non trovato nell''azienda del contesto';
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
