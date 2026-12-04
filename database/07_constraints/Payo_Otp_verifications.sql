-- Defaults / foreign keys / check constraints for [dbo].[Payo_Otp_verifications]
ALTER TABLE [dbo].[Payo_Otp_verifications]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Otp_verifications_Payo_Users_Registration] FOREIGN KEY([user_id])
REFERENCES [dbo].[Payo_Users_Registration] ([userid])
GO

ALTER TABLE [dbo].[Payo_Otp_verifications] CHECK CONSTRAINT [FK_Payo_Otp_verifications_Payo_Users_Registration]
GO
