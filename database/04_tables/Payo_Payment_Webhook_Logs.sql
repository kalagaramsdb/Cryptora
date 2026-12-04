/****** Object:  Table [dbo].[Payo_Payment_Webhook_Logs]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_Payment_Webhook_Logs](
	[webhook_logid] [bigint] IDENTITY(1,1) NOT NULL,
	[gateway_id] [bigint] NOT NULL,
	[eventid] [varchar](250) NOT NULL,
	[event_type] [varchar](100) NOT NULL,
	[signature_valid] [varchar](20) NOT NULL,
	[raw_payload] [varbinary](max) NOT NULL,
	[processed_on] [datetime] NOT NULL,
	[processing_status] [varchar](50) NOT NULL,
	[recieved_on] [datetime] NOT NULL,
 CONSTRAINT [PK_Payo_Payment_Webhook_Logs] PRIMARY KEY CLUSTERED 
(
	[webhook_logid] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [IX_Payo_Payment_Webhook_Logs] UNIQUE NONCLUSTERED 
(
	[gateway_id] ASC,
	[eventid] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
