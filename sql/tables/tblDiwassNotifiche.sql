SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

CREATE TABLE [dbo].[tblDiwassNotifiche](
	[Id] [char](16) COLLATE Latin1_General_CI_AS NOT NULL,
	[IdAziendaInterna] [char](16) COLLATE Latin1_General_CI_AS NOT NULL,
	[Numero] [varchar](50) COLLATE Latin1_General_CI_AS NOT NULL,
	[Stato] [varchar](20) COLLATE Latin1_General_CI_AS NULL,
	[DataStato] [smalldatetime] NULL,
	[DataPresentazione] [date] NULL,
	[TipoDestinazione] [char](1) COLLATE Latin1_General_CI_AS NULL,
	[NumeroSpedizioni] [int] NULL,
	[Quantita] [decimal](18, 5) NULL,
	[UnitaQuantita] [char](1) COLLATE Latin1_General_CI_AS NULL,
	[PeriodoDal] [date] NULL,
	[PeriodoAl] [date] NULL,
	[IdEer] [char](6) COLLATE Latin1_General_CI_AS NULL,
	[Descrizione] [varchar](500) COLLATE Latin1_General_CI_AS NULL,
	[Operazioni] [varchar](100) COLLATE Latin1_General_CI_AS NULL,
	[ListaCodice] [varchar](10) COLLATE Latin1_General_CI_AS NULL,
	[Codice] [nvarchar](20) COLLATE Latin1_General_CI_AS NULL,
	[CodiceDoganale] [varchar](50) COLLATE Latin1_General_CI_AS NULL,
	[LuogoPartenza] [varchar](300) COLLATE Latin1_General_CI_AS NULL,
	[IdNazioneSpedizione] [char](3) COLLATE Latin1_General_CI_AS NULL,
	[IdNazioneDestinazione] [char](3) COLLATE Latin1_General_CI_AS NULL,
	[AutoritaSpedizione] [varchar](20) COLLATE Latin1_General_CI_AS NULL,
	[AutoritaDestinazione] [varchar](20) COLLATE Latin1_General_CI_AS NULL,
	[Ruoli] [varchar](10) COLLATE Latin1_General_CI_AS NULL,
	[DataLettura] [datetime2](0) NULL,
 CONSTRAINT [PK_tblDiwassNotifiche] PRIMARY KEY CLUSTERED 
(
	[Id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]

GO

SET ANSI_PADDING ON

GO

CREATE UNIQUE NONCLUSTERED INDEX [IX_DiwassNotifiche_Numero] ON [dbo].[tblDiwassNotifiche]
(
	[IdAziendaInterna] ASC,
	[Numero] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, IGNORE_DUP_KEY = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]

GO

ALTER TABLE [dbo].[tblDiwassNotifiche]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassNotifiche_tblRifiutiEer] FOREIGN KEY([IdEer])
REFERENCES [dbo].[tblRifiutiEer] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassNotifiche] CHECK CONSTRAINT [FK_tblDiwassNotifiche_tblRifiutiEer]
GO

ALTER TABLE [dbo].[tblDiwassNotifiche]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassNotifiche_tblSediInterne] FOREIGN KEY([IdAziendaInterna])
REFERENCES [dbo].[tblSediInterne] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassNotifiche] CHECK CONSTRAINT [FK_tblDiwassNotifiche_tblSediInterne]
GO
