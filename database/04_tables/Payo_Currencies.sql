/****** Object:  Table [dbo].[Payo_Currencies]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Currencies](
	[currency_id] [bigint] IDENTITY(1,1) NOT NULL,
	[currency_code] [varchar](20) NOT NULL,
	[currancy_name] [nvarchar](200) NOT NULL,
	[iscrypto] [varchar](20) NOT NULL,
	[decimals] [bigint] NOT NULL,
	[isactive] [varchar](20) NOT NULL,
 CONSTRAINT [PK_Payo_Currencies] PRIMARY KEY CLUSTERED 
(
	[currency_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
