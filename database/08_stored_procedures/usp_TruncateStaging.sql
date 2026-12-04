/****** Object:  StoredProcedure [dbo].[usp_TruncateStaging]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_TruncateStaging]
AS
BEGIN
    TRUNCATE TABLE Payo_Crypto_Market_Staging;
END

GO
