/****** Object:  Table [dbo].[Payo_Admin_Sessions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Admin_Sessions](
	[session_id] [bigint] IDENTITY(1,1) NOT NULL,
	[admin_id] [bigint] NOT NULL,
	[user_agent] [varchar](500) NULL,
	[is_active] [varchar](10) NOT NULL,
	[expires_at] [datetime] NOT NULL,
	[created_at] [datetime] NOT NULL,
	[revoked_at] [datetime] NULL,
	[ip_address_new] [varbinary](max) NULL,
	[session_token] [varbinary](max) NULL,
 CONSTRAINT [PK_Payo_admin_sessions] PRIMARY KEY CLUSTERED 
(
	[session_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
