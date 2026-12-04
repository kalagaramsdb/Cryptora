-- Defaults / foreign keys / check constraints for [dbo].[Payo_Crypto_Candles]
ALTER TABLE [dbo].[Payo_Crypto_Candles] ADD  DEFAULT (sysutcdatetime()) FOR [FetchedAtUtc]
GO
