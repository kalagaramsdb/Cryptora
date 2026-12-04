/****** Object:  Table [dbo].[Payo_User_Notification_Preferences]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_User_Notification_Preferences](
	[pref_id] [bigint] NOT NULL,
	[user_id] [bigint] NOT NULL,
	[notifiction_type_id] [bigint] NOT NULL,
	[email_enabled] [bigint] NOT NULL,
	[push_enabled] [bigint] NOT NULL,
	[sms_enabled] [bigint] NOT NULL,
 CONSTRAINT [PK_Payo_user_notification_preferences] PRIMARY KEY CLUSTERED 
(
	[pref_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]
GO
