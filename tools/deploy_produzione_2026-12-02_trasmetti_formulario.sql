/*
	Deploy produzione - 2026-12-02 - Rifiuti > Registrazioni > Azioni > RENTRI - Trasmetti formulario

	Solo 4_0_ecomatico (DB comune a 40-demo e produzione). Una sola stored procedure, CREATE OR ALTER, rieseguibile.
	Da eseguire da SSMS sul database 4_0_ecomatico. Hub e codice dell'app invariati.

	1. uspRentriFormulari_get_TrasmissioneMassiva_List: parte dalle registrazioni del registro e non piu' dai soli
	   formulari, cosi' trasmettono anche il destinatario (carico da terzi acquisito dal formulario digitale) e il
	   trasportatore che acquisisce il formulario come registrazione. Regola F5.5 di rentri-formulari.md.

	In fondo la verifica: data di modifica e QUOTED_IDENTIFIER.
*/

-- ===== 1. uspRentriFormulari_get_TrasmissioneMassiva_List
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- Elenco dei formulari digitali RENTRI trasmissibili in blocco (Rifiuti/Registrazioni/Index, azione
-- "RENTRI - Trasmetti formulario"): solo rifiuti pericolosi (tblRifiutiEer.Pericoloso = 1), già
-- Accettato/RespintoAccettatoParzialmente su RENTRI (stessi 2 stati di Constants.Rentri.FormularioStatiOk
-- lato C#) e non ancora trasmessi (RentriFormularioDataTrasmissione IS NULL, valorizzata dall'hub via
-- uspFormulariDigitali_upd_DataTrasmissione @App='40' dopo ogni trasmissione riuscita - lo stato da solo
-- non basta a escludere i già trasmessi, resta Accettato/RespintoAccettatoParzialmente anche dopo), filtrati
-- per intervallo di numero di registrazione nell'anno indicato. Riusata sia per il conteggio (COUNT sul
-- risultato) sia per l'invio (loop lato C# su Id/FormularioNumero).
--
-- Parte dalle registrazioni del registro, non dai formulari (F5.5 di rentri-formulari.md): la trasmissione
-- è un obbligo di produttore, trasportatore e destinatario, e il destinatario (carico da terzi acquisito dal
-- FIR) o il trasportatore che acquisisce il FIR come registrazione non hanno un formulario proprio. Numero del
-- FIR, stato e data di trasmissione sono sul movimento. Id restituito: il formulario quando c'è, altrimenti
-- il movimento, come per gli altri aggiornamenti dell'hub (F1.3: uspFormulariDigitali_upd_Stato e
-- _upd_DataTrasmissione risolvono l'Id del movimento quando non trovano un formulario). Escluse le
-- registrazioni di rettifica, che non sono un movimento reale (R6.4).
-- exec dbo.uspRentriFormulari_get_TrasmissioneMassiva_List @IdSessione='...', @DalNumero=1, @AlNumero=999, @Anno=2026
CREATE OR ALTER PROCEDURE [dbo].[uspRentriFormulari_get_TrasmissioneMassiva_List]
	@IdSessione CHAR(16) = NULL,
	@DalNumero INT = NULL,
	@AlNumero INT = NULL,
	@Anno INT = NULL
AS
BEGIN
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

		IF @DalNumero IS NULL OR @AlNumero IS NULL OR @Anno IS NULL
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Indicare l''intervallo di numero e l''anno';
			GOTO BRANCH_END;
		END

		DECLARE @permesso TINYINT;
		EXEC dbo.uspSessione_get_FunzionePermesso
			@Id = @IdSessione,
			@IdFunzione = 'RFR',
			@Permesso = @permesso OUTPUT;

		IF 1 > @permesso
		BEGIN
			SET @returnValue = -1;
			SET @returnMessage = 'Non si dispone dei diritti necessari';
			GOTO BRANCH_END;
		END

		SELECT
			Id = ISNULL(f.Id, m.Id),
			m.IdRegistro,
			FormularioNumero = m.FormularioNumero
		FROM
			dbo.tblRifiutiRegistrazioni r
			INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
			INNER JOIN dbo.tblRifiutiRegistri g ON m.IdRegistro = g.Id
			INNER JOIN dbo.tblSessioni e ON g.Id = e.IdRegistro
			INNER JOIN dbo.tblRifiutiEer c ON m.IdEer = c.Id
			LEFT JOIN dbo.tblRifiutiFormulari f ON m.Id = f.IdMovimento AND f.Lock < 2
		WHERE
			e.Id = @IdSessione
			AND r.Lock < 2
			AND c.Pericoloso = 1
			AND m.FormularioNumero IS NOT NULL
			AND m.RentriFormularioStato IN ('Accettato', 'RespintoAccettatoParzialmente')
			AND m.RentriFormularioDataTrasmissione IS NULL
			AND r.Numero BETWEEN @DalNumero AND @AlNumero
			AND YEAR(r.[Data]) = @Anno
			AND NOT EXISTS (
				SELECT 1
				FROM dbo.tblRentriRegistrazioniRettifiche x
				WHERE x.IdRettifica = r.Id
			)
		ORDER BY r.Numero;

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
END
GO

SELECT
	Procedura = o.name,
	Modificata = o.modify_date,
	QuotedIdentifier = OBJECTPROPERTY(o.object_id, 'ExecIsQuotedIdentOn')
FROM sys.objects o
WHERE o.name = N'uspRentriFormulari_get_TrasmissioneMassiva_List';
GO