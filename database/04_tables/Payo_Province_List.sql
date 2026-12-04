/****** Object:  Table [dbo].[Payo_Province_List]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Province_List](
	[province_id] [bigint] IDENTITY(1,1) NOT NULL,
	[province_name] [varchar](150) NOT NULL,
	[country_name] [varchar](500) NOT NULL,
	[country_id] [bigint] NOT NULL,
	[status] [varchar](10) NULL,
 CONSTRAINT [PK_Payo_Province_List] PRIMARY KEY CLUSTERED 
(
	[province_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
