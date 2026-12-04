/****** Object:  Table [dbo].[Payo_User_Bonus_Awards]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_User_Bonus_Awards](
	[award_id] [bigint] IDENTITY(1,1) NOT NULL,
	[scheme_id] [bigint] NULL,
	[userid] [bigint] NULL,
	[related_userid] [bigint] NULL,
	[awarded_amount] [decimal](18, 5) NULL,
	[currency_code] [bigint] NULL,
	[status] [varchar](20) NULL,
	[reference_note] [varchar](500) NULL,
	[created_on] [datetime] NULL,
	[credited_on] [datetime] NULL,
 CONSTRAINT [PK_Payo_User_Bonus_Awards] PRIMARY KEY CLUSTERED 
(
	[award_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
