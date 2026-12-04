/****** Object:  Table [dbo].[Payo_Ledger_Transactions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Ledger_Transactions](
	[ledger_txn_id] [bigint] IDENTITY(1,1) NOT NULL,
	[transaction_uid] [nvarchar](100) NOT NULL,
	[transaction_type] [varchar](50) NOT NULL,
	[reference_type] [varchar](50) NOT NULL,
	[reference_id] [nvarchar](200) NOT NULL,
	[description] [text] NOT NULL,
	[status] [varchar](10) NOT NULL,
	[created_on] [datetime2](7) NOT NULL,
	[created_by] [varchar](50) NOT NULL,
 CONSTRAINT [PK_Payo_Ledger_Transactions] PRIMARY KEY CLUSTERED 
(
	[ledger_txn_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Ledger_Transactions] UNIQUE NONCLUSTERED 
(
	[ledger_txn_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
