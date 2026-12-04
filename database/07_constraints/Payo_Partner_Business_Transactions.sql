-- Defaults / foreign keys / check constraints for [dbo].[Payo_Partner_Business_Transactions]
ALTER TABLE [dbo].[Payo_Partner_Business_Transactions] ADD  DEFAULT ('PENDING') FOR [verification_status]
GO

ALTER TABLE [dbo].[Payo_Partner_Business_Transactions] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Partner_Business_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PBT_Partner] FOREIGN KEY([partner_id])
REFERENCES [dbo].[Payo_Partners] ([partner_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Business_Transactions] CHECK CONSTRAINT [FK_Payo_PBT_Partner]
GO

ALTER TABLE [dbo].[Payo_Partner_Business_Transactions]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PBT_VerifiedBy] FOREIGN KEY([verified_by_admin_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Business_Transactions] CHECK CONSTRAINT [FK_Payo_PBT_VerifiedBy]
GO
