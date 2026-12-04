/****** Object:  StoredProcedure [dbo].[USP_Wallet_To_Wallet_Transactions]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

CREATE PROCEDURE [dbo].[USP_Wallet_To_Wallet_Transactions]
	-- Add the parameters for the stored procedure here
	@from_wallet varchar(50),
	@to_Wallet varchar(50),
	@session_id varchar(100),
	@amt_transfer varchar(10),
	@tpin varchar(20)
AS
BEGIN
	-- SET NOCOUNT ON added to prevent extra result sets from
	-- interfering with SELECT statements.
	SET NOCOUNT ON;

    
END

GO
