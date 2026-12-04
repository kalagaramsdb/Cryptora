-- Defaults / foreign keys / check constraints for [dbo].[Payo_Partner_Settlements]
ALTER TABLE [dbo].[Payo_Partner_Settlements] ADD  DEFAULT ('PENDING') FOR [payout_status]
GO

ALTER TABLE [dbo].[Payo_Partner_Settlements] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Partner_Settlements]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PS_Partner] FOREIGN KEY([partner_id])
REFERENCES [dbo].[Payo_Partners] ([partner_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Settlements] CHECK CONSTRAINT [FK_Payo_PS_Partner]
GO

ALTER TABLE [dbo].[Payo_Partner_Settlements]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PS_Wallet] FOREIGN KEY([wallet_id])
REFERENCES [dbo].[Payo_Wallets] ([wallet_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Settlements] CHECK CONSTRAINT [FK_Payo_PS_Wallet]
GO
