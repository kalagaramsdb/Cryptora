/****** Object:  StoredProcedure [dbo].[usp_LoadBinanceKlinesIntoCandles]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_LoadBinanceKlinesIntoCandles]
    @QuoteSuffix            NVARCHAR(10)  = 'USDT',
    @Timeframes              NVARCHAR(200) = '1m,15m,1h,4h,1d,1w',  -- matches Binance interval codes exactly, no mapping needed
    @LimitPerCall            INT           = 200,                   -- candles per call; matches @LookbackCandles default in GetCryptoTimeframeJson
    @MaxSymbols              INT           = 100,                   -- top-N by market cap rank; see note above on rate-limit weight
    @DelayMs                 INT           = 300,                   -- pause between klines calls
    @MaxConsecutiveFailures  INT           = 3                      -- abort the whole run if Binance keeps failing/rate-limiting
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @DelaySeconds VARCHAR(12) = CONVERT(VARCHAR(12), DATEADD(MILLISECOND, @DelayMs, '00:00:00'), 114);

    -- One row per symbol we have a confirmed Binance pair for, capped and
    -- ordered by market cap rank so the highest-value coins get refreshed first
    -- if the run has to stop early on repeated failures.
    DECLARE @Symbols TABLE (Symbol NVARCHAR(50), BinanceSymbolPair NVARCHAR(50));
    INSERT INTO @Symbols (Symbol, BinanceSymbolPair)
    SELECT TOP (@MaxSymbols) Symbol, BinanceSymbolPair
    FROM dbo.Payo_Crypto_Market_Staging
    WHERE VsCurrency = 'usd' AND BinanceSymbolPair IS NOT NULL
    ORDER BY MarketCapRank ASC;

    DECLARE @Symbol NVARCHAR(50), @Pair NVARCHAR(50), @Timeframe VARCHAR(5);
    DECLARE @Url NVARCHAR(4000), @Json NVARCHAR(MAX), @Success BIT;
    DECLARE @ConsecutiveFailures INT;

    DECLARE sym_cur CURSOR LOCAL FAST_FORWARD FOR
        SELECT Symbol, BinanceSymbolPair FROM @Symbols;

    OPEN sym_cur;
    FETCH NEXT FROM sym_cur INTO @Symbol, @Pair;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        DECLARE tf_cur CURSOR LOCAL FAST_FORWARD FOR
            SELECT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Timeframes, ',');
        OPEN tf_cur;
        FETCH NEXT FROM tf_cur INTO @Timeframe;

        SET @ConsecutiveFailures = 0;   -- reset streak per symbol

        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @Url = N'https://api.binance.com/api/v3/klines?symbol=' + @Pair
                     + N'&interval=' + @Timeframe
                     + N'&limit=' + CAST(@LimitPerCall AS NVARCHAR(10));

            EXEC dbo.usp_HttpGet @Url = @Url, @ResponseText = @Json OUTPUT, @Success = @Success OUTPUT;

            IF @Success = 0
            BEGIN
                SET @ConsecutiveFailures += 1;
                RAISERROR('usp_LoadBinanceKlinesIntoCandles: call failed (%d/%d) for %s %s.',
                           0, 1, @ConsecutiveFailures, @MaxConsecutiveFailures, @Pair, @Timeframe) WITH NOWAIT;

                -- Repeated failures almost always mean Binance is rate-limiting
                -- this run, not that one symbol/timeframe is bad - stop the
                -- whole proc rather than burning through the rest of the
                -- symbol list against a limit that's still active.
                IF @ConsecutiveFailures >= @MaxConsecutiveFailures
                BEGIN
                    CLOSE tf_cur; DEALLOCATE tf_cur;
                    CLOSE sym_cur; DEALLOCATE sym_cur;
                    RAISERROR('usp_LoadBinanceKlinesIntoCandles: aborting after %d consecutive failures (likely rate-limited).',
                               16, 1, @ConsecutiveFailures);
                    RETURN;
                END

                FETCH NEXT FROM tf_cur INTO @Timeframe;
                CONTINUE;
            END

            SET @ConsecutiveFailures = 0;

            -- Binance klines come back as an array of arrays (positional, not
            -- named fields):
            --   [ openTime, open, high, low, close, volume, closeTime,
            --     quoteVolume, tradeCount, takerBuyBase, takerBuyQuote, ignore ]
            -- OPENJSON's default schema exposes each outer element as `value`
            -- (the inner array's JSON text); JSON_VALUE with a positional path
            -- ('$[0]', '$[1]', ...) then pulls fields out of it by index.
            ;WITH Parsed AS (
                SELECT
                    TRY_CAST(JSON_VALUE(k.value, '$[0]') AS BIGINT)        AS OpenTimeMs,
                    TRY_CAST(JSON_VALUE(k.value, '$[1]') AS DECIMAL(18,8)) AS OpenPrice,
                    TRY_CAST(JSON_VALUE(k.value, '$[2]') AS DECIMAL(18,8)) AS HighPrice,
                    TRY_CAST(JSON_VALUE(k.value, '$[3]') AS DECIMAL(18,8)) AS LowPrice,
                    TRY_CAST(JSON_VALUE(k.value, '$[4]') AS DECIMAL(18,8)) AS ClosePrice,
                    TRY_CAST(JSON_VALUE(k.value, '$[5]') AS DECIMAL(24,8)) AS Volume,
                    TRY_CAST(JSON_VALUE(k.value, '$[7]') AS DECIMAL(24,8)) AS QuoteVolume
                FROM OPENJSON(@Json) k
            )
            MERGE dbo.Payo_Crypto_Candles AS tgt
            USING (
                SELECT
                    @Symbol    AS Symbol,
                    @Timeframe AS Timeframe,
                    -- epoch-ms -> DATETIME2 without int overflow: split into whole
                    -- seconds (fits in INT for the foreseeable future, same as any
                    -- classic 32-bit unix-time conversion) plus a ms remainder.
                    DATEADD(MILLISECOND, CAST(OpenTimeMs % 1000 AS INT),
                        DATEADD(SECOND, CAST(OpenTimeMs / 1000 AS INT), '1970-01-01')) AS OpenTimeUtc,
                    OpenPrice, HighPrice, LowPrice, ClosePrice, Volume, QuoteVolume
                FROM Parsed
                WHERE OpenTimeMs IS NOT NULL   -- guards a malformed row from breaking the whole batch
            ) AS src
            ON  tgt.Symbol = src.Symbol
            AND tgt.Timeframe = src.Timeframe
            AND tgt.OpenTimeUtc = src.OpenTimeUtc
            WHEN MATCHED THEN
                UPDATE SET
                    HighPrice    = src.HighPrice,
                    LowPrice     = src.LowPrice,
                    ClosePrice   = src.ClosePrice,
                    Volume       = src.Volume,
                    QuoteVolume  = src.QuoteVolume,
                    FetchedAtUtc = SYSUTCDATETIME()
            WHEN NOT MATCHED THEN
                INSERT (Symbol, Timeframe, OpenTimeUtc, OpenPrice, HighPrice, LowPrice, ClosePrice, Volume, QuoteVolume)
                VALUES (src.Symbol, src.Timeframe, src.OpenTimeUtc, src.OpenPrice, src.HighPrice,
                        src.LowPrice, src.ClosePrice, src.Volume, src.QuoteVolume);

            FETCH NEXT FROM tf_cur INTO @Timeframe;

            IF @DelayMs > 0
                WAITFOR DELAY @DelaySeconds;
        END

        CLOSE tf_cur;
        DEALLOCATE tf_cur;

        FETCH NEXT FROM sym_cur INTO @Symbol, @Pair;
    END

    CLOSE sym_cur;
    DEALLOCATE sym_cur;
END
GO
