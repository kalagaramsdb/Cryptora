/****** Object:  Table [dbo].[Payo_Partner_Business_Transactions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Partner_Business_Transactions](
	[transaction_id] [bigint] IDENTITY(1,1) NOT NULL,
	[partner_id] [bigint] NOT NULL,
	[business_amount] [decimal](15, 2) NOT NULL,
	[business_date] [date] NOT NULL,
	[source_reference] [varchar](150) NULL,
	[verification_status] [varchar](20) NULL,
	[verified_by_admin_id] [bigint] NULL,
	[verified_on] [datetime] NULL,
	[created_on] [datetime] NULL,
PRIMARY KEY CLUSTERED 
(
	[transaction_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
