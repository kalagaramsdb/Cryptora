-- Defaults / foreign keys / check constraints for [dbo].[Payo_Crypto_OrderBook_Latest]
ALTER TABLE [dbo].[Payo_Crypto_OrderBook_Latest] ADD  DEFAULT (sysutcdatetime()) FOR [UpdatedAtUtc]
GO
