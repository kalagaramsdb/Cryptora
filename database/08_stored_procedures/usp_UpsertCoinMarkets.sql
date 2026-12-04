/****** Object:  StoredProcedure [dbo].[usp_UpsertCoinMarkets]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO


-------------------------------------------------------------------------
-- 2. LOAD PROCEDURES  (call these from your job/service after hitting the APIs)
-------------------------------------------------------------------------

-- 2.1 Upsert coin master data + insert a new snapshot row, from the
--     CoinGecko /coins/markets JSON array (pass the whole array as NVARCHAR(MAX)).
CREATE   PROCEDURE [dbo].[usp_UpsertCoinMarkets]
    @Json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;

    -- Parse the JSON array into a working table
    SELECT
        j.symbol,
        j.name,
        j.image,
        j.market_cap_rank              AS MarketCapRank,
        j.current_price                AS Price,
        j.price_change_24h             AS PriceChange24h,
        j.price_change_percentage_24h  AS PriceChangePercentage24h,
        j.total_volume                 AS Volume24h,
        j.market_cap                   AS MarketCap,
        j.high_24h                     AS High24h,
        j.low_24h                      AS Low24h,
        j.last_updated_epoch           AS LastUpdateEpochMs
    INTO #Incoming
    FROM OPENJSON(@Json)
    WITH (
        symbol                          NVARCHAR(50)    '$.symbol',
        name                            NVARCHAR(200)   '$.name',
        image                           NVARCHAR(500)   '$.image',
        market_cap_rank                 INT             '$.market_cap_rank',
        current_price                   DECIMAL(38,18)  '$.current_price',
        price_change_24h                DECIMAL(38,18)  '$.price_change_24h',
        price_change_percentage_24h     DECIMAL(10,4)   '$.price_change_percentage_24h',
        total_volume                    DECIMAL(38,2)   '$.total_volume',
        market_cap                      DECIMAL(38,2)   '$.market_cap',
        high_24h                        DECIMAL(38,18)  '$.high_24h',
        low_24h                         DECIMAL(38,18)  '$.low_24h',
        last_updated_epoch              BIGINT          '$.last_updated_epoch'
    ) AS j;

    -- Upcase symbol for consistent keying
    UPDATE #Incoming SET symbol = UPPER(symbol);

    -- 2.1.a Upsert master coin rows
    MERGE dbo.Coins AS tgt
    USING (SELECT DISTINCT symbol, name, image, MarketCapRank FROM #Incoming) AS src
        ON tgt.Symbol = src.symbol
    WHEN MATCHED THEN
        UPDATE SET tgt.Name = src.name,
                   tgt.Image = src.image,
                   tgt.MarketCapRank = src.MarketCapRank,
                   tgt.UpdatedAt = SYSUTCDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (Symbol, Name, Image, MarketCapRank)
        VALUES (src.symbol, src.name, src.image, src.MarketCapRank);

    -- 2.1.b Insert one snapshot row per incoming record (time-series history)
    INSERT INTO dbo.CoinMarketSnapshot
        (CoinId, Price, PriceChange24h, PriceChangePercentage24h,
         Volume24h, MarketCap, High24h, Low24h, LastUpdateEpochMs)
    SELECT
        c.CoinId, i.Price, i.PriceChange24h, i.PriceChangePercentage24h,
        i.Volume24h, i.MarketCap, i.High24h, i.Low24h, i.LastUpdateEpochMs
    FROM #Incoming i
    JOIN dbo.Coins c ON c.Symbol = i.symbol;

    DROP TABLE #Incoming;
END
GO
