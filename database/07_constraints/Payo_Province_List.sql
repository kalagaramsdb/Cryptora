-- Defaults / foreign keys / check constraints for [dbo].[Payo_Province_List]
ALTER TABLE [dbo].[Payo_Province_List]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Province_List_Payo_Country_List] FOREIGN KEY([country_id])
REFERENCES [dbo].[Payo_Country_List] ([country_code])
GO

ALTER TABLE [dbo].[Payo_Province_List] CHECK CONSTRAINT [FK_Payo_Province_List_Payo_Country_List]
GO
