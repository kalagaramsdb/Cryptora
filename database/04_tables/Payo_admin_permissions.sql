/****** Object:  Table [dbo].[Payo_admin_permissions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_admin_permissions](
	[permission_id] [bigint] IDENTITY(1,1) NOT NULL,
	[permission_key] [varchar](100) NOT NULL,
	[description] [text] NULL,
	[module] [varchar](50) NULL
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
