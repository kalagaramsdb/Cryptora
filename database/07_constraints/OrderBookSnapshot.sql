-- Defaults / foreign keys / check constraints for [dbo].[OrderBookSnapshot]
ALTER TABLE [dbo].[OrderBookSnapshot] ADD  DEFAULT (sysutcdatetime()) FOR [CapturedAt]
GO

ALTER TABLE [dbo].[OrderBookSnapshot]  WITH CHECK ADD  CONSTRAINT [FK_OrderBook_Coin] FOREIGN KEY([CoinId])
REFERENCES [dbo].[Coins] ([CoinId])
GO

ALTER TABLE [dbo].[OrderBookSnapshot] CHECK CONSTRAINT [FK_OrderBook_Coin]
GO

ALTER TABLE [dbo].[OrderBookSnapshot]  WITH CHECK ADD CHECK  (([Side]='ASK' OR [Side]='BID'))
GO
