SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

CREATE TABLE [dbo].[tblDiwassMovimenti](
	[Id] [char](16) COLLATE Latin1_General_CI_AS NOT NULL,
	[IdNotifica] [char](16) COLLATE Latin1_General_CI_AS NOT NULL,
	[IdAziendaInterna] [char](16) COLLATE Latin1_General_CI_AS NOT NULL,
	[IdRegistrazione] [char](16) COLLATE Latin1_General_CI_AS NULL,
	[Numero] [varchar](50) COLLATE Latin1_General_CI_AS NOT NULL,
	[Stato] [varchar](20) COLLATE Latin1_General_CI_AS NULL,
	[DataStato] [smalldatetime] NULL,
	[NumeroProgressivo] [int] NULL,
	[DataInizio] [date] NULL,
	[Quantita] [decimal](18, 5) NULL,
	[UnitaQuantita] [char](1) COLLATE Latin1_General_CI_AS NULL,
	[Contenitore] [varchar](100) COLLATE Latin1_General_CI_AS NULL,
	[Imballaggi] [varchar](50) COLLATE Latin1_General_CI_AS NULL,
	[Colli] [int] NULL,
	[Ruoli] [varchar](10) COLLATE Latin1_General_CI_AS NULL,
	[DataLettura] [datetime2](0) NULL,
 CONSTRAINT [PK_tblDiwassMovimenti] PRIMARY KEY CLUSTERED 
(
	[Id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]

GO

SET ANSI_PADDING ON

GO

CREATE NONCLUSTERED INDEX [IX_DiwassMovimenti_IdNotifica] ON [dbo].[tblDiwassMovimenti]
(
	[IdNotifica] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]

GO

SET ANSI_PADDING ON

GO

CREATE UNIQUE NONCLUSTERED INDEX [IX_DiwassMovimenti_Numero] ON [dbo].[tblDiwassMovimenti]
(
	[IdAziendaInterna] ASC,
	[Numero] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, IGNORE_DUP_KEY = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]

GO

ALTER TABLE [dbo].[tblDiwassMovimenti]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassMovimenti_tblDiwassNotifiche] FOREIGN KEY([IdNotifica])
REFERENCES [dbo].[tblDiwassNotifiche] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassMovimenti] CHECK CONSTRAINT [FK_tblDiwassMovimenti_tblDiwassNotifiche]
GO

ALTER TABLE [dbo].[tblDiwassMovimenti]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassMovimenti_tblRifiutiRegistrazioni] FOREIGN KEY([IdRegistrazione])
REFERENCES [dbo].[tblRifiutiRegistrazioni] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassMovimenti] CHECK CONSTRAINT [FK_tblDiwassMovimenti_tblRifiutiRegistrazioni]
GO

ALTER TABLE [dbo].[tblDiwassMovimenti]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassMovimenti_tblSediInterne] FOREIGN KEY([IdAziendaInterna])
REFERENCES [dbo].[tblSediInterne] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassMovimenti] CHECK CONSTRAINT [FK_tblDiwassMovimenti_tblSediInterne]
GO
