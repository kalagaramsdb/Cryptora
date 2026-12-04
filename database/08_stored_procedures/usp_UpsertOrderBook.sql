/****** Object:  StoredProcedure [dbo].[usp_UpsertOrderBook]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- 2.3 Replace order book snapshot for a symbol (call on each depth pull)
CREATE   PROCEDURE [dbo].[usp_UpsertOrderBook]
    @Symbol    NVARCHAR(50),
    @BidsJson  NVARCHAR(MAX),   -- Binance depth "bids": [["price","qty"], ...]
    @AsksJson  NVARCHAR(MAX)    -- Binance depth "asks": [["price","qty"], ...]
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CoinId INT = (SELECT CoinId FROM dbo.Coins WHERE Symbol = UPPER(@Symbol));
    IF @CoinId IS NULL
    BEGIN
        RAISERROR('Unknown symbol %s.', 16, 1, @Symbol);
        RETURN;
    END

    -- Keep only the latest depth per symbol (simplest approach: purge + insert fresh)
    DELETE FROM dbo.OrderBookSnapshot WHERE CoinId = @CoinId;

    INSERT INTO dbo.OrderBookSnapshot (CoinId, Side, Price, Quantity)
    SELECT @CoinId, 'BID',
           CAST(JSON_VALUE(b.value, '$[0]') AS DECIMAL(38,18)),
           CAST(JSON_VALUE(b.value, '$[1]') AS DECIMAL(38,8))
    FROM OPENJSON(@BidsJson) b
    UNION ALL
    SELECT @CoinId, 'ASK',
           CAST(JSON_VALUE(a.value, '$[0]') AS DECIMAL(38,18)),
           CAST(JSON_VALUE(a.value, '$[1]') AS DECIMAL(38,8))
    FROM OPENJSON(@AsksJson) a;
END
GO
