-- Defaults / foreign keys / check constraints for [dbo].[Payo_Partner_Milestone_Achievements]
ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] ADD  DEFAULT ((0)) FOR [slab_reward_amount]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] ADD  DEFAULT ((0)) FOR [completion_bonus_amount]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] ADD  DEFAULT ('PENDING') FOR [milestone_reward_status]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] ADD  DEFAULT ('PENDING') FOR [approval_status]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] ADD  DEFAULT (getdate()) FOR [created_on]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PMA_ApprovedBy] FOREIGN KEY([approved_by_admin_id])
REFERENCES [dbo].[Payo_Admins] ([admin_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] CHECK CONSTRAINT [FK_Payo_PMA_ApprovedBy]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PMA_Milestone] FOREIGN KEY([milestone_id])
REFERENCES [dbo].[Payo_Reward_Milestones] ([milestone_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] CHECK CONSTRAINT [FK_Payo_PMA_Milestone]
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements]  WITH CHECK ADD  CONSTRAINT [FK_Payo_PMA_Partner] FOREIGN KEY([partner_id])
REFERENCES [dbo].[Payo_Partners] ([partner_id])
GO

ALTER TABLE [dbo].[Payo_Partner_Milestone_Achievements] CHECK CONSTRAINT [FK_Payo_PMA_Partner]
GO
