/****** Object:  Index [UX_Payo_Crypto_Candles_Symbol_TF_Time]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE UNIQUE NONCLUSTERED INDEX [UX_Payo_Crypto_Candles_Symbol_TF_Time] ON [dbo].[Payo_Crypto_Candles]
(
	[Symbol] ASC,
	[Timeframe] ASC,
	[OpenTimeUtc] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, IGNORE_DUP_KEY = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
GO
