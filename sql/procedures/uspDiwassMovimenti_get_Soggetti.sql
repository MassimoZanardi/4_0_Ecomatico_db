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
