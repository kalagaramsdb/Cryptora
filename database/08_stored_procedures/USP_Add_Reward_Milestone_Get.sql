/****** Object:  StoredProcedure [dbo].[USP_Add_Reward_Milestone_Get]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Author:       Venkata Ramana
-- Created by:   Venkata Ramana
-- Create date:  2026-09-11
-- Modified by:  Venkata Ramana
-- Modified date: 2026-09-11
-- Description:  Validates an admin session token and, if valid, returns
--               the current Payo reward milestone configuration.
--
-- Parameters:
--   @admin_token  VARCHAR(MAX)  Encrypted session token issued at login.
--
-- Returns (JSON):
--   { "StatusCode": <int>, "Message": <string>, "Data": <object|array|null> }
--
-- HTTP-style status codes used:
--   200  OK                      - Success, data returned
--   400  Bad Request             - Missing/empty token
--   401  Unauthorized            - Token invalid, expired, or inactive
--   500  Internal Server Error   - Unhandled exception
--
-- Change log:
--   2026-09-11  Venkata Ramana  Initial hardened version:
--                 - Fixed: config function previously executed even when
--                   auth failed (ran unconditionally, outside the IF block).
--                 - Fixed: NULL @admin_token bypassed the empty-string
--                   check (NULL = '' evaluates to UNKNOWN, not TRUE).
--                 - Fixed: trailing SELECT still had unresolved template
--                   placeholders (<@Param1,...>) causing a syntax error.
--                 - Fixed: procedure never returned anything to the
--                   caller on the error path.
--                 - Added TRY/CATCH with BEGIN/COMMIT/ROLLBACK TRAN.
--                 - Added standardized JSON response envelope.
--                 - Replaced NOLOCK (dirty-read risk on a security-
--                   sensitive session table) with READCOMMITTED.
--                 - Corrected comment spelling ("Insert statements..."
--                   placeholder removed; general typo cleanup).
--
-- Normalization note (BCNF):
--   Payo_Admin_Sessions is assumed to hold (session_token [key],
--   admin_id, is_active, expires_at). Every non-key attribute here
--   depends only on session_token (the whole key), and session_token
--   is the sole candidate key, so this shape satisfies BCNF as long as
--   admin-level attributes (name, email, role, etc.) are NOT also
--   stored on this table — those belong on Payo_Admin and should be
--   joined by admin_id, not duplicated here. If any such attributes
--   currently live on Payo_Admin_Sessions, they should be moved out
--   to eliminate the transitive dependency and restore BCNF.
--
-- Security note:
--   The passphrase used for DecryptByPassPhrase is currently a literal
--   ('Key'). This should be moved to a managed secret (e.g. Azure Key
--   Vault-backed certificate, or SYMMETRIC KEY protected by a
--   certificate) rather than living in source as plain text.
-- =============================================
CREATE PROCEDURE [dbo].[USP_Add_Reward_Milestone_Get]
    @admin_token VARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @PassPhrase VARCHAR(100) = 'Key';  -- TODO: move to a managed key/certificate, not a literal
    DECLARE @ErrorMsg   VARCHAR(500) = NULL;
    DECLARE @StatusCode INT          = NULL;
    DECLARE @AdminId    BIGINT       = NULL;

    -- Bug fix: NULL @admin_token previously slipped past this check
    -- because `NULL = ''` evaluates to UNKNOWN, not TRUE.
    IF @admin_token IS NULL OR LTRIM(RTRIM(@admin_token)) = ''
    BEGIN
        SET @StatusCode = 400;   -- 400 Bad Request: no session token supplied
        SET @ErrorMsg   = 'Session token is required.';
    END

    BEGIN TRY

        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @AdminId = admin_id
            FROM   Payo_Admin_Sessions WITH (READCOMMITTED)
            WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_token
              AND  is_active  = 'A'
              AND  expires_at > GETDATE();

            IF @AdminId IS NULL
            BEGIN
                SET @StatusCode = 401;   -- 401 Unauthorized: token invalid, inactive, or expired
                SET @ErrorMsg   = 'Session expired. Please login again.';
            END
        END

        -- Bug fix: this used to run unconditionally, before the auth
        -- check even completed, leaking config data on failed auth.
        IF @ErrorMsg IS NULL
        BEGIN
            BEGIN TRAN;

            DECLARE @ConfigJson NVARCHAR(MAX) = dbo.fn_GetPayoRewardMilestoneConfig();

            COMMIT TRAN;

            SET @StatusCode = 200;

            SELECT
                @StatusCode                AS StatusCode,
                'Success'                  AS Message,
                JSON_QUERY(@ConfigJson)     AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
        END
        ELSE
        BEGIN
            -- Bug fix: previously nothing was returned to the caller
            -- on the error path.
            SELECT
                @StatusCode AS StatusCode,
                @ErrorMsg   AS Message,
                CAST(NULL AS NVARCHAR(MAX)) AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
        END

    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRAN;

        SELECT
            500                        AS StatusCode,   -- 500 Internal Server Error
            ERROR_MESSAGE()            AS Message,
            CAST(NULL AS NVARCHAR(MAX)) AS Data
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER;
    END CATCH
END
GO
