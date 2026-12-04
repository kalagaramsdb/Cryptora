-- Defaults / foreign keys / check constraints for [dbo].[Payo_Payment_Webhook_Logs]
ALTER TABLE [dbo].[Payo_Payment_Webhook_Logs]  WITH CHECK ADD  CONSTRAINT [FK_Payo_Payment_Webhook_Logs_Payo_Payment_Gateways] FOREIGN KEY([gateway_id])
REFERENCES [dbo].[Payo_Payment_Gateways] ([gateway_id])
GO

ALTER TABLE [dbo].[Payo_Payment_Webhook_Logs] CHECK CONSTRAINT [FK_Payo_Payment_Webhook_Logs_Payo_Payment_Gateways]
GO
