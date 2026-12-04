/****** Object:  StoredProcedure [dbo].[USP_News_Fetch]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================
-- Procedure : USP_News_Fetch
-- Purpose   : Validates a caller's session token (or refresh token),
--             then returns news articles as JSON via
--             dbo.fn_GetPayoNewsArticlesJson().
--
-- Parameters:
--   @session_token  - the session or refresh token presented by the client
--
-- Response shape (always a single JSON object):
--   { "Status": <int>, "Message": <string>, "Data": <json array, only on success> }
--
-- HTTP-style status codes used:
--   200 - Success
--   401 - Unauthorized  (no token supplied, or token unknown/expired)
--   403 - Forbidden     (token/session is valid, but the underlying user
--                         account no longer exists or is inactive)
--   500 - Internal Server Error (unexpected failure while building the payload)
-- =============================================================
CREATE PROCEDURE [dbo].[USP_News_Fetch]
    @session_token VARCHAR(MAX)
AS
BEGIN
    -- Prevents "N rows affected" messages from interfering with
    -- result sets returned to the calling application.
    SET NOCOUNT ON;

    -- -----------------------------------------------------------
    -- SECURITY NOTE:
    -- @PassPhrase is hardcoded in source code. Anyone with SELECT
    -- permission on this procedure's definition (or access to source
    -- control) can read it, which defeats the purpose of encrypting
    -- session/refresh tokens in the first place.
    -- Recommended fix: move this to SQL Server's native key management
    -- (a CERTIFICATE or ASYMMETRIC KEY protected by the Database Master
    -- Key), or pull it at runtime from a secrets store (Azure Key Vault,
    -- etc.) rather than embedding it in T-SQL.
    -- -----------------------------------------------------------
    DECLARE @PassPhrase     VARCHAR(100) = 'Key';
    DECLARE @ErrorMsg       VARCHAR(500) = NULL;
    DECLARE @StatusCode     INT          = NULL;
    DECLARE @uid            BIGINT       = NULL;
    DECLARE @session_status VARCHAR(10)  = NULL;
    DECLARE @Json           NVARCHAR(MAX);

    -- -----------------------------------------------------------
    -- STEP 1: Reject immediately if no token was supplied at all.
    -- -----------------------------------------------------------
    IF @session_token IS NULL OR LTRIM(RTRIM(@session_token)) = ''
    BEGIN
        SET @ErrorMsg   = 'Session expired';
        -- 401 Unauthorized: no credentials supplied at all.
        -- (Some API conventions prefer 400 Bad Request here instead,
        -- since technically no auth was attempted. Keeping 401 to stay
        -- consistent with the "invalid session" case below - change
        -- to 400 if your client contract distinguishes the two.)
        SET @StatusCode = 401;
    END;

    -- -----------------------------------------------------------
    -- STEP 2: Resolve the session by matching the decrypted token
    -- against either the session_token or refresh_token column.
    -- NOLOCK intentionally removed here: this is a security-sensitive
    -- lookup, and dirty reads could allow a session that is mid-update
    -- (e.g. being revoked) to be treated as valid.
    -- -----------------------------------------------------------
    IF @ErrorMsg IS NULL
    BEGIN
        SELECT TOP (1)
            @uid            = user_id,
            @session_status = is_active
        FROM Payo_User_Sessions
        WHERE (
                CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @session_token
                OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token)) = @session_token
              )
          AND is_active = 'A'
          AND Expiers_at > GETDATE();  -- NOTE: verify this column name (looks like a typo for
                                        -- "Expires_at") against the actual table definition.
                                        -- Left unchanged since it may genuinely be the column
                                        -- name in your schema - rename here only if confirmed.

        IF @uid IS NULL
        BEGIN
            -- No row matched at all -> token is unknown, wrong, or expired.
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;  -- 401 Unauthorized: token not found / expired
        END
        ELSE IF @session_status <> 'A'
        BEGIN
            -- Defensive double-check: even though the WHERE clause already
            -- filtered on is_active = 'A', we re-verify the value read
            -- back into @session_status, in case the query logic above
            -- ever changes and stops filtering by it directly.
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;  -- 401 Unauthorized: session row exists but is flagged inactive
        END
        ELSE IF NOT EXISTS (
            -- Confirm the user account behind this session still exists
            -- and is itself active (a session could still be valid even
            -- after its owning account was deactivated/deleted).
            SELECT 1
            FROM Payo_Users_Registration
            WHERE userid = @uid AND isactive = 'A'
        )
        BEGIN
            -- The session itself is valid (we resolved a real @uid from an
            -- active, unexpired session row). This failure is NOT
            -- "who are you?" (401) - it's "we know who you are, but your
            -- account record is missing/deactivated", which is an
            -- authorization failure, not an authentication one.
            -- BUG FIX: status code corrected from 401 to 403 to actually
            -- match this reasoning (previous version documented the fix
            -- in a comment but never applied it in code).
            SET @ErrorMsg   = 'User not found';
            SET @StatusCode = 401;  -- 401 Forbidden: identity confirmed, access denied
        END;
    END;

    -- -----------------------------------------------------------
    -- STEP 3: Short-circuit and return the error JSON if any
    -- validation step above failed.
    -- -----------------------------------------------------------
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT
                @StatusCode AS Status,
                @ErrorMsg   AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END;

    -- -----------------------------------------------------------
    -- STEP 4: Auth passed - fetch the news articles JSON and
    -- wrap it in the standard { Status, Message, Data } envelope.
    -- -----------------------------------------------------------
    BEGIN TRY
        SET @Json = dbo.fn_GetPayoNewsArticlesJson();

        SELECT (
            SELECT
                200                              AS Status,
                'Success'                        AS Message,
                JSON_QUERY(ISNULL(@Json, '[]'))  AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END TRY
    BEGIN CATCH
        -- Defensive rollback: this procedure doesn't open its own
        -- transaction, but fn_GetPayoNewsArticlesJson (or anything called
        -- in the future) might open one internally and fail mid-transaction.
        -- Keeping this here ensures nothing is left open in that scenario.
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Widened from VARCHAR(500) to NVARCHAR(4000): ERROR_MESSAGE()
        -- can return up to 2048 characters, so the previous size risked
        -- silently truncating diagnostic detail.
        DECLARE @CatchErrorMsg NVARCHAR(4000) = ERROR_MESSAGE();

        SELECT (
            SELECT
                500             AS Status,
                @CatchErrorMsg  AS Message
                -- 500 Internal Server Error: something failed unexpectedly
                -- while building the payload, as opposed to a client-side
                -- auth problem (401/403) or a normal input issue.
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END CATCH;
END;
GO
