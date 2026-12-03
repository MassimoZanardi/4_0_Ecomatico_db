SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Stato di un documento di movimento (Allegato I-B) o di una notifica DIWASS in italiano. @Tipo: M = movimento,
-- N = notifica. Uno stato sconosciuto resta com'è
CREATE OR ALTER FUNCTION [dbo].[ufnDiwassMovimenti_get_StatoDescrizione] (
	@Tipo CHAR(1),
	@Stato VARCHAR(20))
RETURNS VARCHAR(50)
WITH SCHEMABINDING
AS
BEGIN
	RETURN CASE
		WHEN @Tipo = 'N' THEN CASE @Stato
			WHEN 'DRAFT' THEN 'Bozza'
			WHEN 'SUBMITTED' THEN 'Presentata'
			WHEN 'SATISFIED' THEN 'Completa'
			WHEN 'CONSENT' THEN 'Autorizzata'
			WHEN 'INVALID' THEN 'Non valida'
			WHEN 'WITHDRAWN' THEN 'Ritirata'
			WHEN 'OBJECTED' THEN 'Respinta'
			WHEN 'CANCELLED' THEN 'Annullata'
			ELSE @Stato
		END
		ELSE CASE @Stato
			WHEN 'DRAFT' THEN 'Bozza'
			WHEN 'ANNOUNCED' THEN 'Annunciato'
			WHEN 'SUBMITTED' THEN 'Presentato'
			WHEN 'MOVING' THEN 'In viaggio'
			WHEN 'RECEIVED' THEN 'Ricevuto'
			WHEN 'ACCEPTED' THEN 'Accettato'
			WHEN 'REJECTED' THEN 'Respinto'
			WHEN 'COMPLETED' THEN 'Completato'
			WHEN 'CANCELLED' THEN 'Annullato'
			WHEN 'TAKE_BACK' THEN 'Ripresa'
			ELSE @Stato
		END
	END;
END;
GO
