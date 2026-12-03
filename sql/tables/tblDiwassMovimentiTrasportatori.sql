SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

CREATE TABLE [dbo].[tblDiwassMovimentiTrasportatori](
	[Id] [char](16) COLLATE Latin1_General_CI_AS NOT NULL,
	[Pos] [tinyint] NOT NULL,
	[IdSede] [char](16) COLLATE Latin1_General_CI_AS NULL,
	[OperatorInternalId] [bigint] NULL,
	[Nome] [nvarchar](250) COLLATE Latin1_General_CI_AS NULL,
	[Indirizzo] [nvarchar](500) COLLATE Latin1_General_CI_AS NULL,
	[Paese] [char](2) COLLATE Latin1_General_CI_AS NULL,
	[ContattoNome] [nvarchar](100) COLLATE Latin1_General_CI_AS NULL,
	[ContattoTelefono] [varchar](50) COLLATE Latin1_General_CI_AS NULL,
	[ContattoEmail] [varchar](100) COLLATE Latin1_General_CI_AS NULL,
	[MezzoTrasporto] [char](1) COLLATE Latin1_General_CI_AS NULL,
 CONSTRAINT [PK_tblDiwassMovimentiTrasportatori] PRIMARY KEY CLUSTERED 
(
	[Id] ASC,
	[Pos] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]

GO

ALTER TABLE [dbo].[tblDiwassMovimentiTrasportatori]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassMovimentiTrasportatori_tblDiwassMovimenti] FOREIGN KEY([Id])
REFERENCES [dbo].[tblDiwassMovimenti] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassMovimentiTrasportatori] CHECK CONSTRAINT [FK_tblDiwassMovimentiTrasportatori_tblDiwassMovimenti]
GO

ALTER TABLE [dbo].[tblDiwassMovimentiTrasportatori]  WITH CHECK ADD  CONSTRAINT [FK_tblDiwassMovimentiTrasportatori_tblSedi] FOREIGN KEY([IdSede])
REFERENCES [dbo].[tblSedi] ([Id])
GO

ALTER TABLE [dbo].[tblDiwassMovimentiTrasportatori] CHECK CONSTRAINT [FK_tblDiwassMovimentiTrasportatori_tblSedi]
GO
