SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Ruoli dell'azienda in un documento di movimento (tblDiwassMovimenti.Ruoli: N notificatore, P produttore,
-- D destinatario, I impianto, T trasportatore) in parole, nell'ordine del documento
CREATE OR ALTER FUNCTION [dbo].[ufnDiwassMovimenti_get_RuoliDescrizione] (
	@Ruoli VARCHAR(10))
RETURNS NVARCHAR(100)
AS
BEGIN
	DECLARE @testo NVARCHAR(100) = STUFF(
		IIF(@Ruoli LIKE '%N%', N', notificatore', N'')
		+ IIF(@Ruoli LIKE '%P%', N', produttore', N'')
		+ IIF(@Ruoli LIKE '%D%', N', destinatario', N'')
		+ IIF(@Ruoli LIKE '%I%', N', impianto', N'')
		+ IIF(@Ruoli LIKE '%T%', N', trasportatore', N''), 1, 2, N'');

	RETURN UPPER(LEFT(@testo, 1)) + SUBSTRING(@testo, 2, 100);
END;
GO
