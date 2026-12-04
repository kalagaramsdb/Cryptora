/****** Object:  Index [IX_Snapshot_Coin_CapturedAt]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE NONCLUSTERED INDEX [IX_Snapshot_Coin_CapturedAt] ON [dbo].[CoinMarketSnapshot]
(
	[CoinId] ASC,
	[CapturedAt] DESC
)
INCLUDE([Price],[PriceChangePercentage24h],[Volume24h],[MarketCap],[High24h],[Low24h],[LastUpdateEpochMs]) WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, SORT_IN_TEMPDB = OFF, DROP_EXISTING = OFF, ONLINE = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
GO
