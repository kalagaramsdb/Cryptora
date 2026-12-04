/****** Object:  Table [dbo].[Payo_Country_List]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Country_List](
	[country_code] [bigint] IDENTITY(1,1) NOT NULL,
	[country_name] [varchar](150) NOT NULL,
	[country_short_code] [varchar](25) NOT NULL,
	[country_calling_code] [varchar](20) NOT NULL,
	[status] [varchar](5) NULL,
	[flag_icon] [text] NULL,
 CONSTRAINT [PK_Payo_Country_List] PRIMARY KEY CLUSTERED 
(
	[country_code] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
