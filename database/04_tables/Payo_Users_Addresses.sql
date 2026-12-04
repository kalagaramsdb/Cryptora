/****** Object:  Table [dbo].[Payo_Users_Addresses]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Users_Addresses](
	[addess_id] [bigint] IDENTITY(1,1) NOT NULL,
	[user_id] [bigint] NULL,
	[addressline1] [varchar](500) NULL,
	[addressline2] [varchar](500) NULL,
	[city] [varchar](50) NULL,
	[state] [varchar](100) NULL,
	[postal_code] [varchar](20) NULL,
	[country_id] [bigint] NULL,
	[address_type] [varchar](2000) NULL,
	[is_primary] [varchar](20) NULL,
	[is_verified] [varchar](20) NULL,
	[created_at] [datetime] NULL,
 CONSTRAINT [PK_payo] PRIMARY KEY CLUSTERED 
(
	[addess_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
