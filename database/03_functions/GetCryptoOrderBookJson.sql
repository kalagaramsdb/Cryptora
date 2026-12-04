/****** Object:  UserDefinedFunction [dbo].[GetCryptoOrderBookJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE FUNCTION [dbo].[GetCryptoOrderBookJson]
(
    @Symbol NVARCHAR(50)
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @Result NVARCHAR(MAX);

    SELECT @Result = (
        SELECT
            JSON_QUERY(ISNULL(BidsJson, '[]')) AS bids,
            JSON_QUERY(ISNULL(AsksJson, '[]')) AS asks,
            Spread,
            MidPrice
        FROM dbo.Payo_Crypto_OrderBook_Latest
        WHERE Symbol = @Symbol
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN ISNULL(@Result, N'{"bids":[],"asks":[],"spread":null,"midPrice":null}');
END
GO
