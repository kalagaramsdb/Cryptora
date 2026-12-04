/****** Object:  UserDefinedFunction [dbo].[GetCryptoMarketListJson]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/* ============================================================
   Function: dbo.GetCryptoMarketListJson
   Purpose : Returns the market overview list (grid view) as JSON:
             { "totalRecords": 100, "totalPages": 1, "page": 1,
               "pageSize": 100, "data": [ {...}, {...} ] }

   This is the "first screen" — a paginated/sorted list of all
   coins. When the user taps/selects a row, call
   dbo.GetCryptoMarketJson(@Symbol) (built earlier) to drill
   into that coin's detail view.

   Params:
   @PageNumber - 1-based page index (default 1)
   @PageSize   - rows per page (default 100 = "show all" since
                 your sample has totalRecords = 100)
   @SortBy     - 'rank' (default), 'marketCap', 'price',
                 'priceChangePercentage24h', 'volume24h'
   @SortDir    - 'ASC' or 'DESC' (default ASC, ignored for rank
                 which is always ASC-friendly by nature)
   ============================================================ */

CREATE   FUNCTION [dbo].[GetCryptoMarketListJson]
(
    @PageNumber INT           = 1,
    @PageSize   INT           = 100,
    @SortBy     NVARCHAR(30)  = 'rank',
    @SortDir    NVARCHAR(4)   = 'ASC'
)
RETURNS NVARCHAR(MAX)
AS
BEGIN
    DECLARE @total INT;
    SELECT @total = COUNT(*) FROM Payo_Crypto_Market_Staging;

    DECLARE @totalPages INT = CEILING(CAST(@total AS FLOAT) / NULLIF(@PageSize, 0));

    DECLARE @json NVARCHAR(MAX);

    SELECT @json = (
        SELECT
            s.Symbol                    AS symbol,
            s.Name                      AS name,
            s.CurrentPrice               AS price,
            s.PriceChange24h             AS priceChange24h,
            s.PriceChangePercent24h      AS priceChangePercentage24h,
            s.TotalVolume                AS volume24h,
            s.MarketCap                  AS marketCap,
            s.High24h                    AS high24h,
            s.Low24h                     AS low24h,
            s.Image                      AS image,
            s.MarketCapRank              AS rank,
            DATEDIFF_BIG(MILLISECOND, '1970-01-01', s.LastUpdatedCoinGecko) AS lastUpdate
        FROM Payo_Crypto_Market_Staging s
        ORDER BY
            CASE WHEN @SortBy = 'rank'                       AND @SortDir = 'ASC'  THEN s.MarketCapRank END ASC,
            CASE WHEN @SortBy = 'rank'                       AND @SortDir = 'DESC' THEN s.MarketCapRank END DESC,
            CASE WHEN @SortBy = 'marketCap'                  AND @SortDir = 'ASC'  THEN s.MarketCap END ASC,
            CASE WHEN @SortBy = 'marketCap'                  AND @SortDir = 'DESC' THEN s.MarketCap END DESC,
            CASE WHEN @SortBy = 'price'                      AND @SortDir = 'ASC'  THEN s.CurrentPrice END ASC,
            CASE WHEN @SortBy = 'price'                      AND @SortDir = 'DESC' THEN s.CurrentPrice END DESC,
            CASE WHEN @SortBy = 'priceChangePercentage24h'   AND @SortDir = 'ASC'  THEN s.PriceChangePercent24h END ASC,
            CASE WHEN @SortBy = 'priceChangePercentage24h'   AND @SortDir = 'DESC' THEN s.PriceChangePercent24h END DESC,
            CASE WHEN @SortBy = 'volume24h'                  AND @SortDir = 'ASC'  THEN s.TotalVolume END ASC,
            CASE WHEN @SortBy = 'volume24h'                  AND @SortDir = 'DESC' THEN s.TotalVolume END DESC,
            s.MarketCapRank ASC  -- tiebreaker / final fallback
        OFFSET (@PageNumber - 1) * @PageSize ROWS
        FETCH NEXT @PageSize ROWS ONLY
        FOR JSON PATH
    );

    RETURN N'{"totalRecords":' + CAST(@total AS NVARCHAR(20)) +
           N',"totalPages":' + CAST(ISNULL(@totalPages, 0) AS NVARCHAR(20)) +
           N',"page":' + CAST(@PageNumber AS NVARCHAR(20)) +
           N',"pageSize":' + CAST(@PageSize AS NVARCHAR(20)) +
           N',"data":' + ISNULL(@json, '[]') + N'}';
END
GO
