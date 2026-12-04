/****** Object:  Table [dbo].[Payo_Security_Events]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Security_Events](
	[security_event_id] [bigint] IDENTITY(1,1) NOT NULL,
	[user_id] [bigint] NOT NULL,
	[event_type] [varchar](200) NOT NULL,
	[severity] [int] NOT NULL,
	[resolved] [varchar](20) NOT NULL,
	[details] [nvarchar](max) NOT NULL,
	[created_on] [datetime] NOT NULL,
 CONSTRAINT [PK_Payo_Security_Events] PRIMARY KEY CLUSTERED 
(
	[security_event_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
