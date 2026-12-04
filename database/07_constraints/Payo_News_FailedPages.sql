-- Defaults / foreign keys / check constraints for [dbo].[Payo_News_FailedPages]
ALTER TABLE [dbo].[Payo_News_FailedPages] ADD  DEFAULT (getdate()) FOR [FailedAt]
GO
