/****** Object:  UserDefinedFunction [dbo].[GetCryptoTimeframesJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE FUNCTION [dbo].[GetCryptoTimeframesJson]
(
    @Symbol NVARCHAR(50)
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @Result NVARCHAR(MAX);

    SELECT @Result = (
        SELECT
            JSON_QUERY(dbo.GetCryptoTimeframeJson(@Symbol, '1m'))  AS [1m],
            JSON_QUERY(dbo.GetCryptoTimeframeJson(@Symbol, '15m')) AS [15m],
            JSON_QUERY(dbo.GetCryptoTimeframeJson(@Symbol, '1h'))  AS [1h],
            JSON_QUERY(dbo.GetCryptoTimeframeJson(@Symbol, '4h'))  AS [4h],
            JSON_QUERY(dbo.GetCryptoTimeframeJson(@Symbol, '1d'))  AS [1d],
            JSON_QUERY(dbo.GetCryptoTimeframeJson(@Symbol, '1w'))  AS [1w]
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN ISNULL(@Result, '{}');
END
GO
