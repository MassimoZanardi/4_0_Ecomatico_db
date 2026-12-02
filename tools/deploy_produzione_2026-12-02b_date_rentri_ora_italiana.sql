/*
	Deploy produzione - 2026-12-02b - Date del RENTRI salvate in ora italiana

	Solo 4_0_ecomatico (DB comune a 40-demo e produzione). Una funzione nuova e due stored procedure, tutte
	CREATE OR ALTER, rieseguibili, nell'ordine indicato (le SP usano la funzione). Da eseguire da SSMS sul database
	4_0_ecomatico. Hub e codice dell'app invariati.

	L'hub restituisce le date e ore del formulario digitale in UTC; la 4.0 le salvava cosi' com'erano (un'ora indietro
	d'inverno, due d'estate). Le date gia' salvate non vengono modificate.

	1. ufnDate_get_DaUtc: nuova, converte una data e ora da UTC in ora italiana.
	2. uspRifiutiMovimenti_ins_DaAcquisizioneFormulario (RENTRI - Acquisisci da formulario digitale): inizio e fine
	   trasporto, data di emissione e data dell'analisi in ora italiana.
	3. uspRentriRegistrazioni_upd_Esito (RENTRI - Verifica esito): data di fine trasporto in ora italiana.

	In fondo la verifica: data di modifica, QUOTED_IDENTIFIER e una prova della funzione (atteso 11:00).
*/
-- ===== 1. ufnDate_get_DaUtc
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Converte in ora italiana (ora solare o legale) una data e ora in UTC: il RENTRI, e l'hub 1_0_RentriApi che ne
-- riporta i valori, restituiscono le date e ore in UTC (per esempio data_ora_inizio_trasporto e data_ora_arrivo
-- del dettaglio di un formulario digitale). Stesso fuso del modulo Importazione (uspRentriImportazioni_*) e
-- della 3.x (uspRifiutiSchede_ins_ImportazioneFormularioDigitale). Una data senza ora (mezzanotte UTC) resta lo
-- stesso giorno. NULL resta NULL
CREATE OR ALTER FUNCTION [dbo].[ufnDate_get_DaUtc]
(
	@DataOraUtc DATETIME2(0)
)
RETURNS DATETIME2(0)
AS
BEGIN
	RETURN CONVERT(DATETIME2(0), (@DataOraUtc AT TIME ZONE 'UTC') AT TIME ZONE 'W. Europe Standard Time');
END;
GO

-- ===== 2. uspRifiutiMovimenti_ins_DaAcquisizioneFormulario
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- Crea, in un'unica transazione, la bozza (Lock=2) di una Registrazione o di un Formulario a partire dai
-- dati di un formulario digitale RENTRI ("RENTRI - Acquisisci da formulario digitale", Rifiuti/Registrazioni
-- e Rifiuti/Formulari) - stesso ruolo della SP legacy 3.1 uspRifiutiSchede_ins_ImportazioneFormularioDigitale,
-- riscritta sullo schema 4.0. @ModalitaRitorno ('R'/'F') decide quale sola entità creare (mai entrambe:
-- in 4.0 Registrazioni e Formulari sono percorsi di creazione separati, a differenza della legacy).
--
-- Risoluzione FK/lookup interamente qui dentro, riusando le SP già esistenti invece di duplicarne la
-- logica: uspRifiutiAutorizzazioni_get_MatchImportazione (Produttore/Destinatario/Trasportatore/
-- Intermediario per Codice Fiscale) e uspRifiutiRegistrazioni_get_MatchCodiciImportazione (stato
-- fisico/attività R-D/esito/causale respingimento/analisi/ADR/unità di misura). Nessun match trovato -> il
-- relativo campo resta NULL, l'utente completa a mano da Edit; i soggetti non abbinati (nessuna o più
-- corrispondenze) tornano con l'Id in Avvisi (JSON) per la finestra "Da completare" della scheda.
--
-- La bozza risultante (Lock=2) segue esattamente lo stesso ciclo di vita di "Nuova registrazione"/"Nuovo
-- formulario": se l'utente preme Annulla in Edit, uspRifiutiRegistrazioni_del/uspRifiutiFormulari_del la
-- cancellano (hard delete, verificato che coprano tutte le tabelle popolate qui); se preme Salva, il
-- normale uspRifiutiRegistrazioni_upd/uspRifiutiFormulari_upd la finalizza con tutte le sue validazioni.
CREATE OR ALTER PROCEDURE [dbo].[uspRifiutiMovimenti_ins_DaAcquisizioneFormulario]
	@IdSessione CHAR(16) = NULL,
	@IdRegistro CHAR(16) = NULL,
	@IdOperazione CHAR(1) = NULL,
	@ModalitaRitorno CHAR(1) = NULL, -- 'R' Registrazione, 'F' Formulario

	@Numero VARCHAR(20) = NULL,
	@Stato VARCHAR(40) = NULL,
	@DataEmissione DATETIME2(0) = NULL, -- UTC, come restituito dall'hub (convertita in ora italiana sotto)
	@Esito VARCHAR(5) = NULL,
	@EsitoCausaleRespingimento VARCHAR(5) = NULL,
	@RespingimentoMotivo VARCHAR(500) = NULL,
	@DataOraFineTrasporto DATETIME2(0) = NULL, -- UTC, come restituito dall'hub
	@Eer CHAR(6) = NULL,
	@EerDescrizione VARCHAR(200) = NULL,
	@StatoFisico VARCHAR(5) = NULL,
	@ClassiPericolo VARCHAR(200) = NULL,
	@Provenienza CHAR(1) = NULL,
	@Quantita DECIMAL(18, 3) = NULL,
	@QuantitaDestino DECIMAL(18, 3) = NULL,
	@UnitaMisura VARCHAR(5) = NULL,
	@Note VARCHAR(500) = NULL,

	@ProduttoreAutorizzazione VARCHAR(20) = NULL,
	@ProduttoreCodiceFiscale VARCHAR(20) = NULL,
	@DestinatarioAutorizzazione VARCHAR(20) = NULL,
	@DestinatarioCodiceFiscale VARCHAR(20) = NULL,
	@TrasportatoreAutorizzazioneAlbo VARCHAR(20) = NULL,
	@TrasportatoreCodiceFiscale VARCHAR(20) = NULL,
	@IntermediarioAutorizzazioneAlbo VARCHAR(20) = NULL,
	@IntermediarioCodiceFiscale VARCHAR(20) = NULL,
	@Intermediario2AutorizzazioneAlbo VARCHAR(20) = NULL,
	@Intermediario2CodiceFiscale VARCHAR(20) = NULL,

	@Destinazione VARCHAR(5) = NULL,
	@DataOraInizioTrasporto VARCHAR(20) = NULL, -- "yyyy-MM-dd HH:mm" in UTC, come restituito dall'hub
	@ConducenteNome VARCHAR(50) = NULL,
	@ConducenteCognome VARCHAR(50) = NULL,
	@TargaMotrice VARCHAR(10) = NULL,
	@TargaRimorchio VARCHAR(10) = NULL,
	@Percorso VARCHAR(200) = NULL,
	@Colli VARCHAR(50) = NULL,
	@NumeroONU VARCHAR(20) = NULL,
	@ClasseADR VARCHAR(5) = NULL,
	@AdrNote VARCHAR(200) = NULL,
	@Analisi VARCHAR(20) = NULL,
	@AnalisiNumero VARCHAR(50) = NULL,
	@AnalisiData VARCHAR(40) = NULL, -- testo del RENTRI, data o data e ora in UTC
	@QuantitaVerificataPartenza BIT = 0
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY

		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;
		DECLARE @returnId CHAR(16) = NULL;

		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @IdRegistro = NULLIF(LTRIM(RTRIM(@IdRegistro)), '');
		SET @IdOperazione = NULLIF(LTRIM(RTRIM(@IdOperazione)), '');
		SET @ModalitaRitorno = NULLIF(LTRIM(RTRIM(@ModalitaRitorno)), '');
		SET @Numero = NULLIF(UPPER(LTRIM(RTRIM(@Numero))), '');
		SET @Stato = NULLIF(LTRIM(RTRIM(@Stato)), '');
		SET @EerDescrizione = NULLIF(LTRIM(RTRIM(@EerDescrizione)), '');
		SET @ClassiPericolo = NULLIF(LTRIM(RTRIM(@ClassiPericolo)), '');
		SET @Note = NULLIF(LTRIM(RTRIM(@Note)), '');
		SET @RespingimentoMotivo = NULLIF(LTRIM(RTRIM(@RespingimentoMotivo)), '');
		SET @ConducenteNome = NULLIF(LTRIM(RTRIM(@ConducenteNome)), '');
		SET @ConducenteCognome = NULLIF(LTRIM(RTRIM(@ConducenteCognome)), '');
		SET @TargaMotrice = NULLIF(LTRIM(RTRIM(@TargaMotrice)), '');
		SET @TargaRimorchio = NULLIF(LTRIM(RTRIM(@TargaRimorchio)), '');
		SET @Percorso = NULLIF(LTRIM(RTRIM(@Percorso)), '');
		SET @NumeroONU = NULLIF(LTRIM(RTRIM(@NumeroONU)), '');
		SET @AdrNote = NULLIF(LTRIM(RTRIM(@AdrNote)), '');
		SET @AnalisiNumero = NULLIF(LTRIM(RTRIM(@AnalisiNumero)), '');

		IF @IdSessione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @IdSessione non può essere vuoto';
			GOTO BRANCH_END;
		END
		IF @IdRegistro IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @IdRegistro non può essere vuoto';
			GOTO BRANCH_END;
		END
		IF @ModalitaRitorno NOT IN ('R', 'F')
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Il parametro @ModalitaRitorno deve essere ''R'' o ''F''';
			GOTO BRANCH_END;
		END
		IF @Numero IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Numero formulario non valorizzato';
			GOTO BRANCH_END;
		END

		DECLARE @permesso TINYINT;
		DECLARE @idFunzionePermesso CHAR(3) = IIF(@ModalitaRitorno = 'F', 'RFR', 'RRG');
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = @idFunzionePermesso,
			@Permesso = @permesso OUTPUT;

		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		IF NOT EXISTS (
			SELECT 1
			FROM
				dbo.tblRifiutiRegistri g
				INNER JOIN dbo.ufnSedi_get_SediInterneBySessione_List(@IdSessione) i ON g.IdSede = i.Id
			WHERE g.Id = @IdRegistro)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		DECLARE
			@operazione CHAR(1), @isProduttore BIT, @isTrasportatore BIT, @isDestinatario BIT,
			@isIntermediario BIT, @isEsito BIT, @isAttivitaRs BIT, @isIntegrazioneFir BIT, @isFormulario BIT,
			@isFormularioUnico BIT;
		SELECT
			@operazione = Operazione, @isProduttore = IsProduttore, @isTrasportatore = IsTrasportatore,
			@isDestinatario = IsDestinatario, @isIntermediario = IsIntermediario, @isEsito = IsEsito,
			@isAttivitaRs = IsAttivitaRs, @isIntegrazioneFir = IsIntegrazioneFir, @isFormulario = IsFormulario,
			@isFormularioUnico = ISNULL(IsFormularioUnico, 0)
		FROM dbo.tblRifiutiOperazioni
		WHERE Id = @IdOperazione;

		IF @operazione IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Causale non valida';
			GOTO BRANCH_END;
		END
		-- Il formulario unico degli spurghisti (art. 230, comma 5) si vidima su Vi.Vi.FIR: un FIR del RENTRI non lo diventa
		IF (@ModalitaRitorno = 'R' AND ISNULL(@isIntegrazioneFir, 0) = 0) OR (@ModalitaRitorno = 'F' AND ISNULL(@isFormulario, 0) = 0)
			OR @isFormularioUnico = 1
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La causale indicata non è valida per l''acquisizione da formulario digitale';
			GOTO BRANCH_END;
		END

		-- Duplicato: stesso numero di formulario già presente e attivo nel registro, scopato alla sola
		-- entità della modalità corrente (Registrazioni e Formulari sono percorsi di acquisizione
		-- indipendenti: lo stesso FIR può esistere come Registrazione e, separatamente, come Formulario)
		IF EXISTS (
			SELECT 1
			FROM dbo.tblRifiutiMovimenti m
			WHERE
				m.IdRegistro = @IdRegistro
				AND m.FormularioNumero = @Numero
				AND
					(
						(
						@ModalitaRitorno = 'R'
						AND EXISTS (SELECT 1 FROM dbo.tblRifiutiRegistrazioni r WHERE r.IdMovimento = m.Id AND r.Lock < 2)
						)
					OR
						(
						@ModalitaRitorno = 'F'
						AND EXISTS (SELECT 1 FROM dbo.tblRifiutiFormulari f WHERE f.IdMovimento = m.Id AND f.Lock < 2)
						)
					)
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Un''altra registrazione o formulario con lo stesso numero di formulario è già presente in questo registro';
			GOTO BRANCH_END;
		END

		-- ── Risoluzione FK/lookup, riusando le SP dedicate già esistenti ─────────────────────
		CREATE TABLE #match (
			IdAutorizzazioneProduttoreDetentore CHAR(16) NULL,
			IdAutorizzazioneDestinatario CHAR(16) NULL,
			IdAutorizzazioneTrasportatore1 CHAR(16) NULL,
			IdAutorizzazioneIntermediario1 CHAR(16) NULL,
			IdAutorizzazioneIntermediario2 CHAR(16) NULL,
			CorrispondenzeProduttore INT NULL,
			CorrispondenzeDestinatario INT NULL,
			CorrispondenzeTrasportatore INT NULL,
			CorrispondenzeIntermediario1 INT NULL,
			CorrispondenzeIntermediario2 INT NULL
		);
		INSERT #match
		EXEC dbo.uspRifiutiAutorizzazioni_get_MatchImportazione
			@ConMotivi = 1,
			@IdSessione = @IdSessione, @IdRegistro = @IdRegistro,
			@ProduttoreCodiceFiscale = @ProduttoreCodiceFiscale, @ProduttoreAutorizzazione = @ProduttoreAutorizzazione,
			@DestinatarioCodiceFiscale = @DestinatarioCodiceFiscale, @DestinatarioAutorizzazione = @DestinatarioAutorizzazione,
			@TrasportatoreCodiceFiscale = @TrasportatoreCodiceFiscale, @TrasportatoreAutorizzazione = @TrasportatoreAutorizzazioneAlbo,
			@IntermediarioCodiceFiscale = @IntermediarioCodiceFiscale, @IntermediarioAutorizzazione = @IntermediarioAutorizzazioneAlbo,
			@Intermediario2CodiceFiscale = @Intermediario2CodiceFiscale, @Intermediario2Autorizzazione = @Intermediario2AutorizzazioneAlbo;

		CREATE TABLE #codici (
			IdStatoFisico CHAR(1) NULL,
			IdAttivitaRs CHAR(2) NULL,
			IdAnalisiTipo CHAR(1) NULL,
			IdAdr CHAR(2) NULL,
			IdUnitaMisura CHAR(2) NULL,
			IdEsito CHAR(1) NULL,
			IdCausaleRespingimento CHAR(1) NULL
		);
		INSERT #codici
		EXEC dbo.uspRifiutiRegistrazioni_get_MatchCodiciImportazione
			@StatoFisicoCodice = @StatoFisico, @AttivitaRsCodice = @Destinazione, @AnalisiTipoCodice = @Analisi,
			@AdrCodice = @ClasseADR, @UnitaMisuraCodice = @UnitaMisura, @EsitoCodice = @Esito,
			@CausaleRespingimentoCodice = @EsitoCausaleRespingimento;

		DECLARE
			@idAutorizzazioneProduttoreDetentore CHAR(16), @idAutorizzazioneDestinatario CHAR(16),
			@idAutorizzazioneTrasportatore1 CHAR(16), @idAutorizzazioneIntermediario1 CHAR(16), @idAutorizzazioneIntermediario2 CHAR(16),
			@idStatoFisico CHAR(1), @idAttivitaRs CHAR(2), @idAnalisiTipo CHAR(1), @idAdr CHAR(2), @idUnitaMisura CHAR(2),
			@idEsito CHAR(1), @idCausaleRespingimento CHAR(1);
		SELECT TOP 1
			@idAutorizzazioneProduttoreDetentore = IdAutorizzazioneProduttoreDetentore,
			@idAutorizzazioneDestinatario = IdAutorizzazioneDestinatario,
			@idAutorizzazioneTrasportatore1 = IdAutorizzazioneTrasportatore1,
			@idAutorizzazioneIntermediario1 = IdAutorizzazioneIntermediario1,
			@idAutorizzazioneIntermediario2 = IdAutorizzazioneIntermediario2
		FROM #match;
		SELECT TOP 1
			@idStatoFisico = IdStatoFisico, @idAttivitaRs = IdAttivitaRs, @idAnalisiTipo = IdAnalisiTipo,
			@idAdr = IdAdr, @idUnitaMisura = IdUnitaMisura, @idEsito = IdEsito, @idCausaleRespingimento = IdCausaleRespingimento
		FROM #codici;

		-- Autorizzazioni non applicabili al ruolo dell'operazione: azzerate, stesso principio di
		-- uspRifiutiRegistrazioni_upd (righe "IF @isProduttore = 0 ... SET NULL")
		IF ISNULL(@isProduttore, 0) = 0 SET @idAutorizzazioneProduttoreDetentore = NULL;
		IF ISNULL(@isDestinatario, 0) = 0 SET @idAutorizzazioneDestinatario = NULL;
		IF ISNULL(@isTrasportatore, 0) = 0 SET @idAutorizzazioneTrasportatore1 = NULL;
		IF ISNULL(@isIntermediario, 0) = 0
		BEGIN
			SET @idAutorizzazioneIntermediario1 = NULL;
			SET @idAutorizzazioneIntermediario2 = NULL;
		END
		IF ISNULL(@isEsito, 0) = 0
		BEGIN
			SET @idEsito = NULL;
			SET @idCausaleRespingimento = NULL;
			SET @RespingimentoMotivo = NULL;
		END
		IF ISNULL(@isAttivitaRs, 0) = 0 SET @idAttivitaRs = NULL;

		-- Soggetti del formulario non abbinati (nessuna o più corrispondenze in anagrafica): restano vuoti e l'elenco
		-- va nella finestra "Da completare" della scheda, solo per i ruoli che la causale prevede: ruolo (in grassetto
		-- nella finestra) e testo "codice fiscale e autorizzazione – motivo"
		DECLARE @mancanti TABLE (Pos INT, Ruolo NVARCHAR(60), Testo NVARCHAR(400), Mancante BIT);
		-- Mancante = 1: soggetto da inserire in anagrafica; 0: più corrispondenze, solo da scegliere
		INSERT INTO @mancanti (Pos, Ruolo, Testo, Mancante)
		SELECT
			r.Pos,
			r.Ruolo,
			N'codice fiscale ' + r.CodiceFiscale + ISNULL(N', autorizzazione ' + r.Autorizzazione, N'') + N' – '
			+ IIF(r.Corrispondenze = 0, N'non è in anagrafica',
				CAST(r.Corrispondenze AS NVARCHAR(10)) + N' corrispondenze in anagrafica, sceglierne una'),
			CAST(IIF(r.Corrispondenze = 0, 1, 0) AS BIT)
		FROM
			#match m
			CROSS APPLY (
				VALUES
					(1, N'Produttore', @ProduttoreCodiceFiscale, @ProduttoreAutorizzazione, m.CorrispondenzeProduttore, ISNULL(@isProduttore, 0)),
					(2, N'Destinatario', @DestinatarioCodiceFiscale, @DestinatarioAutorizzazione, m.CorrispondenzeDestinatario, ISNULL(@isDestinatario, 0)),
					(3, N'Trasportatore', @TrasportatoreCodiceFiscale, @TrasportatoreAutorizzazioneAlbo, m.CorrispondenzeTrasportatore, ISNULL(@isTrasportatore, 0)),
					(4, N'Intermediario', @IntermediarioCodiceFiscale, @IntermediarioAutorizzazioneAlbo, m.CorrispondenzeIntermediario1, ISNULL(@isIntermediario, 0)),
					(5, N'Secondo intermediario', @Intermediario2CodiceFiscale, @Intermediario2AutorizzazioneAlbo, m.CorrispondenzeIntermediario2, ISNULL(@isIntermediario, 0))
			) r (Pos, Ruolo, CodiceFiscale, Autorizzazione, Corrispondenze, Previsto)
		WHERE
			r.Previsto = 1
			AND r.Corrispondenze IS NOT NULL;

		DECLARE @avvisi NVARCHAR(MAX) = (SELECT Ruolo, Testo, Mancante
		FROM @mancanti
		ORDER BY Pos
		FOR JSON PATH);

		-- ── Normalizzazione quantità/date con sentinella (stesso principio della legacy) ─────
		DECLARE @quantitaFinale DECIMAL(18, 3) = IIF(@Quantita >= 0, @Quantita, 0);
		DECLARE @quantitaVerificataFinale DECIMAL(18, 3) = IIF(@QuantitaDestino >= 0, @QuantitaDestino, NULL);

		-- Le date e ore del RENTRI arrivano dall'hub in UTC: si salvano in ora italiana (ufnDate_get_DaUtc), come
		-- fanno la 3.x e il modulo Importazione. La sentinella 2050-12-31 (nessun dato) si controlla prima
		DECLARE @dataOraInizioTrasportoFinale DATETIME2(0) = TRY_CAST(@DataOraInizioTrasporto AS DATETIME2(0));
		IF @dataOraInizioTrasportoFinale >= '20500101' SET @dataOraInizioTrasportoFinale = NULL;
		SET @dataOraInizioTrasportoFinale = dbo.ufnDate_get_DaUtc(@dataOraInizioTrasportoFinale);

		IF @DataOraFineTrasporto >= '20500101' SET @DataOraFineTrasporto = NULL;
		SET @DataOraFineTrasporto = dbo.ufnDate_get_DaUtc(@DataOraFineTrasporto);

		DECLARE @dataEmissioneFinale DATE = IIF(ISNULL(@DataEmissione, '19000101') < '20000101', CAST(GETDATE() AS DATE),
			CAST(dbo.ufnDate_get_DaUtc(@DataEmissione) AS DATE));

		DECLARE @analisiDataFinale DATE = CAST(dbo.ufnDate_get_DaUtc(TRY_CAST(@AnalisiData AS DATETIME2(0))) AS DATE);

		-- Data di registrazione proposta: sempre quella odierna (non le date del trasporto del FIR)
		DECLARE @registrazioneData DATE = CAST(GETDATE() AS DATE);

		CREATE TABLE #numero (Rtn INT);
		INSERT #numero EXEC dbo.uspRifiutiRegistrazioni_get_UltimoNumero @IdRegistro = @IdRegistro, @Data = @registrazioneData, @IdSessione = @IdSessione;
		DECLARE @registrazioneNumero INT = (SELECT TOP 1 Rtn + 1 FROM #numero);

		-- ── Creazione ─────────────────────────────────────────────────────────────────────
		DECLARE @idMovimento CHAR(16), @idRegistrazione CHAR(16), @idFormulario CHAR(16);

		EXEC dbo.uspId_get @IdSessione = @IdSessione, @NoLog = 1, @Id = @idMovimento OUTPUT;

		-- Produttore senza autorizzazioni: uspRifiutiAutorizzazioni_get_MatchImportazione (passo 3) restituisce
		-- l'Id della Sede, che va convertito nell'autorizzazione "Nessuna" della sede, creata se manca - stesso
		-- principio di uspRifiutiRegistrazioni_upd (la FK di tblRifiutiMovimentiProduttori non accetta una Sede)
		DECLARE @idSedeProduttoreNessuna CHAR(16) = NULL;
		IF EXISTS (SELECT 1 FROM dbo.tblSedi WHERE Id = @idAutorizzazioneProduttoreDetentore)
		BEGIN
			DECLARE @idSedeProduttore CHAR(16) = @idAutorizzazioneProduttoreDetentore;
			SET @idAutorizzazioneProduttoreDetentore = NULL;

			SELECT @idAutorizzazioneProduttoreDetentore = Id
			FROM dbo.tblRifiutiAutorizzazioni
			WHERE
				IdSede = @idSedeProduttore
				AND IdRuolo = 'P'
				AND Nessuna = 1
				AND Lock = 0;

			IF @idAutorizzazioneProduttoreDetentore IS NULL
			BEGIN
				SET @idSedeProduttoreNessuna = @idSedeProduttore;
				EXEC dbo.uspId_get @IdSessione = @IdSessione, @NoLog = 1, @Id = @idAutorizzazioneProduttoreDetentore OUTPUT;
			END
		END

		IF @ModalitaRitorno = 'R'
			EXEC dbo.uspId_get @IdSessione = @IdSessione, @Id = @idRegistrazione OUTPUT;
		ELSE
			EXEC dbo.uspId_get @IdSessione = @IdSessione, @Id = @idFormulario OUTPUT;

		BEGIN TRANSACTION;

			IF @idSedeProduttoreNessuna IS NOT NULL
				INSERT dbo.tblRifiutiAutorizzazioni
					(Id, IdSede, IdRuolo, DataInizio, DataFine, Nessuna, Disabilitata, Lock)
				VALUES
					(@idAutorizzazioneProduttoreDetentore, @idSedeProduttoreNessuna, 'P', '19000101', '20501231', 1, 0, 0);

			INSERT dbo.tblRifiutiMovimenti
				(Id, IdRegistro, IdOperazione, IdEer, EerDescrizione, IdStatoFisico, IdAttivita, IdUnitaMisura, IdProvenienza, Quantita, FormularioNumero, RentriFormularioStato, DataInizioTrasporto, Note)
			VALUES
				(@idMovimento, @IdRegistro, @IdOperazione, @Eer, @EerDescrizione, @idStatoFisico, @idAttivitaRs, @idUnitaMisura, @Provenienza, @quantitaFinale, @Numero, @Stato, @dataOraInizioTrasportoFinale, @Note);

			IF @idAutorizzazioneProduttoreDetentore IS NOT NULL
				INSERT dbo.tblRifiutiMovimentiProduttori (Id, IdAutorizzazione, Quantita, Pos)
				VALUES (@idMovimento, @idAutorizzazioneProduttoreDetentore, @quantitaFinale, 0);

			IF @idAutorizzazioneDestinatario IS NOT NULL
				INSERT dbo.tblRifiutiMovimentiDestinatari (Id, IdAutorizzazione, Pos)
				VALUES (@idMovimento, @idAutorizzazioneDestinatario, 0);

			-- Solo il trasporto su strada e' estratto dal FIR (conducente/targhe/percorso): se presente uno
			-- di questi dati si assume 'G' (terrestre), altrimenti si lascia decidere all'utente da Edit.
			DECLARE @isTrasportoStrada BIT = CAST(IIF(@TargaMotrice IS NOT NULL OR @ConducenteNome IS NOT NULL, 1, 0) AS BIT);
			IF @idAutorizzazioneTrasportatore1 IS NOT NULL
				INSERT dbo.tblRifiutiMovimentiTrasportatori (Id, IdAutorizzazione, IdTipo, Pos)
				VALUES (@idMovimento, @idAutorizzazioneTrasportatore1, IIF(@isTrasportoStrada = 1, 'G', NULL), 0);

			IF @idAutorizzazioneIntermediario1 IS NOT NULL
			BEGIN
				INSERT dbo.tblRifiutiMovimentiIntermediari (Id, IdAutorizzazione, Pos)
				VALUES (@idMovimento, @idAutorizzazioneIntermediario1, 0);

				IF @idAutorizzazioneIntermediario2 IS NOT NULL
					INSERT dbo.tblRifiutiMovimentiIntermediari (Id, IdAutorizzazione, Pos)
					VALUES (@idMovimento, @idAutorizzazioneIntermediario2, 1);
			END

			IF @ClassiPericolo IS NOT NULL
				INSERT dbo.tblRifiutiMovimentiClassiPericolo (Id, IdClasse)
				SELECT @idMovimento, c.Id
				FROM
					STRING_SPLIT(@ClassiPericolo, ';') v
					INNER JOIN dbo.tblRifiutiClassiPericolo c ON c.Codice = v.value;

			IF @ModalitaRitorno = 'R'
			BEGIN
				INSERT dbo.tblRifiutiRegistrazioni
					(Id, IdMovimento, Operazione, [Data], Numero, IdEsito, QuantitaVerificata, DataFineTrasporto, IdCausaleRespingimento, CausaleRespingimentoAltro, Lock)
				VALUES
					(@idRegistrazione, @idMovimento, @operazione, @registrazioneData, @registrazioneNumero, @idEsito, @quantitaVerificataFinale, @DataOraFineTrasporto, @idCausaleRespingimento, LEFT(@RespingimentoMotivo, 100), 2);

				SET @returnId = @idRegistrazione;
			END
			ELSE
			BEGIN
				INSERT dbo.tblRifiutiFormulari
					(Id, IdMovimento, IdAdr, IdAnalisiTipo, TrasportoAdr, DataEmissione, AnalisiData, AnalisiNumero, VerificatoInPartenza, NumeroOnu, AdrNote, ColliNumero, Lock)
				VALUES
					(@idFormulario, @idMovimento, @idAdr, @idAnalisiTipo, CAST(IIF(@ClasseADR IS NOT NULL, 1, 0) AS BIT), @dataEmissioneFinale, @analisiDataFinale, @AnalisiNumero, @QuantitaVerificataPartenza, @NumeroONU, @AdrNote, @Colli, 2);

				IF @isTrasportoStrada = 1
					INSERT dbo.tblRifiutiFormulariTrasportiTerresti (Id, TargaMotrice, TargaRimorchio, ConducenteNome, ConducenteCognome, Percorso)
					VALUES (@idFormulario, @TargaMotrice, @TargaRimorchio, @ConducenteNome, @ConducenteCognome, @Percorso);

				SET @returnId = @idFormulario;
			END

		COMMIT TRANSACTION;

	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
		THROW;
	END CATCH
	BRANCH_END:
	SET NOCOUNT, XACT_ABORT OFF;
	IF @returnValue < 0
	BEGIN
		SET @returnMessage = ISNULL(@returnMessage, 'Database exception');
		THROW 50001, @returnMessage, 1;
	END

	SELECT
		Id = @returnId,
		Avvisi = @avvisi;

END;
GO

-- ===== 3. uspRentriRegistrazioni_upd_Esito
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- Salvataggio dedicato per l'esito di conferimento letto da RENTRI ("RENTRI - Verifica esito",
-- Rifiuti/Registrazioni/Edit, solo Registrazioni aT/T*aT con IsEsito=1). I parametri
-- @Esito/@EsitoCausaleRespingimento/@RespingimentoMotivo/@QuantitaDestino/@DataOraFineTrasporto sono gli
-- stessi nomi/valori di RentriHubFormularioDigitaleDettaglioResponse (GET formulario-digitale/{app}/{id}/
-- {numero}), passati pari pari dal chiamante come per uspRifiutiMovimenti_ins_DaAcquisizioneFormulario. La
-- risoluzione Esito/CausaleRespingimento -> Id locale riusa uspRifiutiRegistrazioni_get_MatchCodiciImportazione
-- (stessa lookup gia' usata dall'acquisizione formulario digitale), mai un CASE hardcoded.
--
-- UPDATE mirato SOLO sulle colonne Esito, MAI tramite uspRifiutiRegistrazioni_upd: la clausola SET
-- dell'UPDATE sotto e' la garanzia strutturale che nessun'altra colonna venga toccata. Il blocco
-- RentriIdentificativo/RentriData e quello per ConservazioneSostitutiva restano ENTRAMBI validi e sono
-- replicati esplicitamente sotto (audit di tutti i GOTO BRANCH_END di uspRifiutiRegistrazioni_upd: gli
-- altri controlli lì presenti riguardano solo campi mai toccati da questo UPDATE - FormularioNumero,
-- RegistrazioneNumero/Data, EER/StatoFisico/UnitaMisura, Quantita - quindi non applicabili qui). Verificato
-- contro lo spec RENTRI (dati-registri v1.0, POST /operatore/{identificativo_registro}/movimenti): un
-- movimento gia' trasmesso al registro cronologico non e' mai modificabile, l'esito incluso - le
-- correzioni vanno fatte con una registrazione di Rettifica separata (funzione gia' esistente in
-- Rifiuti/Registrazioni), MAI con una modifica diretta dell'originale. Se invece la registrazione non e'
-- ancora stata inviata, l'aggiornamento diretto e' pienamente legittimo.
--
-- Normalizzazione Esito replicata identica a quella di uspRifiutiRegistrazioni_upd (righe 265-266, 357-377
-- alla data di questa modifica), limitata al solo ramo "esito presente" dato che qui @IdEsito non e' mai
-- '0' (garantito dal controllo su @idEsito IS NULL sotto): Accettato ('A') pulisce causale/quantita
-- respinta, Respinto ('R') forza quantita respinta = quantita registrata e azzera la verificata, Parziale
-- ('P') valorizza l'unita' di misura respinta di default se assente, il motivo testuale sopravvive solo se
-- la causale e' "Altro". QuantitaRespinta/IdUnitaMisuraQuantitaRespinta partono dal valore attuale (RENTRI
-- non li trasmette) e vengono normalizzati secondo le stesse regole di un salvataggio manuale via UI.
--
-- RentriFormularioDataPresaVisione viene valorizzata qui con GETDATE() dopo l'aggiornamento dei campi
-- Esito: e' l'unico punto dell'app che scrive questo campo.
CREATE OR ALTER PROCEDURE [dbo].[uspRentriRegistrazioni_upd_Esito]
	@Id CHAR(16) = NULL,
	@IdSessione CHAR(16) = NULL,
	@Esito VARCHAR(5) = NULL,
	@EsitoCausaleRespingimento VARCHAR(5) = NULL,
	@RespingimentoMotivo VARCHAR(500) = NULL,
	@QuantitaDestino DECIMAL(18, 3) = NULL,
	@DataOraFineTrasporto DATETIME2(0) = NULL -- UTC, come restituito dall'hub
AS
BEGIN
	SET NOCOUNT, XACT_ABORT ON;
	BEGIN TRY
		DECLARE @returnValue INT = 0;
		DECLARE @returnMessage NVARCHAR(200) = NULL;

		SET @Id = NULLIF(LTRIM(RTRIM(@Id)), '');
		SET @IdSessione = NULLIF(LTRIM(RTRIM(@IdSessione)), '');
		SET @Esito = NULLIF(LTRIM(RTRIM(@Esito)), '');
		SET @EsitoCausaleRespingimento = NULLIF(LTRIM(RTRIM(@EsitoCausaleRespingimento)), '');
		SET @RespingimentoMotivo = NULLIF(LTRIM(RTRIM(@RespingimentoMotivo)), '');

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

		-- Permesso + titolarità su @Id, PRIMA di leggere qualunque dato suo
		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'RRG',
			@Permesso = @permesso OUTPUT;

		IF 2 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		IF NOT EXISTS (
			SELECT 1
			FROM
				dbo.tblRifiutiRegistrazioni r
				INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
				INNER JOIN dbo.tblRifiutiRegistri g ON m.IdRegistro = g.Id
				INNER JOIN dbo.ufnSedi_get_SediInterneBySessione_List(@IdSessione) i ON g.IdSede = i.Id
			WHERE r.Id = @Id)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		-- Una registrazione portata/bloccata per la conservazione sostitutiva non può più essere
		-- modificata (stesso controllo di uspRifiutiRegistrazioni_upd)
		DECLARE @conservazioneSostitutiva BIT, @rentriIdentificativo VARCHAR(20), @rentriData DATETIME2(0);
		SELECT
			@conservazioneSostitutiva = ConservazioneSostitutiva,
			@rentriIdentificativo = RentriIdentificativo,
			@rentriData = RentriData
		FROM dbo.tblRifiutiRegistrazioni
		WHERE Id = @Id;

		IF ISNULL(@conservazioneSostitutiva, 0) = 1
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La registrazione è bloccata per la conservazione sostitutiva: non può più essere modificata';
			GOTO BRANCH_END;
		END

		-- Il registro cronologico RENTRI non ammette modifiche a un movimento gia' trasmesso (spec
		-- dati-registri v1.0, POST /operatore/{identificativo_registro}/movimenti - le correzioni ad un
		-- movimento gia' inviato, incluso l'esito, richiedono una registrazione di Rettifica separata, non
		-- una modifica diretta). Se la registrazione non e' ancora stata inviata, l'aggiornamento diretto
		-- e' invece pienamente legittimo (nessun movimento immutabile in gioco).
		IF @rentriIdentificativo IS NOT NULL OR @rentriData IS NOT NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La registrazione risulta già trasmessa al RENTRI, è pertanto necessario inserire una nuova registrazione di rettifica';
			GOTO BRANCH_END;
		END

		IF NOT EXISTS (
			SELECT 1
			FROM
				dbo.tblRifiutiRegistrazioni r
				INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
				INNER JOIN dbo.tblRifiutiOperazioni o ON m.IdOperazione = o.Id
			WHERE
				r.Id = @Id
				AND o.IsEsito = 1
		)
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'La registrazione non prevede un esito di conferimento';
			GOTO BRANCH_END;
		END

		-- Lookup Esito/CausaleRespingimento -> Id locale, stessa SP gia' usata dall'acquisizione da
		-- formulario digitale (nessun CASE hardcoded qui)
		CREATE TABLE #codici (
			IdStatoFisico CHAR(1) NULL,
			IdAttivitaRs CHAR(2) NULL,
			IdAnalisiTipo CHAR(1) NULL,
			IdAdr CHAR(2) NULL,
			IdUnitaMisura CHAR(2) NULL,
			IdEsito CHAR(1) NULL,
			IdCausaleRespingimento CHAR(1) NULL
		);
		INSERT #codici
		EXEC dbo.uspRifiutiRegistrazioni_get_MatchCodiciImportazione
			@EsitoCodice = @Esito,
			@CausaleRespingimentoCodice = @EsitoCausaleRespingimento;

		DECLARE @idEsito CHAR(1), @idCausaleRespingimento CHAR(1);
		SELECT TOP 1 @idEsito = IdEsito, @idCausaleRespingimento = IdCausaleRespingimento
		FROM #codici;

		IF @idEsito IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Esito RENTRI non riconosciuto: ' + ISNULL(@Esito, '(vuoto)');
			GOTO BRANCH_END;
		END

		-- data_ora_arrivo del RENTRI arriva dall'hub in UTC: si salva in ora italiana (ufnDate_get_DaUtc), come
		-- nell'acquisizione da formulario digitale. La sentinella 2050-12-31 (nessun dato) si controlla prima
		DECLARE @dataOraFineTrasportoFinale DATETIME2(0) = @DataOraFineTrasporto;
		IF @dataOraFineTrasportoFinale >= '20500101' SET @dataOraFineTrasportoFinale = NULL;
		SET @dataOraFineTrasportoFinale = dbo.ufnDate_get_DaUtc(@dataOraFineTrasportoFinale);

		DECLARE @respingimentoMotivoFinale VARCHAR(100) = LEFT(@RespingimentoMotivo, 100);

		DECLARE @idMovimento CHAR(16), @quantita DECIMAL(18, 2), @idUnitaMisura CHAR(2),
			@quantitaRespinta DECIMAL(18, 2), @idUnitaMisuraQuantitaRespinta CHAR(2);

		SELECT
			@idMovimento = m.Id,
			@quantita = m.Quantita,
			@idUnitaMisura = m.IdUnitaMisura,
			@quantitaRespinta = r.QuantitaRespinta,
			@idUnitaMisuraQuantitaRespinta = r.IdUnitaMisuraQuantitaRespinta
		FROM
			dbo.tblRifiutiRegistrazioni r
			INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
		WHERE r.Id = @Id;

		-- Stessa regola di uspRifiutiRegistrazioni_upd: una quantita' verificata identica a quella
		-- registrata equivale a "non specificata"
		DECLARE @quantitaVerificataFinale DECIMAL(18, 2) = @QuantitaDestino;
		IF @quantitaVerificataFinale = @quantita SET @quantitaVerificataFinale = NULL;

		IF @idEsito = 'A'
		BEGIN
			SET @idCausaleRespingimento = NULL;
			SET @respingimentoMotivoFinale = NULL;
			SET @idUnitaMisuraQuantitaRespinta = NULL;
			SET @quantitaRespinta = NULL;
		END
		IF @idEsito = 'R'
		BEGIN
			SET @quantitaRespinta = @quantita;
			SET @idUnitaMisuraQuantitaRespinta = @idUnitaMisura;
			SET @quantitaVerificataFinale = NULL;
		END
		IF @idEsito = 'P'
			SET @idUnitaMisuraQuantitaRespinta = ISNULL(@idUnitaMisuraQuantitaRespinta, 'KG');
		IF ISNULL(@idCausaleRespingimento, '') <> 'A'
			SET @respingimentoMotivoFinale = NULL;

		UPDATE dbo.tblRifiutiRegistrazioni
		SET
			IdEsito = @idEsito,
			IdCausaleRespingimento = @idCausaleRespingimento,
			CausaleRespingimentoAltro = @respingimentoMotivoFinale,
			QuantitaVerificata = @quantitaVerificataFinale,
			IdUnitaMisuraQuantitaRespinta = @idUnitaMisuraQuantitaRespinta,
			QuantitaRespinta = @quantitaRespinta,
			DataFineTrasporto = @dataOraFineTrasportoFinale
		WHERE Id = @Id;

		IF @@ROWCOUNT = 0
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Registrazione non trovata';
			GOTO BRANCH_END;
		END

		-- Unico punto dell'app che scrive questo campo
		UPDATE dbo.tblRifiutiMovimenti
		SET RentriFormularioDataPresaVisione = GETDATE()
		WHERE Id = @idMovimento;

		SELECT @returnValue AS ReturnValue;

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

SELECT
	Oggetto = o.name,
	Modificato = o.modify_date,
	QuotedIdentifier = OBJECTPROPERTY(o.object_id, 'ExecIsQuotedIdentOn')
FROM sys.objects o
WHERE o.name IN (N'ufnDate_get_DaUtc', N'uspRifiutiMovimenti_ins_DaAcquisizioneFormulario', N'uspRentriRegistrazioni_upd_Esito');

SELECT ProvaFunzione = dbo.ufnDate_get_DaUtc('2026-12-02 10:00');
GO