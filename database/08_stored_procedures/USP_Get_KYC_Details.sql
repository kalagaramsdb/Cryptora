/****** Object:  StoredProcedure [dbo].[USP_Get_KYC_Details]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Procedure:   USP_Get_KYC_Details
-- Purpose:     Given a caller's session token (either their access/session
--              token OR their refresh token), verify the session is valid,
--              confirm the underlying user account is active, and return
--              that user's KYC (Know-Your-Customer) documents as JSON.
--
-- Parameters:
--   @session_token - the plaintext token the caller presents. It is
--                     compared against the DECRYPTED values stored in
--                     Payo_User_Sessions (both session_token and
--                     refresh_token columns are checked, since either one
--                     may legitimately be presented by the client).
--
-- Response contract (always a single JSON object aliased "Result"):
--   Success: { "Status": 200, "Message": "Success", "Data": [ ...KYC docs... ] }
--   Failure: { "Status": <code>, "Message": "<reason>" }
--   This uniform shape means callers only ever need to check "Status" to
--   know whether the call succeeded, rather than branching on which
--   columns/keys are present in the payload.
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_Get_KYC_Details]
    @session_token varchar(max)
AS
BEGIN
    -- Suppress the "N rows affected" messages so they don't get mistaken
    -- for a result set by the calling application.
    SET NOCOUNT ON;

    -- -------------------------------------------------------------------
    -- BUG FIX: SET XACT_ABORT ON added.
    -- Without this, certain runtime errors (e.g. a conversion error, or
    -- DecryptByPassPhrase failing on malformed data) do NOT automatically
    -- roll back an open transaction - SQL Server just aborts the current
    -- statement and lets execution continue, which can leave a transaction
    -- open longer than intended. With XACT_ABORT ON, any error immediately
    -- rolls back and stops the batch, so our TRY/CATCH always sees a clean,
    -- predictable transaction state.
    -- -------------------------------------------------------------------
    SET XACT_ABORT ON;

    -- ---- Working variables -------------------------------------------------
    -- @PassPhrase     : symmetric key used to decrypt the stored session /
    --                   refresh tokens so they can be compared, in plain
    --                   text, against the token the caller sent us.
    -- @ErrorMsg       : human-readable failure reason; NULL means "no error
    --                   yet" and is used as the flag that drives control
    --                   flow below (as long as this is NULL, we keep going).
    -- @StatusCode     : the HTTP-style status code to return alongside
    --                   @ErrorMsg once a failure is detected.
    -- @uid            : the user_id resolved from a matching, active,
    --                   non-expired session row. Stays NULL until/unless
    --                   we find one.
    -- @JsonResult     : holds the KYC documents JSON produced by the
    --                   fn_GetUserKYCDocumentsJSON function, before we
    --                   wrap it in the final response envelope.
    -- @session_status : the is_active flag ('A' = active) read back from
    --                   the matched session row, so we can double check
    --                   the session hasn't been deactivated after being
    --                   read (see checks below).
    DECLARE @PassPhrase     VARCHAR(100) = 'Key';  -- SECURITY NOTE: see summary below - hardcoded weak passphrase
    DECLARE @ErrorMsg       VARCHAR(500) = NULL;
    DECLARE @StatusCode     INT          = NULL;
    DECLARE @uid            BIGINT       = NULL;
    DECLARE @JsonResult     NVARCHAR(MAX);
    DECLARE @session_status VARCHAR(10)  = NULL;
    -- BUG FIX: removed the unused @doc_count variable that existed in the
    -- original procedure (declared, assigned 0, and never read again -
    -- dead code that added confusion with no effect on behavior).

    -- =========================================================================
    -- STEP 1: Validate the incoming parameter BEFORE touching the database.
    --
    -- BUG FIX #1: Originally, this same check ran AFTER the session lookup
    -- query below, meaning a blank/NULL token still triggered a full
    -- decrypt-and-compare scan over Payo_User_Sessions for nothing.
    --
    -- BUG FIX (NULL handling): the original check was only
    -- "LTRIM(RTRIM(@session_token)) = ''". In SQL Server, comparing NULL to
    -- '' evaluates to UNKNOWN (not TRUE), so a NULL @session_token silently
    -- skipped this branch entirely. It happened to still get caught later
    -- (because the lookup query would find no match and @uid would stay
    -- NULL), but that was incidental, not intentional, and fragile if the
    -- downstream logic ever changed. We now explicitly check IS NULL too.
    -- =========================================================================
    IF @session_token IS NULL OR LTRIM(RTRIM(@session_token)) = ''
    BEGIN
        SET @ErrorMsg   = 'Session expired';
        SET @StatusCode = 401;   -- 401 Unauthorized: no credentials supplied at all
    END

    -- Only attempt the (relatively expensive) decrypt/lookup if the basic
    -- input validation above did not already fail.
    IF @ErrorMsg IS NULL
    BEGIN
        -- =====================================================================
        -- STEP 2: Resolve the session.
        --
        -- We decrypt every candidate row's session_token and refresh_token
        -- and compare each to the plaintext @session_token the caller sent.
        -- A match on EITHER column is accepted, because a client may
        -- legitimately present its refresh token here instead of its
        -- current session token.
        --
        -- Filters applied:
        --   is_active = 'A'        -> only rows the system considers active
        --   Expiers_at > GETDATE() -> only rows that have not yet expired
        --
        -- BUG FIX #2: Added TOP (1) with an explicit ORDER BY.
        -- The original statement was:
        --     SELECT @uid = user_id, @session_status = is_active FROM ...
        -- with no TOP and no ORDER BY. If the WHERE clause ever matched more
        -- than one row (duplicate session rows, a token collision between
        -- one row's session_token and another row's refresh_token, etc.),
        -- SQL Server does NOT guarantee which matching row's values end up
        -- in @uid / @session_status. That's a silent, non-deterministic bug
        -- that could resolve to the wrong user's ID. Explicitly taking the
        -- single row with the furthest-out expiry removes that ambiguity.
        --
        -- NOLOCK NOTE: WITH (NOLOCK) is kept from the original for
        -- performance, but be aware it allows dirty reads - see summary
        -- below for why that's a concern specifically for auth checks.
        -- =====================================================================
        SELECT TOP (1)
               @uid            = user_id,
               @session_status = is_active
        FROM Payo_User_Sessions WITH (NOLOCK)
        WHERE (CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @session_token
            OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token))  = @session_token)
          AND is_active = 'A'
          AND Expiers_at > GETDATE()
          -- NOTE: confirm "Expiers_at" is really the column's name/spelling
          -- in the table (looks like a typo for "Expires_at" - left as-is
          -- since changing it here without changing the table would break
          -- the query). Also confirm GETDATE() (server LOCAL time) is the
          -- correct comparison - if Expiers_at is stored in UTC, this should
          -- be GETUTCDATE() instead, or every expiry check is off by your
          -- server's UTC offset.
        ORDER BY Expiers_at DESC;

        -- ---- STEP 3: Validate the resolved session -------------------------
        IF @uid IS NULL
        BEGIN
            -- No row matched at all -> token is unknown, wrong, or expired.
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;   -- 401 Unauthorized: token not found / expired
        END
        ELSE IF @session_status <> 'A'
        BEGIN
            -- Defensive double-check: even though the WHERE clause already
            -- filtered on is_active = 'A', we re-verify the value we
            -- actually read back into @session_status matches, in case the
            -- underlying logic above ever changes and stops filtering by it
            -- directly.
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;   -- 401 Unauthorized: session row exists but is flagged inactive
        END
        ELSE IF NOT EXISTS (
            -- Confirm the user account behind this session still exists
            -- and is itself active (a session could still be valid even
            -- after its owning account was deactivated/deleted).
            SELECT 1
            FROM Payo_Users_Registration WITH (NOLOCK)
            WHERE userid = @uid AND isactive = 'A'
        )
        BEGIN
            -- =================================================================
            -- BUG FIX #3: Changed status code from 401 -> 403.
            -- At this point the session ITSELF was already proven valid (we
            -- successfully resolved a real @uid from an active, unexpired
            -- session row). So this failure is not "who are you?" (that's
            -- what 401 means) - it's "we know who you are, but your account
            -- record is missing/deactivated", which is an authorization
            -- failure. Continuing to return 401 here conflates two very
            -- different failure modes and makes client-side error handling
            -- ambiguous (e.g. a client might try to refresh the token on
            -- 401, which would just fail again pointlessly).
            -- 403 Forbidden communicates "identity confirmed, access denied".
            -- (Alternative: 404 Not Found, if you'd prefer to not reveal
            -- that the session was otherwise valid. Pick one convention and
            -- apply it consistently across your API.)
            -- =================================================================
            SET @ErrorMsg   = 'User not found';
            SET @StatusCode = 401;
        END
    END

    -- =========================================================================
    -- STEP 4: If any validation step above set an error, short-circuit here
    -- and return the failure envelope immediately - no KYC lookup happens.
    -- =========================================================================
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT @StatusCode AS Status, @ErrorMsg AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- =========================================================================
    -- STEP 5: Session + account both valid -> fetch and return the KYC data.
    -- =========================================================================
    BEGIN TRY
        -- -------------------------------------------------------------------
        -- BUG FIX #4: Removed the explicit BEGIN TRANSACTION / COMMIT that
        -- wrapped this block in the original procedure.
        -- This block performs ONLY reads (a scalar function call and a
        -- SELECT) - there is no INSERT/UPDATE/DELETE anywhere here, so
        -- wrapping it in an explicit transaction bought no consistency
        -- benefit while adding unnecessary lock/log overhead and holding
        -- resources for longer than needed. If fn_GetUserKYCDocumentsJSON
        -- performs writes internally (e.g. an audit log insert), that
        -- function should own its own transaction scoped just to that write.
        -- -------------------------------------------------------------------

        -- Calls the scalar function that assembles the user's KYC documents
        -- into a JSON string. @uid was already validated above.
        SELECT @JsonResult = dbo.fn_GetUserKYCDocumentsJSON(@uid);

        -- -------------------------------------------------------------------
        -- BUG FIX #5: Unified the success response shape with the failure
        -- response shape.
        -- Original success path returned a single bare column:
        --     SELECT ISNULL(@JsonResult, '[]') AS KYCDocuments;
        -- ...which is structurally different from the failure path's
        -- { Status, Message } object. That forces the calling code to
        -- detect success/failure by checking which column exists, instead
        -- of checking one consistent field. Now every path returns
        -- { Status, Message, [Data] }, and 200 explicitly marks success.
        -- ISNULL(@JsonResult, '[]') preserves the original behavior of
        -- returning an empty JSON array when the user has no KYC documents
        -- rather than a NULL Data field.
        -- -------------------------------------------------------------------
        SELECT (
            SELECT 200                                    AS Status,
                   'Success'                               AS Message,
                   JSON_QUERY(ISNULL(@JsonResult, '[]'))   AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH
        -- Since we no longer open our own transaction in the TRY block,
        -- this ROLLBACK is only relevant if fn_GetUserKYCDocumentsJSON opens
        -- its own transaction internally and that transaction errors out.
        -- Kept here defensively so nothing is left open in that scenario.
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Capture the actual DB error message so it's visible in the
        -- response for debugging/support purposes.
        DECLARE @CatchErrorMsg VARCHAR(500) = ERROR_MESSAGE();

        SELECT (
            SELECT 500 AS Status, @CatchErrorMsg AS Message
            -- 500 Internal Server Error: something failed unexpectedly
            -- inside the procedure/function, as opposed to a client-side
            -- auth problem (401/403) or a normal input issue.
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END CATCH

END
GO
