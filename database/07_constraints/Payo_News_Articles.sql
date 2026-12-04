-- Defaults / foreign keys / check constraints for [dbo].[Payo_News_Articles]
ALTER TABLE [dbo].[Payo_News_Articles] ADD  DEFAULT (getdate()) FOR [FetchedAt]
GO
