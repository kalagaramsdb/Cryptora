-- Defaults / foreign keys / check constraints for [dbo].[Payo_Bonus_Schemes]
ALTER TABLE [dbo].[Payo_Bonus_Schemes] ADD  CONSTRAINT [DF_Payo_Bonus_Schemes_bonus_type]  DEFAULT ('FLAT') FOR [bonus_type]
GO

ALTER TABLE [dbo].[Payo_Bonus_Schemes] ADD  CONSTRAINT [DF_Payo_Bonus_Schemes_total_redemptions_so_far]  DEFAULT ((0)) FOR [total_redemptions_so_far]
GO

ALTER TABLE [dbo].[Payo_Bonus_Schemes] ADD  CONSTRAINT [DF_Payo_Bonus_Schemes_valid_from]  DEFAULT (getdate()) FOR [valid_from]
GO
