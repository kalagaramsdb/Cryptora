-- Defaults / foreign keys / check constraints for [dbo].[Payo_Crypto_Market]
ALTER TABLE [dbo].[Payo_Crypto_Market] ADD  DEFAULT (getdate()) FOR [FirstSeenUtc]
GO
