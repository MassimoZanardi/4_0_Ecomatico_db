SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- Diwass > Documenti di movimento: ricerca comune all'elenco (uspDiwassMovimenti_get_List) e all'esportazione
-- (uspDiwassMovimenti_get_Esportazione), che controllano il permesso e danno l'azienda del contesto. Per ogni
-- documento: dati della notifica, ruoli dell'azienda, avanzamento (presa in carico, ricezioni, recupero o smaltimento
-- completato) e registrazione collegata. @Stato: stato DIWASS del movimento; @Ruolo: uno dei ruoli dell'azienda
-- (N, P, D, I, T); @SenzaRegistrazione = 1: solo i documenti che l'azienda registra e non ancora registrati
-- (docs/regole/diwass.md D9)
CREATE OR ALTER FUNCTION [dbo].[ufnDiwassMovimenti_get_Elenco] (
	@IdAzienda CHAR(16),
	@Search VARCHAR(50),
	@Stato VARCHAR(20),
	@Ruolo CHAR(1),
	@SenzaRegistrazione BIT)
RETURNS TABLE
AS
RETURN
SELECT
	m.Id,
	m.Numero,
	NumeroNotifica = n.Numero,
	m.Stato,
	StatoNome = dbo.ufnDiwassMovimenti_get_StatoDescrizione('M', m.Stato),
	m.NumeroProgressivo,
	n.NumeroSpedizioni,
	m.DataInizio,
	m.Ruoli,
	RuoliNome = dbo.ufnDiwassMovimenti_get_RuoliDescrizione(m.Ruoli),
	n.TipoDestinazione,
	n.Operazioni,
	EerNome = e.Nome,
	n.Descrizione,
	NotificatoreNome = ISNULL(sn.NomeCompleto, xn.Nome),
	ImpiantoNome = ISNULL(si.NomeCompleto, xi.Nome),
	PaeseSpedizione = ns.Nome,
	PaeseDestinazione = nd.Nome,
	m.Quantita,
	m.UnitaQuantita,
	v.Trasportatori,
	v.PreseInCarico,
	v.PresaInCaricoData,
	v.RicezioneDestinatarioData,
	v.RicezioneImpiantoData,
	v.CompletamentoData,
	IdRegistrazione = r.Id,
	RegistrazioneNumero = r.Numero,
	RegistrazioneData = r.[Data],
	-- Documento che l'azienda registra: trasportatore, impianto, produttore o notificatore, non annullato
	Registrabile = CAST(IIF(ISNULL(m.Stato, '') <> 'CANCELLED' AND ISNULL(m.Ruoli, '') LIKE '%[TINP]%', 1, 0) AS BIT)
FROM
	dbo.tblDiwassMovimenti m
	INNER JOIN dbo.tblDiwassNotifiche n ON m.IdNotifica = n.Id
	LEFT JOIN dbo.tblRifiutiEer e ON n.IdEer = e.Id
	LEFT JOIN dbo.tblDiwassNotificheSoggetti xn ON n.Id = xn.Id AND xn.Ruolo = 'N' AND xn.Pos = 1
	LEFT JOIN dbo.tblSedi sn ON xn.IdSede = sn.Id
	LEFT JOIN dbo.tblDiwassNotificheSoggetti xi ON n.Id = xi.Id AND xi.Ruolo = 'I' AND xi.Pos = 1
	LEFT JOIN dbo.tblSedi si ON xi.IdSede = si.Id
	LEFT JOIN dbo.tblNazioni ns ON n.IdNazioneSpedizione = ns.Id
	LEFT JOIN dbo.tblNazioni nd ON n.IdNazioneDestinazione = nd.Id
	-- Registrazione collegata, solo se attiva
	LEFT JOIN dbo.tblRifiutiRegistrazioni r ON m.IdRegistrazione = r.Id AND r.Lock < 2
	OUTER APPLY (
		SELECT
			-- Trasportatori del movimento o, se non li indica, della notifica
			Trasportatori = ISNULL(NULLIF(( SELECT COUNT(*)
			FROM dbo.tblDiwassMovimentiTrasportatori t
			WHERE t.Id = m.Id), 0), ( SELECT COUNT(*)
			FROM dbo.tblDiwassNotificheSoggetti t
			WHERE
				t.Id = n.Id
				AND t.Ruolo = 'T'
			)),
			PreseInCarico = ( SELECT COUNT(*)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'T'
			),
			PresaInCaricoData = ( SELECT MIN(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'T'
			),
			RicezioneDestinatarioData = ( SELECT MIN(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'D'
			),
			RicezioneImpiantoData = ( SELECT MIN(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'I'
			),
			CompletamentoData = ( SELECT MAX(c.Data)
			FROM dbo.tblDiwassMovimentiConferme c
			WHERE
				c.Id = m.Id
				AND c.Tipo = 'C'
			)
	) v
WHERE
	m.IdAziendaInterna = @IdAzienda
	AND
		(
		@Stato IS NULL
		OR m.Stato = @Stato
		)
	AND
		(
		@Search IS NULL
		OR m.Numero LIKE '%' + @Search + '%'
		OR n.Numero LIKE '%' + @Search + '%'
		OR n.Descrizione LIKE '%' + @Search + '%'
		OR e.Nome LIKE '%' + @Search + '%'
		OR ISNULL(sn.NomeCompleto, xn.Nome) LIKE '%' + @Search + '%'
		OR ISNULL(si.NomeCompleto, xi.Nome) LIKE '%' + @Search + '%'
		)
	AND
		(
		@Ruolo IS NULL
		OR m.Ruoli LIKE '%' + @Ruolo + '%'
		)
	AND
		(
		ISNULL(@SenzaRegistrazione, 0) = 0
		OR
			(
			ISNULL(m.Stato, '') <> 'CANCELLED'
			AND ISNULL(m.Ruoli, '') LIKE '%[TINP]%'
			AND r.Id IS NULL
			)
		);
GO
