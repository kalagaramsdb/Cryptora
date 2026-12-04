/****** Object:  StoredProcedure [dbo].[usp_LoadCoinGeckoStaging]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_LoadCoinGeckoStaging]
    @VsCurrencyList NVARCHAR(200) = 'usd',   -- comma-separated, e.g. 'usd,eur,gbp,inr'
    @PerPage        INT           = 250,
    @MaxPages       INT           = 60,      -- safety cap; CoinGecko caps per_page at 250
    @ApiKey         NVARCHAR(200) = 'CG-32ZRezshEcv1YXxgkLbz8V1f',
    @DelayMs        INT           = 2500,    -- pause between page calls; demo key rate limit is strict
    @MaxConsecutiveFailures INT   = 3        -- abort a currency's paging after this many failed calls in a row
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @DelaySeconds VARCHAR(12) = CONVERT(VARCHAR(12), DATEADD(MILLISECOND, @DelayMs, '00:00:00'), 114);

    DECLARE @Currency NVARCHAR(10);
    DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
        SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@VsCurrencyList, ',');

    OPEN cur;
    FETCH NEXT FROM cur INTO @Currency;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        DECLARE @Page INT = 1;
        DECLARE @Url NVARCHAR(4000);
        DECLARE @Json NVARCHAR(MAX);
        DECLARE @RowsInPage INT = 1;
        DECLARE @Success BIT;
        DECLARE @ConsecutiveFailures INT = 0;

        WHILE @Page <= @MaxPages AND @RowsInPage > 0
        BEGIN
            RAISERROR('Fetching %s page %d...', 0, 1, @Currency, @Page) WITH NOWAIT;

            SET @Url = N'https://api.coingecko.com/api/v3/coins/markets?vs_currency=' + @Currency
                     + N'&order=market_cap_desc&per_page=' + CAST(@PerPage AS NVARCHAR(10))
                     + N'&page=' + CAST(@Page AS NVARCHAR(10))
                     + N'&sparkline=true&x_cg_demo_api_key=' + @ApiKey;

            EXEC dbo.usp_HttpGet @Url = @Url, @ResponseText = @Json OUTPUT, @Success = @Success OUTPUT;

            -- FIX: if the HTTP call failed, do NOT proceed to insert stale/empty
            -- @Json. Instead back off, retry a bounded number of times, and give
            -- up on this currency's remaining pages if failures keep happening,
            -- rather than looping silently on bad data.
            IF @Success = 0
            BEGIN
                SET @ConsecutiveFailures += 1;
                RAISERROR('  -> call failed (%d/%d consecutive failures) for %s page %d. Backing off...',
                           0, 1, @ConsecutiveFailures, @MaxConsecutiveFailures, @Currency, @Page) WITH NOWAIT;

                IF @ConsecutiveFailures >= @MaxConsecutiveFailures
                BEGIN
                    RAISERROR('  -> giving up on remaining %s pages after %d consecutive failures.',
                               0, 1, @Currency, @ConsecutiveFailures) WITH NOWAIT;
                    BREAK;   -- stop paging this currency; move on to the next one
                END

                WAITFOR DELAY '00:00:05';   -- longer backoff after a failure before retrying same page
                CONTINUE;                   -- retry the SAME page, do not advance @Page or insert anything
            END

            SET @ConsecutiveFailures = 0;   -- reset streak after any successful call

            INSERT INTO Payo_Crypto_Market_Staging
                (CoinGeckoId, Symbol, Name, Image, VsCurrency, CurrentPrice, MarketCap, MarketCapRank,
                 TotalVolume, High24h, Low24h, PriceChange24h, PriceChangePercent24h,
                 MarketCapChange24h, MarketCapChangePercent24h, CirculatingSupply, TotalSupply, MaxSupply,
                 Ath, AthChangePercent, AthDate, Atl, AtlChangePercent, AtlDate,
                 SparklineJson, LastUpdatedCoinGecko)
            SELECT
                j.id, UPPER(j.symbol), j.name, j.image, @Currency,
                TRY_CAST(j.current_price AS DECIMAL(38,18)),
                TRY_CAST(j.market_cap AS DECIMAL(38,2)),
                j.market_cap_rank,
                TRY_CAST(j.total_volume AS DECIMAL(38,2)),
                TRY_CAST(j.high_24h AS DECIMAL(38,18)),
                TRY_CAST(j.low_24h AS DECIMAL(38,18)),
                TRY_CAST(j.price_change_24h AS DECIMAL(38,18)),
                TRY_CAST(j.price_change_percentage_24h AS DECIMAL(18,6)),
                TRY_CAST(j.market_cap_change_24h AS DECIMAL(38,2)),
                TRY_CAST(j.market_cap_change_percentage_24h AS DECIMAL(18,6)),
                TRY_CAST(j.circulating_supply AS DECIMAL(38,4)),
                TRY_CAST(j.total_supply AS DECIMAL(38,4)),
                TRY_CAST(j.max_supply AS DECIMAL(38,4)),
                TRY_CAST(j.ath AS DECIMAL(38,18)),
                TRY_CAST(j.ath_change_percentage AS DECIMAL(18,6)),
                j.ath_date,
                TRY_CAST(j.atl AS DECIMAL(38,18)),
                TRY_CAST(j.atl_change_percentage AS DECIMAL(18,6)),
                j.atl_date,
                j.sparkline, j.last_updated
            FROM OPENJSON(@Json)
            WITH (
                id                                NVARCHAR(100)  '$.id',
                symbol                             NVARCHAR(20)   '$.symbol',
                name                               NVARCHAR(200)  '$.name',
                image                              NVARCHAR(500)  '$.image',
                current_price                      FLOAT          '$.current_price',
                market_cap                         FLOAT          '$.market_cap',
                market_cap_rank                    INT            '$.market_cap_rank',
                total_volume                       FLOAT          '$.total_volume',
                high_24h                           FLOAT          '$.high_24h',
                low_24h                             FLOAT          '$.low_24h',
                price_change_24h                   FLOAT          '$.price_change_24h',
                price_change_percentage_24h        FLOAT          '$.price_change_percentage_24h',
                market_cap_change_24h              FLOAT          '$.market_cap_change_24h',
                market_cap_change_percentage_24h   FLOAT          '$.market_cap_change_percentage_24h',
                circulating_supply                 FLOAT          '$.circulating_supply',
                total_supply                       FLOAT          '$.total_supply',
                max_supply                         FLOAT          '$.max_supply',
                ath                                FLOAT          '$.ath',
                ath_change_percentage              FLOAT          '$.ath_change_percentage',
                ath_date                           DATETIME2      '$.ath_date',
                atl                                FLOAT          '$.atl',
                atl_change_percentage              FLOAT          '$.atl_change_percentage',
                atl_date                           DATETIME2      '$.atl_date',
                sparkline                          NVARCHAR(MAX)  '$.sparkline_in_7d.price' AS JSON,
                last_updated                       DATETIME2      '$.last_updated'
            ) j;

            SET @RowsInPage = @@ROWCOUNT;
            RAISERROR('  -> %d rows loaded from %s page %d', 0, 1, @RowsInPage, @Currency, @Page) WITH NOWAIT;
            SET @Page += 1;

            IF @RowsInPage > 0 AND @Page <= @MaxPages
                WAITFOR DELAY @DelaySeconds;   -- rate-limit courtesy pause, configurable via @DelayMs
        END

        FETCH NEXT FROM cur INTO @Currency;
    END

    CLOSE cur;
    DEALLOCATE cur;
END

GO
