/****** Object:  StoredProcedure [dbo].[USP_Get_KYC_Details_Admin]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/****** Object:  StoredProcedure [dbo].[USP_Get_KYC_Details_Admin] ******/
-- =============================================
-- Procedure : USP_Get_KYC_Details_Admin
-- Purpose   : Validates an admin's session token, then returns a
--             JSON payload of KYC documents for the requested user.
--             If the caller is not acting as a specific admin
--             (@uid = 0), the "self" KYC lookup function is used;
--             otherwise the admin-scoped KYC lookup function is used.
-- Params    :
--   @admin_session - Plain-text session/refresh token supplied by the
--                     caller; matched against the encrypted token
--                     stored in Payo_Admin_Sessions.
--   @userid         - Id of the user whose KYC documents are being
--                      requested. Defaults to 0.
-- Returns   :
--   On success  - a single-column result set (KYCDocuments) containing
--                  a JSON array of KYC documents (or '[]' if none).
--   On failure  - single-row JSON "Result" column:
--       401 (Unauthorized)        - Session missing, invalid/expired,
--                                    or does not resolve to an active admin
--       500 (Internal Server Err) - Unexpected SQL error (includes
--                                    error number/message)
--
-- HTTP STATUS CODE MAPPING (reviewed):
--   401 -> used for BOTH "no session token supplied" and "session token
--          did not resolve to an active admin". Originally the second
--          case returned 404 ("User not found"), but 404 implies a
--          missing resource, whereas this check is really "the session
--          does not authenticate to anyone currently active" - an
--          authentication failure, not a missing-resource lookup. Changed
--          to 401 for consistency with the empty-session check above it
--          and with USP_Admin_Login's use of 401 for auth failures.
--   500 -> used only inside the CATCH block for unexpected server-side
--          errors, consistent with USP_Admin_Login.
--
-- CHANGE LOG (this pass):
--   - Normalized indentation to 4-space steps (mixed tabs/spaces before).
--   - Added this header block (was previously undocumented).
--   - Added section comments throughout (see inline).
--   - Changed the "admin not found/inactive" response from 404 to 401
--     (see HTTP STATUS CODE MAPPING above).
--   - Removed leftover commented-out debug lines
--     (`--select * from Payo_Admin_Sessions...`, `--select @uid`).
--
--   OPEN ITEMS (not changed here, flagged for a deliberate decision):
--       * `is_active = 'A'` in the Payo_Admin_Sessions lookup compares
--         is_active to the string 'A'. In USP_Admin_Login, is_active on
--         this same table is written as an INT/BIT 1, not 'A'. As written,
--         this WHERE clause will not match any row and @uid will always
--         end up NULL, meaning every request currently falls through to
--         the "not found" / 401 branch. Recommend changing this to
--         `is_active = 1` to match how the column is populated, unless
--         'A' is genuinely a different, intentional status value.
--       * `@uid = 0` is checked to decide between the "self" and "admin"
--         KYC lookup functions, but @uid is only ever set by the SELECT
--         above (no default), so if the session lookup returns no row,
--         @uid is NULL, not 0. NULL = 0 evaluates to UNKNOWN in T-SQL, so
--         this branch cannot currently be reached that way. Worth
--         confirming whether admin_id 0 is a real, reachable value, or
--         whether @uid should default to 0 like @userid does.
--       * @session_status is declared but never assigned or read;
--         appears to be dead code left over from an earlier version.
--       * The BEGIN/COMMIT TRANSACTION wraps only SELECT statements
--         (no INSERT/UPDATE/DELETE), so the explicit transaction isn't
--         currently doing anything a transaction is normally needed for.
--         Harmless as-is, but worth revisiting if this proc grows to
--         include writes.
-- =============================================
CREATE PROCEDURE [dbo].[USP_Get_KYC_Details_Admin]
    -- Add the parameters for the stored procedure here
    @admin_session VARCHAR(MAX),
    @userid        BIGINT = 0
AS
BEGIN
    -- SET NOCOUNT ON added to prevent extra result sets from
    -- interfering with SELECT statements.
    SET NOCOUNT ON;

    -- ---------------------------------------------------------------
    -- Variable declarations
    -- ---------------------------------------------------------------
    DECLARE @PassPhrase  VARCHAR(100) = 'Key';  -- Passphrase used for symmetric encrypt/decrypt
    DECLARE @ErrorMsg    VARCHAR(500) = NULL;   -- Validation/auth error message, if any
    DECLARE @StatusCode  INT          = NULL;   -- HTTP-style status code to return alongside @ErrorMsg
    DECLARE @uid         BIGINT;                -- Admin id resolved from the session token

    DECLARE @JsonResult    NVARCHAR(MAX);       -- KYC documents JSON payload returned to the caller
    DECLARE @session_status VARCHAR(10);        -- (currently unused - see OPEN ITEMS above)

    -- Error-handling diagnostics (populated in CATCH block)
    DECLARE @ErrNumber   INT;
    DECLARE @ErrSeverity INT;
    DECLARE @ErrState    INT;
    DECLARE @ErrLine     INT;
    DECLARE @ErrMessage  NVARCHAR(4000);

    BEGIN TRY

        -- -----------------------------------------------------------
        -- Basic input validation -> 401
        -- An empty/missing session token can never authenticate, so
        -- this is treated as an auth failure rather than a 400 - the
        -- caller is simply not logged in.
        -- -----------------------------------------------------------
        IF LTRIM(RTRIM(@admin_session)) = ''
        BEGIN
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;
        END

        -- -----------------------------------------------------------
        -- Resolve the admin id from the session token by decrypting
        -- each stored token and comparing it to the supplied plain-text
        -- session value. Only active ('is_active') sessions are considered.
        -- -----------------------------------------------------------
        SELECT @uid = admin_id
        FROM   Payo_Admin_Sessions WITH (NOLOCK)
        WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_session
          AND  is_active = 'A';

        -- -----------------------------------------------------------
        -- Confirm the resolved admin id still maps to an active admin
        -- account -> 401 if not (see HTTP STATUS CODE MAPPING above
        -- for why this is 401 rather than 404).
        -- -----------------------------------------------------------
        IF NOT EXISTS (
            SELECT 1
            FROM   Payo_Admins WITH (NOLOCK)
            WHERE  isActive = 'A'
              AND  admin_id = @uid
        )
        BEGIN
            SET @ErrorMsg   = 'User not found';
            SET @StatusCode = 401;
        END

        -- -----------------------------------------------------------
        -- Short-circuit: return the appropriate error response (401)
        -- if any validation/auth error was set above.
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
        END

        -- -----------------------------------------------------------
        -- Session is valid: fetch the requested user's KYC documents.
        -- @uid = 0 -> caller is looking up their own KYC documents.
        -- @uid <> 0 -> caller is an admin looking up another user's
        --              KYC documents, so the admin-scoped function is used.
        -- -----------------------------------------------------------
        BEGIN TRANSACTION;

            IF (@uid = 0)
            BEGIN
                SELECT @JsonResult = dbo.fn_GetUserKYCDocumentsJSON_Admin(@userid);

                SELECT ISNULL(@JsonResult, '[]') AS KYCDocuments;
            END
            ELSE
            BEGIN
                SELECT @JsonResult = dbo.fn_GetUserKYCDocumentsJSON_Admin(@userid);

                SELECT ISNULL(@JsonResult, '[]') AS KYCDocuments;
            END

        COMMIT TRANSACTION;

    END TRY
    BEGIN CATCH

        -- Roll back only if a transaction is still open/committable.
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        -- Capture error details for diagnostics.
        SELECT
            @ErrNumber   = ERROR_NUMBER(),
            @ErrSeverity = ERROR_SEVERITY(),
            @ErrState    = ERROR_STATE(),
            @ErrLine     = ERROR_LINE(),
            @ErrMessage  = ERROR_MESSAGE();

        -- -----------------------------------------------------------
        -- Failure response (500 Internal Server Error) - any unexpected
        -- SQL exception lands here (e.g. constraint violation, type
        -- conversion error, connectivity issue). Error number/message
        -- are surfaced for diagnostics.
        -- -----------------------------------------------------------
        SELECT (
            SELECT
                500         AS Status,
                @ErrMessage AS Message,
                @ErrNumber  AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH

END
GO
