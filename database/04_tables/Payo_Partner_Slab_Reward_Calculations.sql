/****** Object:  Table [dbo].[Payo_Partner_Slab_Reward_Calculations]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations](
	[calc_id] [bigint] IDENTITY(1,1) NOT NULL,
	[partner_id] [bigint] NOT NULL,
	[transaction_id] [bigint] NULL,
	[milestone_id] [bigint] NOT NULL,
	[business_amount_in_slab] [decimal](15, 2) NOT NULL,
	[slab_rate_applied] [decimal](5, 2) NOT NULL,
	[slab_reward_amount] [decimal](15, 2) NOT NULL,
	[calculated_on] [datetime] NULL,
PRIMARY KEY CLUSTERED 
(
	[calc_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
