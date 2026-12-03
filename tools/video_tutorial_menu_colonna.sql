SET NOCOUNT ON;

-- Video tutorial "Primi passi" (2026-12-03).
-- 1. tblUtenti.VideoTutorialNascosto: 1 = l'utente ha chiuso la finestra di benvenuto con "Non mostrare più" o ha
--    scelto "Guarda i video"; NULL/0 = la finestra compare al prossimo accesso (uspUtenti_get_VideoTutorial).
-- 2. Voce di menu Home > Video tutorial (/home/video-tutorial): funzione VTU del modulo Base (BAS), quindi visibile a
--    tutti gli utenti senza permessi da assegnare (ufnFunzioni_get_ByUtente_List, ramo utenti standard).
-- Da installare prima delle SP uspUtenti_get_VideoTutorial e uspUtenti_upd_VideoTutorial. Si può rilanciare.
-- Eseguito su dev il 2026-12-03. NON ancora eseguito in produzione.

IF COL_LENGTH('dbo.tblUtenti', 'VideoTutorialNascosto') IS NULL
	ALTER TABLE dbo.tblUtenti ADD VideoTutorialNascosto BIT NULL;
GO

IF NOT EXISTS (SELECT 1 FROM dbo.tblFunzioni WHERE Id = 'VTU')
	INSERT INTO dbo.tblFunzioni (Id, Nome, [Master], [Admin], Attiva) VALUES ('VTU', 'Video tutorial', 0, 0, 1);

IF NOT EXISTS (SELECT 1 FROM dbo.tblModuliFunzioni WHERE Id = 'BAS' AND IdFunzione = 'VTU')
	INSERT INTO dbo.tblModuliFunzioni (Id, IdFunzione) VALUES ('BAS', 'VTU');

IF NOT EXISTS (SELECT 1 FROM dbo.tblPagine WHERE Id = 'VTU')
	INSERT INTO dbo.tblPagine (Id, IdFunzione, Nome, Url, Note) VALUES ('VTU', 'VTU', 'Video tutorial', 'video-tutorial', NULL);

-- Posizione: sotto Home, dopo Avvisi (AA1, Pos 0)
IF NOT EXISTS (SELECT 1 FROM dbo.tblMenu WHERE Id = 'AA2')
	INSERT INTO dbo.tblMenu (Id, IdParent, IdArea, IdPagina, Pos) VALUES ('AA2', 'AA0', NULL, 'VTU', 1);

SELECT m.Id, m.Pos, p.Nome, p.Url, p.IdFunzione
FROM
	dbo.tblMenu m
	INNER JOIN dbo.tblPagine p ON m.IdPagina = p.Id
WHERE m.IdParent = 'AA0'
ORDER BY m.Pos;
GO
