/****** Object:  Table [dbo].[Payo_Bonus_Schemes]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Bonus_Schemes](
	[scheme_id] [bigint] IDENTITY(1,1) NOT NULL,
	[scheme_name] [varchar](200) NULL,
	[scheme_code] [varchar](50) NULL,
	[description] [text] NULL,
	[schema_type] [varchar](500) NULL,
	[bonus_type] [varchar](20) NULL,
	[bonus_amount] [decimal](18, 2) NULL,
	[bonus_percentage] [decimal](5, 2) NULL,
	[trigger_event] [varchar](500) NULL,
	[max_redemptions_per_user] [int] NULL,
	[max_total_redemptions] [int] NULL,
	[total_redemptions_so_far] [int] NULL,
	[valid_from] [datetime] NULL,
	[valid_to] [datetime] NULL,
	[is_active] [varchar](10) NULL,
	[created_on] [datetime] NULL,
	[created_by_admin_id] [bigint] NULL,
	[updated_on] [datetime] NULL,
	[updated_by_admin_id] [bigint] NULL,
 CONSTRAINT [PK_Payo_Bonus_Schemes] PRIMARY KEY CLUSTERED 
(
	[scheme_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Bonus_Schemes] UNIQUE NONCLUSTERED 
(
	[scheme_code] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
