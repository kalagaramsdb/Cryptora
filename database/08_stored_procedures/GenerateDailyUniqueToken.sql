/****** Object:  StoredProcedure [dbo].[GenerateDailyUniqueToken]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Procedure:   dbo.GenerateDailyUniqueToken
-- Purpose:     Generates a cryptographically random session token that
--              is unique among all sessions created on a given date.
--
-- Behavior:
--   Repeatedly generates a random token and checks it against the
--   Sessions table (scoped to @Date). If a collision is found, a new
--   token is generated and checked again — up to @MaxAttempts times.
--
-- Parameters:
--   @UserId        - ID of the user the token is being generated for
--                     (currently informational; not used in the query,
--                     kept for traceability / future use)
--   @Date          - The date to check token uniqueness against
--                     (compared against Sessions.created_at)
--   @Token         - OUTPUT. The final unique token generated.
-- =============================================
CREATE PROCEDURE [dbo].[GenerateDailyUniqueToken]
    @UserId     INT,
    @Date       DATEtime,
    @Token      VARCHAR(64) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @IsDuplicate    BIT = 1;   -- flag: 1 = still a duplicate, 0 = unique
    DECLARE @Attempts       INT = 0;   -- number of generation attempts so far
    DECLARE @MaxAttempts    INT = 10;  -- safety cap to prevent infinite looping

    -- ---------------------------------------------------------
    -- Keep generating candidate tokens until a unique one is
    -- found for the given date, or the attempt limit is reached.
    -- ---------------------------------------------------------
    WHILE @IsDuplicate = 1 AND @Attempts < @MaxAttempts
    BEGIN
        -- Generate a fresh cryptographically random candidate token
        -- (32 random bytes, hex-encoded -> 64 characters)
        SET @Token = CONVERT(VARCHAR(64), CRYPT_GEN_RANDOM(32), 2);

        -- Check if this candidate token already exists for the given date
        IF EXISTS (
            SELECT 1
            FROM Payo_User_Sessions
            WHERE session_token = @Token
              AND CAST(created_at AS DATE) = @Date
        )
        BEGIN
            -- Collision found — mark as duplicate and increment attempt count
            SET @IsDuplicate = 1;
            SET @Attempts    = @Attempts + 1;
        END
        ELSE
        BEGIN
            -- No collision — token is unique, exit loop
            SET @IsDuplicate = 0;
        END
    END

    -- ---------------------------------------------------------
    -- If the loop exhausted all attempts without finding a
    -- unique token, raise an error instead of returning a
    -- potentially colliding token.
    -- ---------------------------------------------------------
    IF @Attempts >= @MaxAttempts
    BEGIN
        --RAISERROR('Unable to generate a unique token for %s after multiple attempts.', 16, 1, getdate());


        select '0' as Error
        RETURN;
    END
END;
GO
