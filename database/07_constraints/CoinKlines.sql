-- Defaults / foreign keys / check constraints for [dbo].[CoinKlines]
ALTER TABLE [dbo].[CoinKlines] ADD  DEFAULT (sysutcdatetime()) FOR [CreatedAt]
GO

ALTER TABLE [dbo].[CoinKlines]  WITH CHECK ADD  CONSTRAINT [FK_Kline_Coin] FOREIGN KEY([CoinId])
REFERENCES [dbo].[Coins] ([CoinId])
GO

ALTER TABLE [dbo].[CoinKlines] CHECK CONSTRAINT [FK_Kline_Coin]
GO
