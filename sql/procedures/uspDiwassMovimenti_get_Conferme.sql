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
