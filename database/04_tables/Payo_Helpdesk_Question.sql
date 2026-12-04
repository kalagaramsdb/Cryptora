/****** Object:  Table [dbo].[Payo_Helpdesk_Question]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Helpdesk_Question](
	[question_id] [bigint] IDENTITY(1,1) NOT NULL,
	[categeory] [varchar](30) NOT NULL,
	[question] [text] NOT NULL,
	[reply] [text] NOT NULL,
	[keywords] [text] NULL,
	[status] [varchar](10) NULL,
 CONSTRAINT [PK_Payo_Helpdesk_Question] PRIMARY KEY CLUSTERED 
(
	[question_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
