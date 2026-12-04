/****** Object:  UserDefinedFunction [dbo].[GetCryptoMarketDataJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Function:      dbo.GetCryptoMarketDataJson
-- Purpose:       Returns active crypto market data as a single JSON object
--                containing the total record count and the data array.
-- Returns:       NVARCHAR(MAX) - JSON string in the shape:
--                { "totalRecords": <int>, "data": [ {...}, {...} ] }
-- =============================================
CREATE FUNCTION [dbo].[GetCryptoMarketDataJson]()
RETURNS NVARCHAR(MAX)
AS
BEGIN
    -- Final JSON string to be returned
    DECLARE @json NVARCHAR(MAX);

    -- Holds the JSON array portion ("data": [...])
    DECLARE @data NVARCHAR(MAX);

    -- Holds the total count of active records
    DECLARE @totalRecords INT;

    -- ---------------------------------------------------------
    -- BUG FIX #1: Original code scanned the table TWICE —
    -- once for COUNT(*) and once for the SELECT ... FOR JSON.
    -- Fixed by using COUNT(*) OVER() to get the total count
    -- in the SAME scan as the data, then pulling it into a
    -- separate variable using TOP 1 (value is identical on
    -- every row since it's a window function with no PARTITION BY).
    -- This avoids reading Payo_Crypto_Market_Data twice.
    -- ---------------------------------------------------------
    SELECT TOP 1 @totalRecords = COUNT(*) OVER()
    FROM Payo_Crypto_Market_Data
    WHERE Status = 'Active';

    -- ---------------------------------------------------------
    -- BUG FIX #2: If there are ZERO active records, the
    -- COUNT(*) OVER() query above returns no rows at all,
    -- leaving @totalRecords as NULL. ISNULL guards against
    -- that so the JSON shows 0 instead of null.
    -- ---------------------------------------------------------
    SET @totalRecords = ISNULL(@totalRecords, 0);

    -- Build the JSON array of crypto records
    SELECT @data = (
        SELECT
            Symbol                  AS symbol,
            Name                    AS name,
            Price                   AS price,
            PriceChange24h          AS priceChange24h,
            PriceChangePct24h       AS priceChangePercentage24h,
            Volume24h               AS volume24h,
            MarketCap               AS marketCap,
            High24h                 AS high24h,
            Low24h                  AS low24h,
            ImageUrl                AS image,
            [Rank]                  AS rank,   -- bracketed: RANK is a reserved keyword
            DATEDIFF_BIG(MILLISECOND, '1970-01-01', LastUpdated) AS lastUpdate
        FROM Payo_Crypto_Market_Data
        WHERE Status = 'Active'
        ORDER BY [Rank] desc
        FOR JSON PATH
    );

    -- ---------------------------------------------------------
    -- BUG FIX #3 (already present, kept intact): ISNULL(@data, '[]')
    -- ensures "data" is an empty array (not null) when there
    -- are zero matching rows, since FOR JSON PATH returns NULL
    -- for an empty result set rather than '[]'.
    -- ---------------------------------------------------------
    SELECT @json = (
        SELECT
            @totalRecords                   AS totalRecords,
            JSON_QUERY(ISNULL(@data, '[]'))  AS [data]
            -- JSON_QUERY is required here: without it, SQL Server
            -- treats @data as a plain string and escapes its quotes,
            -- corrupting the embedded JSON array.
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @json;
END
GO
