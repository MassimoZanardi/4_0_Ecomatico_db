/*
Deploy produzione 2026-12-16c - Aliquote IVA: nature non più valide; DIWASS Allegato VII: R12/R13 con impianto intermedio

Rieseguibile. Da eseguire da SSMS (o sqlcmd -f 65001 -I -b) sul database 4_0_ecomatico, insieme allo script
deploy_produzione_2026-12-16b_testo_unico_iva.sql e PRIMA di pubblicare l'app (ultimo commit cb1c46c o successivo).

1. uspAliquoteIva_upd: le nature N2, N3 e N6 senza sottocodice (non valide dal 1/1/2021) non si salvano (regola X4.4).
2. uspAliquoteIva_get_Natura_SelectList: la select non le propone, salvo che l'aliquota le abbia già.
3. uspDiwassAllegatiVii_upd e uspDiwassAllegatiVii_get_Invio: con operazione R12/R13 l'impianto destinatario è sempre
   intermedio (regola D5.11), commit DB 1a5a471. L'app vecchia funziona, la casella si blocca con l'app nuova.
Commit DB 3681d9c. In fondo la verifica.
*/
-- ===== sql\procedures\uspAliquoteIva_upd.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE dbo.uspAliquoteIva_upd
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@IdTipo CHAR(2) = NULL,
	@IdNatura VARCHAR(4) = NULL,
	@RiferimentoNormativo VARCHAR(150) = NULL,
	@Nome VARCHAR(50) = NULL,
	@Codice VARCHAR(20) = NULL,
	@Valore DECIMAL(9, 2) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		-- Le select propongono come prima voce "(Selezionare)" con Id a zeri: vale come non indicato
		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @IdTipo = UPPER(NULLIF(NULLIF(LTRIM(RTRIM(@IdTipo)), ''), REPLICATE('0', 2)));
		SET @IdNatura = UPPER(NULLIF(NULLIF(LTRIM(RTRIM(@IdNatura)), ''), REPLICATE('0', 4)));
		SET @RiferimentoNormativo = dbo.ufnStringhe_get_SenzaSpazi(@RiferimentoNormativo, 0, 1);
		SET @Nome = dbo.ufnStringhe_get_SenzaSpazi(@Nome, 0, 1);
		SET @Codice = dbo.ufnStringhe_get_SenzaSpazi(@Codice, 0, 1);

		IF @Id IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @Id non può essere vuoto';
			GOTO BRANCH_END;
		END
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
			@IdFunzione = 'FTC',
			@Permesso = @permesso OUTPUT;
		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Le aliquote di sistema (IdSede NULL) non si modificano mai, da nessun utente
		IF EXISTS (SELECT 1 FROM dbo.tblAliquoteIva WHERE Id = @Id AND IdSede IS NULL)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Un''aliquota di sistema non può essere modificata';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sul record: scope azienda interna corrente della sessione
		DECLARE @idAzienda CHAR(16);
		SELECT @idAzienda = c.IdSede
		FROM
			dbo.tblAliquoteIva c
			INNER JOIN dbo.tblSessioni e ON c.IdSede = e.IdAzienda
		WHERE
			c.Id = @Id
			AND e.Id = @IdSessione;

		IF @idAzienda IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		IF @Nome IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare il nome';
			GOTO BRANCH_END;
		END
		IF @IdTipo IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Selezionare il tipo';
			GOTO BRANCH_END;
		END
		IF NOT EXISTS (SELECT 1 FROM dbo.tblAliquoteIvaTipi WHERE Id = @IdTipo)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il tipo indicato non esiste';
			GOTO BRANCH_END;
		END

		-- Regola della fattura elettronica: la natura si indica solo con aliquota zero, e allora è obbligatoria.
		--   Imponibile (IM): valore maggiore di zero, nessuna natura
		--   Altri tipi (esente, escluso, fuori campo, non imponibile): valore zero, natura obbligatoria
		IF @IdTipo = 'IM'
		BEGIN
			IF @Valore IS NULL OR @Valore <= 0 OR @Valore > 100
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'Per un''aliquota imponibile indicare un valore maggiore di 0 e non superiore a 100';
				GOTO BRANCH_END;
			END
			SET @IdNatura = NULL;
			SET @RiferimentoNormativo = NULL;
		END
		ELSE
		BEGIN
			IF ISNULL(@Valore, 0) <> 0
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'Solo un''aliquota imponibile può avere un valore diverso da 0';
				GOTO BRANCH_END;
			END
			SET @Valore = 0;

			IF @IdNatura IS NULL
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'Selezionare la natura';
				GOTO BRANCH_END;
			END
			IF NOT EXISTS (SELECT 1 FROM dbo.tblAliquoteIvaNatura WHERE Id = @IdNatura)
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'La natura indicata non esiste';
				GOTO BRANCH_END;
			END
			IF @IdNatura IN ('N2', 'N3', 'N6')
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'Natura non più valida dal 1° gennaio 2021: scegliere un codice con il sottocodice (per esempio N6.1 invece di N6)';
				GOTO BRANCH_END;
			END
		END

		-- Nome (e codice, se indicato) unici tra le aliquote di sistema e quelle attive dell'azienda
		IF EXISTS (
			SELECT 1
			FROM dbo.tblAliquoteIva
			WHERE
				Id <> @Id
				AND (IdSede IS NULL OR IdSede = @idAzienda)
				AND Lock = 0
				AND Nome = @Nome
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Un''altra aliquota con lo stesso nome è già presente';
			GOTO BRANCH_END;
		END
		IF @Codice IS NOT NULL AND EXISTS (
			SELECT 1
			FROM dbo.tblAliquoteIva
			WHERE
				Id <> @Id
				AND (IdSede IS NULL OR IdSede = @idAzienda)
				AND Lock = 0
				AND Codice = @Codice
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Un''altra aliquota con lo stesso codice è già presente';
			GOTO BRANCH_END;
		END

		-- Il riferimento normativo accompagna la natura nel file della fattura elettronica: facoltativo
		IF LEN(@RiferimentoNormativo) > 100
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il riferimento normativo non può superare i 100 caratteri';
			GOTO BRANCH_END;
		END

		BEGIN TRANSACTION;
			UPDATE dbo.tblAliquoteIva
			SET
				Lock = 0,
				IdTipo = @IdTipo,
				IdNatura = @IdNatura,
				RiferimentoNormativo = @RiferimentoNormativo,
				Nome = @Nome,
				Codice = @Codice,
				Valore = @Valore
			WHERE
				Id = @Id
				AND IdSede IS NOT NULL
				AND Lock <= 2;

			IF @@ROWCOUNT = 0
			BEGIN
				ROLLBACK TRANSACTION;
				SET @returnValue = -1;
				SET @returnMessage = 'Aliquota non trovata o già eliminata';
				GOTO BRANCH_END;
			END
		COMMIT TRANSACTION;

		-- Log FUORI dalla transazione
		EXEC dbo.uspId_upd @Id = @Id, @IdSessione = @IdSessione, @Operazione = 'U';

		SELECT ReturnValue = @returnValue;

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

-- ===== sql\procedures\uspAliquoteIva_get_Natura_SelectList.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE OR ALTER PROCEDURE dbo.uspAliquoteIva_get_Natura_SelectList
	@IdSelected VARCHAR(4) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY

		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @IdSelected = NULLIF(LTRIM(RTRIM(@IdSelected)), '');

		-- Codici natura della fattura elettronica (N1...N7), preceduti dal codice
		SELECT Id, [Text], Selected
		FROM (
			SELECT
				Id = CAST('0000' AS VARCHAR(4)),
				[Text] = CAST('(Selezionare)' AS VARCHAR(200)),
				Selected = CAST(IIF(@IdSelected IS NULL OR @IdSelected = '0000', 1, 0) AS BIT),
				Pos = 0

			UNION ALL

			SELECT
				Id,
				[Text] = CAST(Id + ' - ' + Nome AS VARCHAR(200)),
				Selected = CAST(IIF(Id = @IdSelected, 1, 0) AS BIT),
				Pos = 1
			FROM dbo.tblAliquoteIvaNatura
			-- N2, N3 e N6 senza sottocodice non sono più validi dal 1° gennaio 2021 (lo SdI scarta la fattura): si
			-- vedono solo se già scelti, per correggerli (X4.4)
			WHERE
				Id NOT IN ('N2', 'N3', 'N6')
				OR Id = @IdSelected
		) t
		ORDER BY Pos, Id;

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

-- ===== sql\procedures\uspDiwassAllegatiVii_upd.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Salva l'Allegato VII (bozza o già annunciato su DIWASS: in quel caso, se i dati cambiano, le modifiche restano da
-- inviare, DaInviare = 1; un salvataggio senza modifiche lascia DaInviare com'era).
-- @Soggetti è l'elenco JSON dei soggetti ([{ruolo, pos, idSede, contattoNome, contattoTelefono, contattoEmail,
-- mezzoTrasporto, impiantoIntermedio, nomeRiservato, motivoRiservatezza}]): sostituisce quelli salvati. I controlli di
-- completezza sono all'invio (uspDiwassAllegatiVii_get_Invio): qui solo quelli che rendono il dato incoerente
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassAllegatiVii_upd]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@TipoDestinazione CHAR(1) = NULL,
	@DataSpedizione DATE = NULL,
	@Quantita DECIMAL(18, 5) = NULL,
	@UnitaQuantita CHAR(1) = NULL,
	@Contenitore VARCHAR(100) = NULL,
	@LuogoPartenza VARCHAR(300) = NULL,
	@ResponsabileNome VARCHAR(100) = NULL,
	@ResponsabileTelefono VARCHAR(50) = NULL,
	@ResponsabileEmail VARCHAR(100) = NULL,
	@IdEer CHAR(6) = NULL,
	@Descrizione VARCHAR(500) = NULL,
	@CodiceDoganale VARCHAR(50) = NULL,
	@IdNazioneSpedizione CHAR(3) = NULL,
	@IdNazioneDestinazione CHAR(3) = NULL,
	@IdNazioneTransito1 CHAR(3) = NULL,
	@IdNazioneTransito2 CHAR(3) = NULL,
	@IdAttivita CHAR(2) = NULL,
	@Codice NVARCHAR(40) = NULL,
	@FirmaRuolo VARCHAR(100) = NULL,
	@ProduttoreFirmaNome VARCHAR(100) = NULL,
	@ProduttoreFirmaRuolo VARCHAR(100) = NULL,
	@ProduttoreFirmaData DATETIME2(0) = NULL,
	@Note VARCHAR(500) = NULL,
	@Soggetti NVARCHAR(MAX) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(400) = NULL;

		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @TipoDestinazione = ISNULL(NULLIF(LTRIM(RTRIM(@TipoDestinazione)), ''), 'R');
		SET @UnitaQuantita = ISNULL(NULLIF(LTRIM(RTRIM(@UnitaQuantita)), ''), 'T');
		SET @Contenitore = dbo.ufnStringhe_get_SenzaSpazi(@Contenitore, 0, 1);
		SET @LuogoPartenza = dbo.ufnStringhe_get_SenzaSpazi(@LuogoPartenza, 0, 1);
		SET @ResponsabileNome = dbo.ufnStringhe_get_SenzaSpazi(@ResponsabileNome, 0, 1);
		SET @ResponsabileTelefono = dbo.ufnStringhe_get_SenzaSpazi(@ResponsabileTelefono, 0, 1);
		SET @ResponsabileEmail = dbo.ufnStringhe_get_SenzaSpazi(@ResponsabileEmail, 0, 1);
		SET @IdEer = NULLIF(NULLIF(LTRIM(RTRIM(@IdEer)), ''), '000000');
		SET @Descrizione = dbo.ufnStringhe_get_SenzaSpazi(@Descrizione, 0, 1);
		SET @CodiceDoganale = dbo.ufnStringhe_get_SenzaSpazi(@CodiceDoganale, 0, 1);
		SET @IdNazioneSpedizione = NULLIF(NULLIF(LTRIM(RTRIM(@IdNazioneSpedizione)), ''), '000');
		SET @IdNazioneDestinazione = NULLIF(NULLIF(LTRIM(RTRIM(@IdNazioneDestinazione)), ''), '000');
		SET @IdNazioneTransito1 = NULLIF(NULLIF(LTRIM(RTRIM(@IdNazioneTransito1)), ''), '000');
		SET @IdNazioneTransito2 = NULLIF(NULLIF(LTRIM(RTRIM(@IdNazioneTransito2)), ''), '000');
		SET @IdAttivita = NULLIF(NULLIF(LTRIM(RTRIM(@IdAttivita)), ''), '00');
		SET @Codice = NULLIF(LTRIM(RTRIM(@Codice)), '');
		SET @FirmaRuolo = dbo.ufnStringhe_get_SenzaSpazi(@FirmaRuolo, 0, 1);
		SET @ProduttoreFirmaNome = dbo.ufnStringhe_get_SenzaSpazi(@ProduttoreFirmaNome, 0, 1);
		SET @ProduttoreFirmaRuolo = dbo.ufnStringhe_get_SenzaSpazi(@ProduttoreFirmaRuolo, 0, 1);
		SET @Note = dbo.ufnStringhe_get_SenzaSpazi(@Note, 0, 1);

		IF @Id IS NULL OR @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'I parametri @Id e @IdSessione non possono essere vuoti';
			GOTO BRANCH_END;
		END
		IF @TipoDestinazione NOT IN ('R', 'L') OR @UnitaQuantita NOT IN ('T', 'M')
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Tipo di destinazione o unità della quantità non validi';
			GOTO BRANCH_END;
		END
		IF @Quantita IS NOT NULL AND @Quantita <= 0
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La quantità deve essere maggiore di zero';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sulla funzione
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'DWA',
			@Permesso = @permesso OUTPUT;
		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sul record (titolarità): azienda del contesto
		DECLARE @idAzienda CHAR(16);
		DECLARE @stato VARCHAR(20);
		DECLARE @ricevuto BIT;
		DECLARE @nazioneSpedizioneAttuale CHAR(3);
		DECLARE @nazioneDestinazioneAttuale CHAR(3);
		SELECT
			@idAzienda = a.IdAziendaInterna,
			@stato = a.Stato,
			@ricevuto = ISNULL(a.Ricevuto, 0),
			@nazioneSpedizioneAttuale = a.IdNazioneSpedizione,
			@nazioneDestinazioneAttuale = a.IdNazioneDestinazione
		FROM
			dbo.tblDiwassAllegatiVii a
			INNER JOIN dbo.tblSessioni e ON a.IdAziendaInterna = e.IdAzienda
		WHERE
			a.Id = @Id
			AND a.Lock <= 2
			AND e.Id = @IdSessione;

		IF @idAzienda IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Allegato VII non trovato nell''azienda del contesto';
			GOTO BRANCH_END;
		END
		IF @ricevuto = 1
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''Allegato VII è stato ricevuto da DIWASS: lo modifica solo chi organizza la spedizione';
			GOTO BRANCH_END;
		END
		IF @stato IS NOT NULL AND @stato <> 'ANNOUNCED'
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''Allegato VII è ' + LOWER(dbo.ufnDiwassAllegatiVii_get_StatoDescrizione(@stato)) + ' su DIWASS: non si può più modificare';
			GOTO BRANCH_END;
		END
		-- Su DIWASS i paesi coinvolti non si cambiano dopo l'annuncio
		IF @stato = 'ANNOUNCED'
			AND (ISNULL(@IdNazioneSpedizione, '') <> ISNULL(@nazioneSpedizioneAttuale, '')
				OR ISNULL(@IdNazioneDestinazione, '') <> ISNULL(@nazioneDestinazioneAttuale, ''))
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Dopo l''invio a DIWASS i paesi di spedizione e di destinazione non si possono cambiare';
			GOTO BRANCH_END;
		END

		-- Codice internazionale nel formato "lista|codice" della select
		DECLARE @listaCodice VARCHAR(10) = NULL;
		DECLARE @codiceRifiuto NVARCHAR(20) = NULL;
		IF @Codice IS NOT NULL
		BEGIN
			SET @listaCodice = LEFT(@Codice, CHARINDEX('|', @Codice + '|') - 1);
			SET @codiceRifiuto = NULLIF(SUBSTRING(@Codice, CHARINDEX('|', @Codice + '|') + 1, 20), '');
			IF NOT EXISTS (SELECT 1
			FROM dbo.tblDiwassCodiciRifiuti
			WHERE
				Lista = @listaCodice
				AND Codice = @codiceRifiuto
			)
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = 'Codice internazionale del rifiuto non valido';
				GOTO BRANCH_END;
			END
		END

		-- Soggetti
		DECLARE @elenco TABLE (
			Ruolo CHAR(1) NOT NULL,
			Pos TINYINT NOT NULL,
			IdSede CHAR(16) NULL,
			ContattoNome VARCHAR(100) NULL,
			ContattoTelefono VARCHAR(50) NULL,
			ContattoEmail VARCHAR(100) NULL,
			MezzoTrasporto CHAR(1) NULL,
			ImpiantoIntermedio BIT NULL,
			NomeRiservato BIT NULL,
			MotivoRiservatezza VARCHAR(500) NULL,
			PRIMARY KEY (Ruolo, Pos)
		);
		INSERT INTO @elenco (Ruolo, Pos, IdSede, ContattoNome, ContattoTelefono, ContattoEmail, MezzoTrasporto, ImpiantoIntermedio, NomeRiservato, MotivoRiservatezza)
		SELECT
			j.ruolo,
			j.pos,
			NULLIF(NULLIF(LTRIM(RTRIM(j.idSede)), ''), REPLICATE('0', 16)),
			NULLIF(LTRIM(RTRIM(j.contattoNome)), ''),
			NULLIF(LTRIM(RTRIM(j.contattoTelefono)), ''),
			NULLIF(LTRIM(RTRIM(j.contattoEmail)), ''),
			NULLIF(LTRIM(RTRIM(j.mezzoTrasporto)), ''),
			j.impiantoIntermedio,
			j.nomeRiservato,
			NULLIF(LTRIM(RTRIM(j.motivoRiservatezza)), '')
		FROM OPENJSON(ISNULL(@Soggetti, N'[]'))
		WITH (
			ruolo CHAR(1),
			pos TINYINT,
			idSede CHAR(16),
			contattoNome VARCHAR(100),
			contattoTelefono VARCHAR(50),
			contattoEmail VARCHAR(100),
			mezzoTrasporto CHAR(1),
			impiantoIntermedio BIT,
			nomeRiservato BIT,
			motivoRiservatezza VARCHAR(500)
		) j;

		-- Le righe senza sede (casella lasciata su "Selezionare") non si salvano
		DELETE @elenco
		WHERE IdSede IS NULL;

		-- Con un'operazione R12/R13 (recupero intermedio) l'impianto è sempre intermedio (D5.3)
		IF EXISTS (SELECT 1
		FROM dbo.tblRifiutiAttivitaRecuperoSmaltimento
		WHERE
			Id = @IdAttivita
			AND Codice IN ('R12', 'R13')
		)
			UPDATE @elenco
			SET ImpiantoIntermedio = 1
			WHERE Ruolo = 'I';

		IF EXISTS (SELECT 1
		FROM @elenco
		WHERE
			Ruolo NOT IN ('O', 'P', 'D', 'I', 'T')
			OR Pos NOT BETWEEN 1 AND 3
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Ruolo o posizione dei soggetti non validi';
			GOTO BRANCH_END;
		END
		IF EXISTS (SELECT 1
		FROM @elenco
		WHERE
			Ruolo = 'T'
			AND ISNULL(MezzoTrasporto, '') NOT IN ('R', 'T', 'S', 'A', 'W')
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare il mezzo di trasporto di ogni trasportatore';
			GOTO BRANCH_END;
		END

		-- Chi organizza è sempre l'azienda dell'Allegato VII
		DELETE @elenco
		WHERE
			Ruolo = 'O'
			AND IdSede <> @idAzienda;
		IF NOT EXISTS (SELECT 1
		FROM @elenco
		WHERE Ruolo = 'O')
			INSERT INTO @elenco (Ruolo, Pos, IdSede)
			VALUES ('O', 1, @idAzienda);

		-- Ogni soggetto deve essere visibile nel contesto e collegato a DIWASS con il ruolo WSR nuovo o valido
		DECLARE @nonCollegato VARCHAR(200) = (
			SELECT TOP 1 s.NomeCompleto
			FROM
				@elenco x
				INNER JOIN dbo.tblSedi s ON x.IdSede = s.Id
				LEFT JOIN dbo.tblDiwassOperatori o ON x.IdSede = o.Id AND o.Stato IN ('NEW', 'VALID')
				LEFT JOIN dbo.ufnDiwassOperatori_get_SediBySessione_List(@IdSessione) v ON x.IdSede = v.Id
			WHERE
				x.Ruolo <> 'O'
				AND
					(
					o.Id IS NULL
					OR v.Id IS NULL
					)
		);
		IF @nonCollegato IS NOT NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il soggetto ' + @nonCollegato + ' non è collegato a DIWASS (Diwass > Operatori)';
			GOTO BRANCH_END;
		END
		IF EXISTS (SELECT 1
		FROM @elenco
		WHERE
			Ruolo = 'I'
			AND NomeRiservato = 1
			AND MotivoRiservatezza IS NULL
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare perché il nome dell''impianto è riservato';
			GOTO BRANCH_END;
		END

		-- Dati prima del salvataggio: su un documento annunciato le modifiche restano da inviare solo se qualcosa cambia
		DECLARE @prima NVARCHAR(MAX) = (
			SELECT
				a.TipoDestinazione, a.DataSpedizione, a.Quantita, a.UnitaQuantita, a.Contenitore, a.LuogoPartenza,
				a.ResponsabileNome, a.ResponsabileTelefono, a.ResponsabileEmail, a.IdEer, a.Descrizione, a.CodiceDoganale,
				a.IdNazioneSpedizione, a.IdNazioneDestinazione, a.IdNazioneTransito1, a.IdNazioneTransito2, a.IdAttivita,
				a.ListaCodice, a.Codice, a.FirmaRuolo, a.ProduttoreFirmaNome, a.ProduttoreFirmaRuolo, a.ProduttoreFirmaData, a.Note,
				Soggetti = (
					SELECT x.Ruolo, x.Pos, x.IdSede, x.ContattoNome, x.ContattoTelefono, x.ContattoEmail, x.MezzoTrasporto, x.ImpiantoIntermedio, x.NomeRiservato, x.MotivoRiservatezza
					FROM dbo.tblDiwassAllegatiViiSoggetti x
					WHERE x.Id = a.Id
					ORDER BY x.Ruolo, x.Pos
					FOR JSON PATH)
			FROM dbo.tblDiwassAllegatiVii a
			WHERE a.Id = @Id FOR JSON PATH, INCLUDE_NULL_VALUES);

		BEGIN TRANSACTION;
			UPDATE dbo.tblDiwassAllegatiVii
			SET
				TipoDestinazione = @TipoDestinazione,
				DataSpedizione = @DataSpedizione,
				Quantita = @Quantita,
				UnitaQuantita = @UnitaQuantita,
				Contenitore = @Contenitore,
				LuogoPartenza = @LuogoPartenza,
				ResponsabileNome = @ResponsabileNome,
				ResponsabileTelefono = @ResponsabileTelefono,
				ResponsabileEmail = @ResponsabileEmail,
				IdEer = @IdEer,
				Descrizione = @Descrizione,
				CodiceDoganale = @CodiceDoganale,
				IdNazioneSpedizione = @IdNazioneSpedizione,
				IdNazioneDestinazione = @IdNazioneDestinazione,
				IdNazioneTransito1 = @IdNazioneTransito1,
				IdNazioneTransito2 = @IdNazioneTransito2,
				IdAttivita = @IdAttivita,
				ListaCodice = @listaCodice,
				Codice = @codiceRifiuto,
				FirmaRuolo = @FirmaRuolo,
				ProduttoreFirmaNome = @ProduttoreFirmaNome,
				ProduttoreFirmaRuolo = @ProduttoreFirmaRuolo,
				ProduttoreFirmaData = @ProduttoreFirmaData,
				Note = @Note,
				DaInviare = IIF(@stato = 'ANNOUNCED', DaInviare, NULL),
				Lock = 0
			WHERE
				Id = @Id
				AND Lock <= 2;

			IF @@ROWCOUNT = 0
			BEGIN
				ROLLBACK TRANSACTION;
				SET @returnValue = -1;
				SET @returnMessage = 'Allegato VII non trovato o già eliminato';
				GOTO BRANCH_END;
			END

			-- Soggetti: l'identificativo del soggetto nel documento (PartyUuid) resta finché non cambia la sede
			DELETE x
			FROM dbo.tblDiwassAllegatiViiSoggetti x
			WHERE
				x.Id = @Id
				AND NOT EXISTS ( SELECT 1 FROM @elenco n WHERE n.Ruolo = x.Ruolo AND n.Pos = x.Pos AND n.IdSede = x.IdSede );

			UPDATE x
			SET
				ContattoNome = n.ContattoNome,
				ContattoTelefono = n.ContattoTelefono,
				ContattoEmail = n.ContattoEmail,
				MezzoTrasporto = n.MezzoTrasporto,
				ImpiantoIntermedio = n.ImpiantoIntermedio,
				NomeRiservato = n.NomeRiservato,
				MotivoRiservatezza = n.MotivoRiservatezza
			FROM
				dbo.tblDiwassAllegatiViiSoggetti x
				INNER JOIN @elenco n ON x.Ruolo = n.Ruolo AND x.Pos = n.Pos AND x.IdSede = n.IdSede
			WHERE x.Id = @Id;

			INSERT INTO dbo.tblDiwassAllegatiViiSoggetti (Id, Ruolo, Pos, IdSede, ContattoNome, ContattoTelefono, ContattoEmail, MezzoTrasporto, ImpiantoIntermedio, NomeRiservato, MotivoRiservatezza)
			SELECT @Id, n.Ruolo, n.Pos, n.IdSede, n.ContattoNome, n.ContattoTelefono, n.ContattoEmail, n.MezzoTrasporto, n.ImpiantoIntermedio, n.NomeRiservato, n.MotivoRiservatezza
			FROM @elenco n
			WHERE NOT EXISTS ( SELECT 1 FROM dbo.tblDiwassAllegatiViiSoggetti x WHERE x.Id = @Id AND x.Ruolo = n.Ruolo AND x.Pos = n.Pos );

			IF @stato = 'ANNOUNCED'
			BEGIN
				DECLARE @dopo NVARCHAR(MAX) = (
					SELECT
						a.TipoDestinazione, a.DataSpedizione, a.Quantita, a.UnitaQuantita, a.Contenitore, a.LuogoPartenza,
						a.ResponsabileNome, a.ResponsabileTelefono, a.ResponsabileEmail, a.IdEer, a.Descrizione, a.CodiceDoganale,
						a.IdNazioneSpedizione, a.IdNazioneDestinazione, a.IdNazioneTransito1, a.IdNazioneTransito2, a.IdAttivita,
						a.ListaCodice, a.Codice, a.FirmaRuolo, a.ProduttoreFirmaNome, a.ProduttoreFirmaRuolo, a.ProduttoreFirmaData, a.Note,
						Soggetti = (
							SELECT x.Ruolo, x.Pos, x.IdSede, x.ContattoNome, x.ContattoTelefono, x.ContattoEmail, x.MezzoTrasporto, x.ImpiantoIntermedio, x.NomeRiservato, x.MotivoRiservatezza
							FROM dbo.tblDiwassAllegatiViiSoggetti x
							WHERE x.Id = a.Id
							ORDER BY x.Ruolo, x.Pos
							FOR JSON PATH)
					FROM dbo.tblDiwassAllegatiVii a
					WHERE a.Id = @Id FOR JSON PATH, INCLUDE_NULL_VALUES);

				-- Confronto esatto (anche maiuscole e minuscole)
				IF @dopo COLLATE Latin1_General_BIN2 <> @prima COLLATE Latin1_General_BIN2
					UPDATE dbo.tblDiwassAllegatiVii
					SET DaInviare = 1
					WHERE Id = @Id;
			END
		COMMIT TRANSACTION;

		-- Log FUORI dalla transazione
		EXEC dbo.uspId_upd @Id = @Id, @IdSessione = @IdSessione, @Operazione = 'U';

		SELECT ReturnValue = @returnValue;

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

-- ===== sql\procedures\uspDiwassAllegatiVii_get_Invio.sql
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Dati dell'Allegato VII da mandare all'hub DIWASS (JSON) per @Operazione: I invio, A aggiornamento, N annullamento,
-- S lettura dello stato. Per I e A controlla che il documento sia completo e restituisce in un solo messaggio tutto
-- quello che manca. La firma di chi organizza è dell'utente della sessione (nome, email) con il ruolo della scheda.
-- Restituisce rtn = JSON (assegnato a variabile, così non viene spezzato in più righe)
CREATE OR ALTER PROCEDURE [dbo].[uspDiwassAllegatiVii_get_Invio]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@Operazione CHAR(1) = NULL,
	@Motivo VARCHAR(500) = NULL
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(2000) = NULL;

		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Operazione = NULLIF(LTRIM(RTRIM(@Operazione)), '');
		SET @Motivo = dbo.ufnStringhe_get_SenzaSpazi(@Motivo, 0, 1);

		IF @Id IS NULL OR @IdSessione IS NULL OR ISNULL(@Operazione, '') NOT IN ('I', 'A', 'N', 'S')
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Parametri non validi';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sulla funzione
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'DWA',
			@Permesso = @permesso OUTPUT;
		IF IIF(@Operazione = 'S', 1, 2) > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Controlla il permesso sul record (titolarità): azienda del contesto
		DECLARE @idAzienda CHAR(16);
		DECLARE @idUtente CHAR(16);
		DECLARE @stato VARCHAR(20);
		DECLARE @numero VARCHAR(50);
		DECLARE @lock TINYINT;
		DECLARE @ricevuto BIT;
		DECLARE @dataSpedizione DATE;
		SELECT
			@idAzienda = a.IdAziendaInterna,
			@idUtente = e.IdUtente,
			@stato = a.Stato,
			@numero = a.Numero,
			@lock = a.Lock,
			@ricevuto = ISNULL(a.Ricevuto, 0),
			@dataSpedizione = a.DataSpedizione
		FROM
			dbo.tblDiwassAllegatiVii a
			INNER JOIN dbo.tblSessioni e ON a.IdAziendaInterna = e.IdAzienda
		WHERE
			a.Id = @Id
			AND e.Id = @IdSessione;

		IF @idAzienda IS NULL OR @lock <> 0
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Allegato VII non trovato nell''azienda del contesto: salvarlo prima dell''invio';
			GOTO BRANCH_END;
		END

		-- Stato ammesso per l'operazione. Un documento ricevuto da DIWASS lo gestisce chi organizza: si legge solo lo stato
		IF @ricevuto = 1 AND @Operazione <> 'S'
			SET @returnMessage = 'L''Allegato VII è stato ricevuto da DIWASS: lo invia, aggiorna o annulla solo chi organizza la spedizione';
		ELSE IF @Operazione = 'I' AND @stato IS NOT NULL
			SET @returnMessage = 'L''Allegato VII è già stato inviato a DIWASS';
		ELSE IF @Operazione IN ('A', 'N') AND ISNULL(@stato, '') <> 'ANNOUNCED'
			SET @returnMessage = IIF(@stato IS NULL,
				'L''Allegato VII non è ancora stato inviato a DIWASS',
				'L''Allegato VII è ' + LOWER(dbo.ufnDiwassAllegatiVii_get_StatoDescrizione(@stato)) + ' su DIWASS: non si può più ' + IIF(@Operazione = 'A', 'modificare', 'annullare'));
		ELSE IF @Operazione = 'S' AND @numero IS NULL
			SET @returnMessage = 'L''Allegato VII non è ancora stato inviato a DIWASS';
		ELSE IF @Operazione = 'N' AND @Motivo IS NULL
			SET @returnMessage = 'Indicare il motivo dell''annullamento';
		IF @returnMessage IS NOT NULL
		BEGIN
			SET @returnValue = -1;
			GOTO BRANCH_END;
		END

		-- Credenziale DIWASS associata all'azienda in Diwass > Aziende
		DECLARE @idCredenziale CHAR(16) = (
			SELECT c.IdDiwass
			FROM
				dbo.tblDiwassCredenzialiAziende a
				INNER JOIN dbo.tblDiwassCredenziali c ON a.IdCredenziale = c.Id
			WHERE
				a.IdAziendaInterna = @idAzienda
				AND c.Lock = 0
		);
		IF @idCredenziale IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'L''azienda non ha una credenziale DIWASS: chiedere all''amministratore di associarla in Diwass > Aziende';
			GOTO BRANCH_END;
		END

		-- Firma: utente della sessione
		DECLARE @firmaNome VARCHAR(100);
		DECLARE @firmaEmail VARCHAR(100);
		SELECT
			@firmaNome = NULLIF(LTRIM(RTRIM(ISNULL(Nome, '') + ' ' + ISNULL(Cognome, ''))), ''),
			@firmaEmail = Email
		FROM dbo.tblUtenti
		WHERE Id = @idUtente;

		-- Completezza (invio e aggiornamento)
		IF @Operazione IN ('I', 'A')
		BEGIN
			DECLARE @mancanti TABLE (Pos INT IDENTITY(1, 1), Testo NVARCHAR(200));

			INSERT INTO @mancanti (Testo)
			SELECT x.Testo
			FROM
				dbo.tblDiwassAllegatiVii a
				CROSS APPLY (
					VALUES
						(IIF(a.DataSpedizione IS NULL, N'data della spedizione', NULL)),
						(IIF(ISNULL(a.Quantita, 0) <= 0, N'quantità', NULL)),
						(IIF(a.LuogoPartenza IS NULL, N'luogo di partenza', NULL)),
						(IIF(a.ResponsabileNome IS NULL OR a.ResponsabileTelefono IS NULL OR a.ResponsabileEmail IS NULL, N'nome, telefono ed email del responsabile del luogo di partenza', NULL)),
						(IIF(a.IdEer IS NULL, N'codice EER', NULL)),
						(IIF(a.Codice IS NULL, N'codice internazionale del rifiuto (Basel, OCSE)', NULL)),
						(IIF(a.Descrizione IS NULL, N'descrizione usuale del rifiuto', NULL)),
						(IIF(a.IdAttivita IS NULL, N'operazione di recupero', NULL)),
						(IIF(a.IdNazioneSpedizione IS NULL OR a.IdNazioneDestinazione IS NULL, N'paesi di spedizione e di destinazione', NULL)),
						(IIF(a.FirmaRuolo IS NULL, N'ruolo di chi firma', NULL)),
						(IIF(@firmaNome IS NULL OR @firmaEmail IS NULL, N'nome ed email dell''utente che firma (Impostazioni > Utenti)', NULL))
				) x (Testo)
			WHERE
				a.Id = @Id
				AND x.Testo IS NOT NULL;

			-- Operazione di recupero: deve essere una R (spedizioni della lista verde)
			IF EXISTS (
				SELECT 1
				FROM
					dbo.tblDiwassAllegatiVii a
					INNER JOIN dbo.tblRifiutiAttivitaRecuperoSmaltimento r ON a.IdAttivita = r.Id
				WHERE
					a.Id = @Id
					AND r.Codice NOT LIKE 'R%'
			)
				INSERT INTO @mancanti (Testo) VALUES (N'operazione di recupero (R1-R13), non di smaltimento');

			-- Soggetti obbligatori
			IF NOT EXISTS (SELECT 1
			FROM dbo.tblDiwassOperatori
			WHERE
				Id = @idAzienda
				AND Stato IN ('NEW', 'VALID')
			)
				INSERT INTO @mancanti (Testo) VALUES (N'collegamento a DIWASS dell''azienda che organizza (Diwass > Operatori)');
			IF NOT EXISTS (SELECT 1
			FROM dbo.tblDiwassAllegatiViiSoggetti
			WHERE
				Id = @Id
				AND Ruolo = 'D'
			)
				INSERT INTO @mancanti (Testo) VALUES (N'destinatario');
			IF NOT EXISTS (SELECT 1
			FROM dbo.tblDiwassAllegatiViiSoggetti
			WHERE
				Id = @Id
				AND Ruolo = 'I'
			)
				INSERT INTO @mancanti (Testo) VALUES (N'impianto di recupero o laboratorio');
			IF NOT EXISTS (SELECT 1
			FROM dbo.tblDiwassAllegatiViiSoggetti
			WHERE
				Id = @Id
				AND Ruolo = 'T'
			)
				INSERT INTO @mancanti (Testo) VALUES (N'almeno un trasportatore');

			INSERT INTO @mancanti (Testo)
			SELECT N'contatto (nome, telefono ed email) di ' + s.NomeCompleto
			FROM
				dbo.tblDiwassAllegatiViiSoggetti x
				INNER JOIN dbo.tblSedi s ON x.IdSede = s.Id
			WHERE
				x.Id = @Id
				AND
					(
					x.ContattoNome IS NULL
					OR x.ContattoTelefono IS NULL
					OR x.ContattoEmail IS NULL
					);

			INSERT INTO @mancanti (Testo)
			SELECT N'collegamento a DIWASS di ' + s.NomeCompleto
			FROM
				dbo.tblDiwassAllegatiViiSoggetti x
				INNER JOIN dbo.tblSedi s ON x.IdSede = s.Id
				LEFT JOIN dbo.tblDiwassOperatori o ON x.IdSede = o.Id AND o.Stato IN ('NEW', 'VALID')
			WHERE
				x.Id = @Id
				AND x.Ruolo <> 'O'
				AND o.Id IS NULL;

			IF EXISTS (SELECT 1
			FROM dbo.tblDiwassAllegatiViiSoggetti
			WHERE
				Id = @Id
				AND Ruolo = 'P'
			)
				AND EXISTS (
					SELECT 1
					FROM dbo.tblDiwassAllegatiVii
					WHERE
						Id = @Id
						AND
							(
							ProduttoreFirmaNome IS NULL
							OR ProduttoreFirmaRuolo IS NULL
							OR ProduttoreFirmaData IS NULL
							)
				)
				INSERT INTO @mancanti (Testo) VALUES (N'conferma del produttore (nome, ruolo e data)');

			IF EXISTS (SELECT 1
			FROM @mancanti)
			BEGIN
				SET @returnValue = -1;
				SET @returnMessage = LEFT(N'Per inviare l''Allegato VII a DIWASS completare: '
					+ STUFF((SELECT N'; ' + Testo
					FROM @mancanti ORDER BY Pos FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, N''), 2000);
				GOTO BRANCH_END;
			END
		END

		-- Invio almeno due giorni lavorativi prima della spedizione (Reg. UE 2024/1157 art. 18.5; DIWASS lo controlla
		-- nella sua interfaccia web): la data della spedizione non può essere precedente alla prima ammessa
		DECLARE @dataMinima DATE = dbo.ufnDiwassAllegatiVii_get_DataSpedizioneMinima(CAST(GETDATE() AS DATE));
		IF @Operazione = 'I' AND @dataSpedizione < @dataMinima
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La data della spedizione deve essere il ' + CONVERT(VARCHAR(10), @dataMinima, 103) + ' o successiva: l''Allegato VII va inviato almeno due giorni lavorativi prima della spedizione';
			GOTO BRANCH_END;
		END

		DECLARE @json NVARCHAR(MAX) = (
			SELECT
				idCredenziale = @idCredenziale,
				numero = a.Numero,
				arrangerIsProducer = CAST(IIF(EXISTS (SELECT 1
				FROM dbo.tblDiwassAllegatiViiSoggetti p
				WHERE
					p.Id = a.Id
					AND p.Ruolo = 'P'
				), 0, 1) AS BIT),
				tipoDestinazione = a.TipoDestinazione,
				dataSpedizione = a.DataSpedizione,
				quantita = a.Quantita,
				unitaQuantita = a.UnitaQuantita,
				contenitore = a.Contenitore,
				luogoPartenza = a.LuogoPartenza,
				responsabileNome = a.ResponsabileNome,
				responsabileTelefono = a.ResponsabileTelefono,
				responsabileEmail = a.ResponsabileEmail,
				-- Elenco europeo dei rifiuti nel formato DIWASS ("15 01 01", con l'asterisco se pericoloso)
				eer = LEFT(a.IdEer, 2) + ' ' + SUBSTRING(a.IdEer, 3, 2) + ' ' + RIGHT(a.IdEer, 2) + IIF(e.Pericoloso = 1, '*', ''),
				listaCodice = a.ListaCodice,
				codice = a.Codice,
				descrizione = a.Descrizione,
				operazione = r.Codice,
				codiceDoganale = a.CodiceDoganale,
				paeseSpedizione = a.IdNazioneSpedizione,
				paeseDestinazione = a.IdNazioneDestinazione,
				paeseTransito1 = a.IdNazioneTransito1,
				paeseTransito2 = a.IdNazioneTransito2,
				firmaNome = @firmaNome,
				firmaRuolo = a.FirmaRuolo,
				firmaEmail = @firmaEmail,
				produttoreFirmaNome = a.ProduttoreFirmaNome,
				produttoreFirmaRuolo = a.ProduttoreFirmaRuolo,
				produttoreFirmaData = a.ProduttoreFirmaData,
				motivo = @Motivo,
				soggetti = (
					SELECT
						ruolo = x.Ruolo,
						pos = x.Pos,
						operatorInternalId = o.OperatorInternalId,
						partyUuid = x.PartyUuid,
						contattoNome = x.ContattoNome,
						contattoTelefono = x.ContattoTelefono,
						contattoEmail = x.ContattoEmail,
						mezzoTrasporto = x.MezzoTrasporto,
						-- R12/R13: impianto sempre intermedio, anche se salvato prima della regola (D5.3)
						impiantoIntermedio = IIF(x.Ruolo = 'I' AND r.Codice IN ('R12', 'R13'), 1, ISNULL(x.ImpiantoIntermedio, 0)),
						nomeRiservato = ISNULL(x.NomeRiservato, 0),
						motivoRiservatezza = x.MotivoRiservatezza
					FROM
						dbo.tblDiwassAllegatiViiSoggetti x
						LEFT JOIN dbo.tblDiwassOperatori o ON x.IdSede = o.Id
					WHERE x.Id = a.Id
					ORDER BY x.Ruolo, x.Pos
					FOR JSON PATH
				)
			FROM
				dbo.tblDiwassAllegatiVii a
				LEFT JOIN dbo.tblRifiutiEer e ON a.IdEer = e.Id
				LEFT JOIN dbo.tblRifiutiAttivitaRecuperoSmaltimento r ON a.IdAttivita = r.Id
			WHERE a.Id = @Id FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES);

		SELECT rtn = @json;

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

-- ===== Verifica: 4 righe con la data di modifica di oggi
SELECT name, modify_date FROM sys.procedures WHERE name IN ('uspAliquoteIva_upd','uspAliquoteIva_get_Natura_SelectList','uspDiwassAllegatiVii_upd','uspDiwassAllegatiVii_get_Invio') ORDER BY name;
