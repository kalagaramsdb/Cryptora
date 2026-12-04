-- Defaults / foreign keys / check constraints for [dbo].[CoinMarketSnapshot]
ALTER TABLE [dbo].[CoinMarketSnapshot] ADD  DEFAULT (sysutcdatetime()) FOR [CapturedAt]
GO

ALTER TABLE [dbo].[CoinMarketSnapshot]  WITH CHECK ADD  CONSTRAINT [FK_Snapshot_Coin] FOREIGN KEY([CoinId])
REFERENCES [dbo].[Coins] ([CoinId])
GO

ALTER TABLE [dbo].[CoinMarketSnapshot] CHECK CONSTRAINT [FK_Snapshot_Coin]
GO
