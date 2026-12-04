/****** Object:  StoredProcedure [dbo].[USP_Get_Reward_Details]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Author:       Venkata Ramana
-- Created:      2026-09-17
-- Modified By:  Venkata Ramana
-- Modified:     2026-09-17
-- Description:  Returns Payo Reward Milestone configuration data for an
--               authenticated Super Admin session. If @milestone_id = 0
--               (default), all active milestones are returned; otherwise
--               only the matching milestone record is returned.
--
-- Returns:      JSON object -> { StatusCode, Message, Data }
--
-- Change Log:
--   1. [BUG FIX] @milestone_id is now passed into
--      dbo.ufn_GetPayoRewardMilestonesJsonAdmin(@milestone_id) so
--      filtering actually takes effect.
--   2. [BUG FIX] Original BEGIN TRAN...COMMIT TRAN had no error handling.
--      Wrapped in TRY/CATCH with ROLLBACK on error; SET XACT_ABORT ON
--      added so any run-time error auto-rolls back instead of leaving an
--      orphaned transaction.
--   3. [BUG FIX] Added 404 path — requesting a specific milestone_id that
--      doesn't exist previously returned 200 with empty data.
--   4. [BUG FIX] Super Admin check previously ran unconditionally, even
--      when @AdminId was NULL (expired/invalid session). Since
--      admin_id = NULL never matches, NOT EXISTS was always TRUE in that
--      case too, silently overwriting the 401 "Session expired" message
--      with "Only Super Admin can access this." Now nested inside
--      ELSE IF so it only evaluates once a valid @AdminId is resolved.
--   5. [BUG FIX] Super Admin failure now returns 403 Forbidden instead of
--      401 Unauthorized — the caller IS authenticated (valid session),
--      just not authorized for this action. 401 is reserved for
--      missing/invalid/expired tokens.
--   6. [CLEANUP] Removed unused, unassigned variable @adminuid.
--   7. [ENHANCEMENT] Added 500 path via CATCH, returning ERROR_MESSAGE()
--      instead of crashing the caller with an unhandled exception.
--   8. [ENHANCEMENT] Added validation for negative @milestone_id.
--   9. [NOTE] Passphrase is still a hardcoded literal ('Key') — flagged as
--      a security risk; needs a managed key/certificate, not fixed here.
--   10.[NOTE] Payo_Currencies.currancy_name is misspelled at the schema
--      level; output alias (MilestoneCurrency) already corrects it for
--      callers, so no functional impact — a proper fix needs sp_rename +
--      dependency review, out of scope for this proc.
-- =============================================
CREATE PROCEDURE [dbo].[USP_Get_Reward_Details]
    @admin_token   VARCHAR(MAX),
    @milestone_id  BIGINT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @PassPhrase   VARCHAR(100)  = 'Key';  -- TODO: move to a managed key/certificate, not a literal
    DECLARE @ErrorMsg     VARCHAR(500)  = NULL;
    DECLARE @StatusCode   INT           = NULL;
    DECLARE @AdminId      BIGINT        = NULL;
    DECLARE @DataJson     NVARCHAR(MAX) = NULL;

    -- -----------------------------------------
    -- 1. Validate input: session token required
    -- -----------------------------------------
    IF @admin_token IS NULL OR LTRIM(RTRIM(@admin_token)) = ''
    BEGIN
        SET @StatusCode = 400;  -- 400 Bad Request: no session token supplied
        SET @ErrorMsg   = 'Session token is required.';
    END

    -- -----------------------------------------
    -- 2. Validate input: milestone_id cannot be negative
    -- -----------------------------------------
    IF @ErrorMsg IS NULL AND @milestone_id < 0
    BEGIN
        SET @StatusCode = 400;  -- 400 Bad Request: invalid milestone id
        SET @ErrorMsg   = 'MilestoneId cannot be negative.';
    END

    -- -----------------------------------------
    -- 3. Authenticate admin session + authorize Super Admin role
    -- -----------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT @AdminId = admin_id
        FROM   dbo.Payo_Admin_Sessions WITH (READCOMMITTED)
        WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_token
          AND  is_active  = 'A'
          AND  expires_at > GETDATE();

        IF @AdminId IS NULL
        BEGIN
            -- Token missing/invalid/inactive/expired -> not authenticated
            SET @StatusCode = 401;  -- 401 Unauthorized
            SET @ErrorMsg   = 'Session expired. Please login again.';
        END
        ELSE IF NOT EXISTS (
            SELECT 1
            FROM   dbo.Payo_Admins WITH (NOLOCK)
            WHERE  admin_id   = @AdminId
              AND  admin_uid  = 'sa'
              AND  isActive   = 'A'
        )
        BEGIN
            -- Authenticated, but caller does not hold the Super Admin role -> not authorized
            SET @StatusCode = 403;  -- 403 Forbidden
            SET @ErrorMsg   = 'Only Super Admin can access this.';
        END
    END

    -- -----------------------------------------
    -- 4. Fetch milestone data (only if auth + authz passed)
    -- -----------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        BEGIN TRY
            BEGIN TRAN;

            SET @DataJson = dbo.ufn_GetPayoRewardMilestonesJsonAdmin(@milestone_id);

            COMMIT TRAN;

            IF @milestone_id <> 0 AND @DataJson IS NULL
            BEGIN
                -- A specific milestone_id was requested but no active
                -- milestone matched it
                SET @StatusCode = 404;  -- 404 Not Found
                SET @ErrorMsg   = 'Milestone not found.';
            END
            ELSE
            BEGIN
                SET @StatusCode = 200;  -- 200 OK
            END
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0
                ROLLBACK TRAN;

            SET @StatusCode = 500;  -- 500 Internal Server Error
            SET @ErrorMsg   = ERROR_MESSAGE();
            SET @DataJson   = NULL;
        END CATCH
    END

    -- -----------------------------------------
    -- 5. Single, consistent response envelope
    -- -----------------------------------------
    SELECT
        @StatusCode                        AS StatusCode,
        ISNULL(@ErrorMsg, 'Success')       AS Message,
        JSON_QUERY(@DataJson)              AS Data
    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
END
GO
