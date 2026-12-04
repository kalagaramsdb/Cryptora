-- Defaults / foreign keys / check constraints for [dbo].[Payo_Partner_Slab_Reward_Calculations]
ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations] ADD  DEFAULT (getdate()) FOR [calculated_on]
GO

ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PSRC_Milestone] FOREIGN KEY([milestone_id])
REFERENCES [dbo].[Payo_Reward_Milestones] ([milestone_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations] CHECK CONSTRAINT [FK_Payo_PSRC_Milestone]
GO

ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PSRC_Partner] FOREIGN KEY([partner_id])
REFERENCES [dbo].[Payo_Partners] ([partner_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations] CHECK CONSTRAINT [FK_Payo_PSRC_Partner]
GO

ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PSRC_Txn] FOREIGN KEY([transaction_id])
REFERENCES [dbo].[Payo_Partner_Business_Transactions] ([transaction_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Slab_Reward_Calculations] CHECK CONSTRAINT [FK_Payo_PSRC_Txn]
GO
