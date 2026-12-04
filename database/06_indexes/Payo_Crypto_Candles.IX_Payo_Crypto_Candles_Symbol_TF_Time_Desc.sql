/****** Object:  Index [IX_Payo_Crypto_Candles_Symbol_TF_Time_Desc]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE NONCLUSTERED INDEX [IX_Payo_Crypto_Candles_Symbol_TF_Time_Desc] ON [dbo].[Payo_Crypto_Candles]
(
	[Symbol] ASC,
	[Timeframe] ASC,
	[OpenTimeUtc] DESC
)
INCLUDE([ClosePrice],[HighPrice],[LowPrice]) WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
GO
SET ANSI_PADDING ON
GO
