/****** Object:  StoredProcedure [dbo].[usp_GetCoinMarketList]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO


-------------------------------------------------------------------------
-- 3. SERVING PROCEDURES  (call these from your API layer)
-------------------------------------------------------------------------

-- 3.1 Paginated "all coins" list — matches your requested envelope exactly.
--     Always returns the LATEST snapshot per coin (dedupes the history rows).
CREATE   PROCEDURE [dbo].[usp_GetCoinMarketList]
    @Page     INT = 1,
    @PageSize INT = 100,
    @Search   NVARCHAR(100) = NULL     -- optional filter on symbol/name
AS
BEGIN
    SET NOCOUNT ON;

    IF @Page < 1 SET @Page = 1;
    IF @PageSize < 1 SET @PageSize = 100;

    -- Latest snapshot per coin
    ;WITH Latest AS (
        SELECT s.*, c.Symbol, c.Name, c.Image,
               ROW_NUMBER() OVER (PARTITION BY s.CoinId ORDER BY s.CapturedAt DESC) AS rn
        FROM dbo.CoinMarketSnapshot s
        JOIN dbo.Coins c ON c.CoinId = s.CoinId
        WHERE (@Search IS NULL OR c.Symbol LIKE '%' + @Search + '%' OR c.Name LIKE '%' + @Search + '%')
    ),
    Filtered AS (
        SELECT * FROM Latest WHERE rn = 1
    ),
    Counted AS (
        SELECT *, COUNT(*) OVER () AS TotalRecords FROM Filtered
    )
    SELECT
        MAX(TotalRecords)                              AS totalRecords,
        CEILING(CAST(MAX(TotalRecords) AS FLOAT) / @PageSize) AS totalPages,
        @Page                                           AS page,
        @PageSize                                       AS pageSize
    INTO #Meta
    FROM Counted;

    -- Page of data
    SELECT
        Symbol                      AS symbol,
        Name                        AS name,
        Price                       AS price,
        PriceChangePercentage24h    AS priceChangePercentage24h,
        Volume24h                   AS volume24h,
        MarketCap                   AS marketCap,
        High24h                     AS high24h,
        Low24h                      AS low24h,
        Image                       AS image,
        LastUpdateEpochMs           AS lastUpdate
    INTO #Page
    FROM (
        SELECT s.*, c.Symbol, c.Name, c.Image,
               ROW_NUMBER() OVER (PARTITION BY s.CoinId ORDER BY s.CapturedAt DESC) AS rn
        FROM dbo.CoinMarketSnapshot s
        JOIN dbo.Coins c ON c.CoinId = s.CoinId
        WHERE (@Search IS NULL OR c.Symbol LIKE '%' + @Search + '%' OR c.Name LIKE '%' + @Search + '%')
    ) x
    WHERE rn = 1
    ORDER BY MarketCap DESC
    OFFSET (@Page - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;

    -- Build final JSON envelope
    SELECT
        (SELECT totalRecords, totalPages, page, pageSize FROM #Meta FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) AS meta,
        (SELECT * FROM #Page FOR JSON PATH) AS dataJson;

    -- NOTE: most API layers (Node/.NET) will merge these two JSON fragments into:
    -- { totalRecords, totalPages, page, pageSize, data: [...] }
    -- If you want ONE single JSON string straight out of SQL, use the
    -- single-SELECT version below instead of the two-result-set version above:
    --
    -- SELECT
    --   (SELECT TotalRecords FROM #Meta) AS totalRecords,
    --   (SELECT totalPages FROM #Meta)   AS totalPages,
    --   @Page AS page, @PageSize AS pageSize,
    --   JSON_QUERY((SELECT * FROM #Page FOR JSON PATH)) AS data
    -- FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;

    DROP TABLE #Meta;
    DROP TABLE #Page;
END
GO
