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
