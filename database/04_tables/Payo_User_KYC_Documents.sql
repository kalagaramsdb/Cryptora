/****** Object:  Table [dbo].[Payo_User_KYC_Documents]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[Payo_User_KYC_Documents](
	[KYC_doc_id] [bigint] IDENTITY(1,1) NOT NULL,
	[userid] [bigint] NOT NULL,
	[document_type] [varchar](100) NOT NULL,
	[document_number] [varchar](100) NULL,
	[issuing_country] [varchar](500) NULL,
	[expiry_date] [datetime] NULL,
	[front_image_url] [text] NOT NULL,
	[back_end_image_url] [text] NULL,
	[selfie_url] [text] NULL,
	[KYC_status_id] [bigint] NOT NULL,
	[reviewed_on] [datetime] NULL,
	[rejection_reason] [text] NULL,
	[submitted_on] [datetime] NOT NULL,
	[updated_on] [datetime] NOT NULL,
	[approved_rejected_by] [varchar](50) NULL,
	[approved_rejected_by_admin_id] [varchar](50) NULL,
 CONSTRAINT [PK_Table_1] PRIMARY KEY CLUSTERED 
(
	[KYC_doc_id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
