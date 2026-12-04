/****** Object:  Table [dbo].[Payo_Wallets]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Wallets](
	[wallet_id] [bigint] IDENTITY(1,1) NOT NULL,
	[userid] [bigint] NOT NULL,
	[currency_code] [bigint] NOT NULL,
	[wallet_type] [bigint] NOT NULL,
	[available_balance] [decimal](38, 18) NOT NULL,
	[held_balance] [decimal](38, 18) NOT NULL,
	[status] [varchar](20) NOT NULL,
	[created_on] [datetime] NOT NULL,
	[updated_on] [datetime] NOT NULL,
	[address] [varbinary](max) NULL,
	[user_upi] [varbinary](max) NULL,
 CONSTRAINT [PK_Payo_Wallets] PRIMARY KEY CLUSTERED 
(
	[wallet_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
