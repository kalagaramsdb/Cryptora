/****** Object:  StoredProcedure [dbo].[USP_Get_Admin_Bonus_Schemes_Details]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE PROCEDURE [dbo].[USP_Get_Admin_Bonus_Schemes_Details]
    @admin_session VARCHAR(MAX),
    @scheme_name   VARCHAR(200) = NULL,   -- Optional filter: exact scheme name
    @scheme_code   VARCHAR(100) = NULL    -- Optional filter: exact scheme code
AS
BEGIN
    /*=======================================================================
        PROCEDURE : USP_Get_Admin_Bonus_Schemes_Details
        PURPOSE   : Authenticates an admin session, validates optional
                    scheme_name / scheme_code filters, then returns bonus
                    scheme details as JSON via fn_Get_Payo_Bonus_Schemes_JSON.

        RESPONSE SHAPE (all paths):
            { "Status": <int HTTP code>, "Message": <string>, ... }
            OR on success, the JSON payload from the underlying function.

        HTTP STATUS CODES USED:
            200 - Success, data returned
            401 - Unauthenticated / unauthorized (bad or expired session,
                  admin inactive or not found)
            404 - Authenticated OK, but the requested scheme_name/scheme_code
                  does not exist
            500 - Unexpected server/database error

        DESIGN NOTES (normalization):
          - @ErrorMsg / @StatusCode are the single source of truth for the
            response. Each validation step is independent and exits
            immediately via RETURN on failure, so no later step can
            transitively overwrite an earlier, already-determined result.
          - No transaction is used because this procedure is read-only.
          - Filtering logic is NOT duplicated here; it lives in exactly one
            place (fn_Get_Payo_Bonus_Schemes_JSON) and is only referenced.
    =========================================================================*/

    SET NOCOUNT ON;

    -- -----------------------------------------------------------------------
    -- STEP 0: Normalize inputs.
    --         IMPORTANT: blank/whitespace input is normalized to NULL
    --         (NOT to '') using NULLIF. Converting to '' instead of NULL
    --         was the root cause of bug #1 above — it made every
    --         "IS NOT NULL" check true even when no filter was supplied.
    -- -----------------------------------------------------------------------
    SET @admin_session = NULLIF(LTRIM(RTRIM(@admin_session)), '');
    SET @scheme_name    = NULLIF(LTRIM(RTRIM(@scheme_name)), '');
    SET @scheme_code    = NULLIF(LTRIM(RTRIM(@scheme_code)), '');

    -- Passphrase used for symmetric encrypt/decrypt of session tokens.
    -- NOTE: for production, source this from a secure key store /
    -- configuration table rather than hardcoding it in code.
    DECLARE @PassPhrase VARCHAR(100) = 'Key';

    -- Response state (single source of truth — see design notes above)
    DECLARE @ErrorMsg   VARCHAR(500) = NULL;
    DECLARE @StatusCode INT          = NULL;

    -- Resolved admin id from the session token
    DECLARE @uid BIGINT;

    -- JSON payload returned to the caller on success
    DECLARE @JsonResult NVARCHAR(MAX);

    -- Error-handling diagnostics (populated only inside CATCH)
    DECLARE @ErrNumber  INT;
    DECLARE @ErrMessage NVARCHAR(4000);

    BEGIN TRY

        -- ---------------------------------------------------------------
        -- STEP 1: Session token presence check -> 401
        --         An empty/missing session can never authenticate.
        --         Exit immediately so no later block can override this.
        -- ---------------------------------------------------------------
        IF @admin_session IS NULL
        BEGIN
            SELECT (
                SELECT
                    401              AS Status,
                    'Session expired' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ---------------------------------------------------------------
        -- STEP 2: Resolve admin id from the encrypted session token -> 401
        --         if no active session matches.
        -- ---------------------------------------------------------------
        SELECT @uid = admin_id
        FROM   Payo_Admin_Sessions WITH (NOLOCK)
        WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_session
          AND  is_active = 'A';

        IF @uid IS NULL
        BEGIN
            SELECT (
                SELECT
                    401                AS Status,
                    'Session expired'  AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ---------------------------------------------------------------
        -- STEP 3: Confirm the resolved admin is an active user -> 401
        -- ---------------------------------------------------------------
        IF NOT EXISTS (
            SELECT 1
            FROM   Payo_Admins WITH (NOLOCK)
            WHERE  isActive = 'A'
              AND  admin_id = @uid
        )
        BEGIN
            SELECT (
                SELECT
                    401              AS Status,
                    'User not found' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ---------------------------------------------------------------
        -- STEP 4: Validate @scheme_name exists, if supplied -> 404
        --         (checked against the FULL table, not just active rows,
        --         so a genuinely nonexistent name is distinguished from
        --         one that simply happens to be expired/inactive).
        -- ---------------------------------------------------------------
        IF @scheme_name IS NOT NULL
           AND NOT EXISTS (
                SELECT 1
                FROM Payo_Bonus_Schemes WITH (NOLOCK)
                WHERE scheme_name = @scheme_name
           )
        BEGIN
            SELECT (
                SELECT
                    404                    AS Status,
                    'Invalid Scheme Name'  AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ---------------------------------------------------------------
        -- STEP 5: Validate @scheme_code exists, if supplied -> 404
        --         (BUG FIXED: previously checked @scheme_name here
        --         instead of @scheme_code)
        -- ---------------------------------------------------------------
        IF @scheme_code IS NOT NULL
           AND NOT EXISTS (
                SELECT 1
                FROM Payo_Bonus_Schemes WITH (NOLOCK)
                WHERE scheme_code = @scheme_code
           )
        BEGIN
            SELECT (
                SELECT
                    404                    AS Status,
                    'Invalid Scheme Code'  AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;

            RETURN;
        END

        -- ---------------------------------------------------------------
        -- STEP 6: All checks passed -> fetch data (read-only, no
        --         transaction required) and return with 200.
        -- ---------------------------------------------------------------
        SET @JsonResult = dbo.fn_Get_Payo_Bonus_Schemes_JSON(@scheme_name, @scheme_code);

        SELECT (
            SELECT
                200                              AS Status,
                'Success'                        AS Message,
                JSON_QUERY(@JsonResult)          AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH

        -- -----------------------------------------------------------------
        -- Capture diagnostics for any unexpected error (constraint
        -- violation, type conversion error, connectivity issue, etc.)
        -- -----------------------------------------------------------------
        SELECT
            @ErrNumber  = ERROR_NUMBER(),
            @ErrMessage = ERROR_MESSAGE();

        -- ---------------------------------------------------------------
        -- Failure response -> 500 Internal Server Error
        -- ---------------------------------------------------------------
        SELECT (
            SELECT
                500          AS Status,
                @ErrMessage  AS Message,
                @ErrNumber   AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH
END
GO
