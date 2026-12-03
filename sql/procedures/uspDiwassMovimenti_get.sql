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
