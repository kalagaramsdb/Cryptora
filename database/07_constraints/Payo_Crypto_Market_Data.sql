-- Defaults / foreign keys / check constraints for [dbo].[Payo_Crypto_Market_Data]
ALTER TABLE [dbo].[Payo_Crypto_Market_Data] ADD  DEFAULT (getdate()) FOR [InsertedAt]
GO

ALTER TABLE [dbo].[Payo_Crypto_Market_Data] ADD  DEFAULT ('Active') FOR [Status]
GO
