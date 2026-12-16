/*
Deploy produzione - Testo unico IVA (D.Lgs. 19 gennaio 2026, n. 10), in applicazione dal 1° gennaio 2027

Solo dati, nessuna SP. Rieseguibile. Da eseguire da SSMS (o sqlcmd -f 65001 -I -b) sul database 4_0_ecomatico, entro
il 31/12/2026 (prima il nome nuovo dell'aliquota sbaglia solo l'etichetta, non le fatture).

1. Aliquota di sistema "Esente" (Id fisso 54de2336ccc94971, natura N4, art. 10 D.P.R. 633/1972): resta alle fatture
   fino al 2026 e si rinomina "Esente (fino al 2026)"; si aggiunge l'aliquota di sistema "Esente (dal 2027)" (Id fisso
   f9ef081059ba400a, registrato anche in tblId, senza codice per non urtare i codici delle aziende) con il riferimento
   "Operazione esente art. 37 D.Lgs. 10/2026". Le fatture restano legate all'aliquota usata, quindi il file XML e la
   stampa delle fatture del 2026 riportano ancora il riferimento in vigore alla loro data (stessa regola chiesta ai
   clienti per le loro aliquote, FAQ della guida Aliquote IVA).
   Nota: la corrispondenza art. 10 -> art. 37 viene da fonti secondarie concordi, non da una tabella ufficiale.
2. Regimi fiscali (tblFattureRegimiFiscali): descrizioni allineate allo schema FatturaPA 1.2.4 dell'Agenzia delle
   Entrate (specifiche 1.10, utilizzabili dall'11/01/2027), nuovi RF20 e RF21. Nel file XML va solo il codice: le
   descrizioni compaiono nella select di Fatturazione > Dati fiscali.
In fondo la verifica.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

-- ===== 1. Aliquote di sistema
IF EXISTS (
	SELECT 1
	FROM dbo.tblId i
	WHERE
		i.Id = 'f9ef081059ba400a'
		AND NOT EXISTS (SELECT 1 FROM dbo.tblAliquoteIva a WHERE a.Id = i.Id)
)
	THROW 50001, 'L''Id f9ef081059ba400a è già assegnato a un''altra entità: scegliere un altro Id per la nuova aliquota', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.tblAliquoteIva WHERE Id = '54de2336ccc94971' AND IdSede IS NULL)
	THROW 50001, 'Aliquota di sistema Esente (54de2336ccc94971) non trovata', 1;

BEGIN TRANSACTION;

	UPDATE dbo.tblAliquoteIva
	SET Nome = 'Esente (fino al 2026)'
	WHERE
		Id = '54de2336ccc94971'
		AND Nome = 'Esente';

	INSERT INTO dbo.tblId (Id)
	SELECT 'f9ef081059ba400a'
	WHERE NOT EXISTS (SELECT 1 FROM dbo.tblId WHERE Id = 'f9ef081059ba400a');

	INSERT INTO dbo.tblAliquoteIva (Id, IdSede, IdTipo, IdNatura, Nome, Codice, Valore, Lock, RiferimentoNormativo)
	SELECT 'f9ef081059ba400a', NULL, 'ES', 'N4', 'Esente (dal 2027)', NULL, 0.00, 0, 'Operazione esente art. 37 D.Lgs. 10/2026'
	WHERE NOT EXISTS (SELECT 1 FROM dbo.tblAliquoteIva WHERE Id = 'f9ef081059ba400a');

COMMIT TRANSACTION;
GO

-- ===== 2. Regimi fiscali (testi dello schema Schema_VFPR12_v1.2.4 del 24/11/2026)
BEGIN TRANSACTION;

	DECLARE @regimi TABLE (
		Id CHAR(4) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY,
		Nome VARCHAR(200) COLLATE DATABASE_DEFAULT NOT NULL
	);
	INSERT INTO @regimi (Id, Nome)
	VALUES
		('RF01', 'Regime ordinario'),
		('RF02', 'Regime dei contribuenti minimi (art. 1, c. 96-117, L. 244/2007)'),
		('RF04', 'Produttori agricoli; attività agricole connesse (artt. 133 e 135 del D.Lgs. 10/2026)'),
		('RF05', 'Vendita tabacchi (art. 139, comma 1, lett. a), del D.Lgs. 10/2026)'),
		('RF06', 'Commercio fiammiferi'),
		('RF07', 'Editoria (art. 139, comma 1, lett. b), del D.Lgs. 10/2026)'),
		('RF08', 'Telefonia/telecomunicazioni (art. 139, comma 1, lett. c), del D.Lgs. 10/2026)'),
		('RF09', 'Rivendita documenti di viaggio e sosta (art. 139, comma 1, lett. d), del D.Lgs. 10/2026)'),
		('RF10', 'Intrattenimenti, giochi e altre attività (art. 139, comma 6, del D.Lgs. 10/2026)'),
		('RF11', 'Agenzie di viaggio e turismo (art. 141 del D.Lgs. 10/2026)'),
		('RF12', 'Agriturismo (art. 5, c. 2, L. 413/1991)'),
		('RF13', 'Vendite a domicilio (art. 39, c. 6, D.Lgs. 33/2025)'),
		('RF14', 'Rivendita beni usati, arte e antiquariato (artt. 143 e 147 del D.Lgs. 10/2026)'),
		('RF15', 'Agenzie di vendite all''asta beni usati (art. 148 del D.Lgs. 10/2026)'),
		('RF16', 'IVA per cassa P.A. (art. 24, comma 5, del D.Lgs. 10/2026)'),
		('RF17', 'IVA per cassa (art. 132 del D.Lgs. 10/2026)'),
		('RF18', 'Altro'),
		('RF19', 'Regime forfetario (artt. 232-243, D.Lgs. 117/2026)'),
		('RF20', 'Regime transfrontaliero di franchigia IVA (Direttiva UE 2020/285)'),
		('RF21', 'Regime forfetario di cui all''art. 86 del Decreto Legislativo n. 117 del 3 luglio 2017');

	UPDATE r
	SET Nome = n.Nome
	FROM dbo.tblFattureRegimiFiscali r
	INNER JOIN @regimi n ON n.Id = r.Id
	WHERE ISNULL(r.Nome, '') <> n.Nome;

	INSERT INTO dbo.tblFattureRegimiFiscali (Id, Nome)
	SELECT n.Id, n.Nome
	FROM @regimi n
	WHERE NOT EXISTS (SELECT 1 FROM dbo.tblFattureRegimiFiscali r WHERE r.Id = n.Id);

COMMIT TRANSACTION;
GO

-- ===== Verifica: 2 aliquote Esente di sistema (la nuova in tblId), 20 regimi fiscali da RF01 a RF21 (RF03 non esiste)
SELECT a.Id, a.Nome, a.IdNatura, a.Codice, a.RiferimentoNormativo, InTblId = IIF(i.Id IS NULL, 0, 1)
FROM dbo.tblAliquoteIva a
	LEFT JOIN dbo.tblId i ON i.Id = a.Id
WHERE
	a.IdSede IS NULL
	AND a.IdNatura IS NOT NULL
ORDER BY a.Nome;
SELECT Id, Nome FROM dbo.tblFattureRegimiFiscali ORDER BY Id;
GO
