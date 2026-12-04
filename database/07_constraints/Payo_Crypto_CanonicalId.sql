-- Defaults / foreign keys / check constraints for [dbo].[Payo_Crypto_CanonicalId]
ALTER TABLE [dbo].[Payo_Crypto_CanonicalId] ADD  DEFAULT (getdate()) FOR [AddedAtUtc]
GO
