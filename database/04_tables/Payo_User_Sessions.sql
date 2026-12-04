/****** Object:  Table [dbo].[Payo_User_Sessions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_User_Sessions](
	[session_id] [bigint] IDENTITY(1,1) NOT NULL,
	[user_id] [bigint] NOT NULL,
	[device_id] [varchar](2000) NULL,
	[device_name] [varchar](500) NULL,
	[user_agent] [varchar](100) NULL,
	[Location] [varchar](1000) NULL,
	[is_active] [varchar](50) NOT NULL,
	[Expiers_at] [datetime] NOT NULL,
	[created_at] [datetime] NOT NULL,
	[last_activity_date] [datetime] NOT NULL,
	[session_token] [varbinary](max) NULL,
	[refresh_token] [varbinary](max) NULL,
	[ip_address] [varbinary](max) NULL,
	[action] [varchar](30) NULL,
 CONSTRAINT [PK_Payo_user] PRIMARY KEY CLUSTERED 
(
	[session_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
