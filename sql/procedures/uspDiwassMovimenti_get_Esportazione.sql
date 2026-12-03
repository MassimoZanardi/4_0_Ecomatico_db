SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Esportazione in Excel e CSV di Diwass > Documenti di movimento (docs/regole/esportazione.md): stesse righe e stesso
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
