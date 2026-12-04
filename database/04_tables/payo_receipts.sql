/****** Object:  Table [dbo].[payo_receipts]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE [dbo].[payo_receipts](
	[receiptId] [int] IDENTITY(1,1) NOT NULL,
	[userId] [int] NOT NULL,
	[merchantName] [nvarchar](255) NULL,
	[invoiceNumber] [nvarchar](100) NULL,
	[invoiceDate] [date] NULL,
	[receiptType] [nvarchar](100) NULL,
	[currency] [nvarchar](20) NULL,
	[subtotal] [decimal](18, 2) NULL,
	[taxAmount] [decimal](18, 2) NULL,
	[discountAmount] [decimal](18, 2) NULL,
	[totalAmount] [decimal](18, 2) NULL,
	[paymentMethod] [nvarchar](100) NULL,
	[transactionid] [nvarchar](100) NULL,
	[utrnumber] [nvarchar](100) NULL,
	[rawOCRText] [nvarchar](max) NULL,
	[ocrConfidence] [decimal](5, 2) NULL,
	[fileName] [nvarchar](255) NULL,
	[filePath] [nvarchar](500) NULL,
	[fileType] [nvarchar](100) NULL,
	[fileSize] [bigint] NULL,
	[status] [nvarchar](50) NOT NULL,
	[errorMessage] [nvarchar](max) NULL,
	[createdAt] [datetime] NOT NULL,
	[updatedAt] [datetime] NOT NULL,
PRIMARY KEY CLUSTERED 
(
	[receiptId] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO
