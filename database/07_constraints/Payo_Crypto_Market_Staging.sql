-- Defaults / foreign keys / check constraints for [dbo].[Payo_Crypto_Market_Staging]
ALTER TABLE [dbo].[Payo_Crypto_Market_Staging] ADD  DEFAULT (sysutcdatetime()) FOR [FetchedAtUtc]
GO
