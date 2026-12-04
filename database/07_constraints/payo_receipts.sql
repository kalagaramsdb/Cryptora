-- Defaults / foreign keys / check constraints for [dbo].[payo_receipts]
ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT ((0)) FOR [subtotal]
GO

ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT ((0)) FOR [taxAmount]
GO

ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT ((0)) FOR [discountAmount]
GO

ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT ((0)) FOR [totalAmount]
GO

ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT ('completed') FOR [status]
GO

ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT (getdate()) FOR [createdAt]
GO

ALTER TABLE [dbo].[payo_receipts] ADD  DEFAULT (getdate()) FOR [updatedAt]
GO
