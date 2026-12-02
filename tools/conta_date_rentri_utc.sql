/*
	Conteggio delle registrazioni con date lette dal RENTRI salvate in UTC (un'ora indietro d'inverno, due d'estate),
	prima della correzione del 2026-12-02 (bundle deploy_produzione_2026-12-02b_date_rentri_ora_italiana.sql).
	SOLA LETTURA: nessun dato viene modificato. Da eseguire su 4_0_ecomatico.

	Due casi (Ecomatico non salva un segno "data presa dal RENTRI": la registrazione si riconosce da cosa le e' successo):
	A. Esito da "RENTRI - Verifica esito": presa visione valorizzata, data di fine trasporto presente, registrazione non
	   ancora inviata al momento della presa visione (se era gia' inviata l'esito non viene salvato).
	B. Acquisita con "RENTRI - Acquisisci da formulario digitale" come registrazione: formulario digitale con stato
	   RENTRI ma senza scheda del formulario (carico da terzi del destinatario, trasporto). Date: inizio e fine trasporto.
	Limite: una data poi corretta a mano dall'utente compare comunque.

	Impostare @Correzione al momento in cui il bundle e' stato eseguito in produzione.
*/
SET NOCOUNT ON;

DECLARE @Correzione DATETIME2(0) = '2026-12-02 16:00';

WITH casi AS (
	SELECT
		Caso = 'A. Esito da Verifica esito',
		r.Id, m.IdRegistro, r.Numero, r.[Data], m.FormularioNumero,
		m.DataInizioTrasporto, r.DataFineTrasporto,
		IsInviata = IIF(r.RentriIdentificativo IS NOT NULL, 1, 0),
		IsConservata = ISNULL(CAST(r.ConservazioneSostitutiva AS INT), 0)
	FROM
		dbo.tblRifiutiRegistrazioni r
		INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
	WHERE
		r.Lock < 2
		AND m.RentriFormularioDataPresaVisione IS NOT NULL
		AND m.RentriFormularioDataPresaVisione < @Correzione
		AND r.DataFineTrasporto IS NOT NULL
		AND (r.RentriData IS NULL OR r.RentriData > m.RentriFormularioDataPresaVisione)

	UNION ALL

	SELECT
		Caso = 'B. Acquisita da formulario digitale',
		r.Id, m.IdRegistro, r.Numero, r.[Data], m.FormularioNumero,
		m.DataInizioTrasporto, r.DataFineTrasporto,
		IsInviata = IIF(r.RentriIdentificativo IS NOT NULL, 1, 0),
		IsConservata = ISNULL(CAST(r.ConservazioneSostitutiva AS INT), 0)
	FROM
		dbo.tblRifiutiRegistrazioni r
		INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
	WHERE
		r.Lock < 2
		AND r.[Data] < CAST(@Correzione AS DATE)
		AND m.RentriFormularioStato IS NOT NULL
		AND m.DataInizioTrasporto IS NOT NULL
		AND NOT EXISTS (SELECT 1 FROM dbo.tblRifiutiFormulari f WHERE f.IdMovimento = m.Id AND f.Lock < 2)
		AND NOT EXISTS (SELECT 1 FROM dbo.tblRentriRegistrazioniRettifiche x WHERE x.IdRettifica = r.Id)
)

-- 1. Riepilogo
SELECT
	Caso,
	Registrazioni = COUNT(*),
	GiaInviate = SUM(IsInviata),
	NonInviate = SUM(1 - IsInviata),
	InConservazione = SUM(IsConservata),
	Registri = COUNT(DISTINCT IdRegistro),
	DallaData = MIN([Data]),
	AllaData = MAX([Data])
FROM casi
GROUP BY Caso
ORDER BY Caso;

-- 2. Per registro e azienda
WITH casi AS (
	SELECT r.Id, m.IdRegistro, IsInviata = IIF(r.RentriIdentificativo IS NOT NULL, 1, 0), Caso = 'A'
	FROM dbo.tblRifiutiRegistrazioni r
		INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
	WHERE r.Lock < 2
		AND m.RentriFormularioDataPresaVisione IS NOT NULL
		AND m.RentriFormularioDataPresaVisione < @Correzione
		AND r.DataFineTrasporto IS NOT NULL
		AND (r.RentriData IS NULL OR r.RentriData > m.RentriFormularioDataPresaVisione)
	UNION ALL
	SELECT r.Id, m.IdRegistro, IIF(r.RentriIdentificativo IS NOT NULL, 1, 0), 'B'
	FROM dbo.tblRifiutiRegistrazioni r
		INNER JOIN dbo.tblRifiutiMovimenti m ON r.IdMovimento = m.Id
	WHERE r.Lock < 2
		AND r.[Data] < CAST(@Correzione AS DATE)
		AND m.RentriFormularioStato IS NOT NULL
		AND m.DataInizioTrasporto IS NOT NULL
		AND NOT EXISTS (SELECT 1 FROM dbo.tblRifiutiFormulari f WHERE f.IdMovimento = m.Id AND f.Lock < 2)
		AND NOT EXISTS (SELECT 1 FROM dbo.tblRentriRegistrazioniRettifiche x WHERE x.IdRettifica = r.Id)
)
SELECT
	Azienda = s.NomeCompleto,
	Registro = g.Nome,
	CasoA = SUM(IIF(c.Caso = 'A', 1, 0)),
	CasoB = SUM(IIF(c.Caso = 'B', 1, 0)),
	GiaInviate = SUM(c.IsInviata)
FROM casi c
	INNER JOIN dbo.tblRifiutiRegistri g ON c.IdRegistro = g.Id
	INNER JOIN dbo.tblSedi s ON g.IdSede = s.Id
GROUP BY s.NomeCompleto, g.Nome
ORDER BY COUNT(*) DESC;
