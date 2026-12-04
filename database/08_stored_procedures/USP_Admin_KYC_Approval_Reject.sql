/****** Object:  StoredProcedure [dbo].[USP_Admin_KYC_Approval_Reject]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================================================
-- Procedure : USP_Admin_KYC_Approval_Reject
-- Purpose   : Allows an authenticated admin to approve or reject a user's
--             submitted KYC document.
--
-- Parameters:
--   @admin_session   Encrypted session token identifying the calling admin.
--   @doc_id           Primary key of the KYC document being actioned.
--   @reponse          'A' = Approve, 'R' = Reject.
--                      (NOTE: kept as-is for backward compatibility;
--                       the correct spelling would be @response.)
--   @reject_reaseon   Free-text reason for rejection. Required when
--                      @reponse = 'R', ignored (forced to 'N.A.') when 'A'.
--                      (NOTE: kept as-is for backward compatibility;
--                       the correct spelling would be @reject_reason.)
--
-- Response shape (always a single JSON object via FOR JSON PATH):
--   Success (Approve/Reject) -> { Status: 200, Message, Token, DocumentId }
--   Validation/Auth error    -> { Status: 400/401/404/409, Message }
--   Unexpected error         -> { Status: 500, Message, ErrorNumber }
--
-- Status code reference:
--   400 - Bad request (missing/invalid input)
--   401 - Unauthorized (bad/expired session, inactive admin)
--   404 - KYC document not found
--   409 - Conflict: document has already been approved or rejected
--   500 - Unhandled SQL exception
-- =============================================================================
CREATE PROCEDURE [dbo].[USP_Admin_KYC_Approval_Reject]
    @admin_session  VARCHAR(MAX),
    @doc_id         BIGINT,
    @reponse        VARCHAR(50),   -- expected values: 'A' (Approve) / 'R' (Reject)
    @reject_reaseon VARCHAR(MAX)
AS
BEGIN
    -- Prevent extra result sets from interfering with SELECT statements.
    SET NOCOUNT ON;

    -- -------------------------------------------------------------------
    -- Local working variables
    -- -------------------------------------------------------------------
    DECLARE @PassPhrase    VARCHAR(100) = 'Key';  -- Passphrase for symmetric decrypt of session_token
    DECLARE @ErrorMsg      VARCHAR(500) = NULL;   -- Validation/auth error message, if any
    DECLARE @StatusCode    INT          = NULL;   -- HTTP-style status code returned alongside @ErrorMsg
    DECLARE @uid           BIGINT       = NULL;   -- Admin id resolved from the session token
    DECLARE @name          VARCHAR(500) = NULL;   -- Admin display name (first + last)
    DECLARE @rows_affected      INT     = 0;      -- Rows affected by the update, confirms doc existed
    DECLARE @current_status_id INT      = NULL;   -- Document's KYC_status_id at the time of the check
                                                   -- (1 = Approved, 3 = Rejected; used to block re-actioning
                                                   --  a document that is already approved/rejected)

    -- Error-handling diagnostics (populated only inside CATCH)
    DECLARE @ErrNumber   INT;
    DECLARE @ErrSeverity INT;
    DECLARE @ErrState    INT;
    DECLARE @ErrLine     INT;
    DECLARE @ErrMessage  NVARCHAR(4000);

    BEGIN TRY

        -- =================================================================
        -- 1. Basic input validation (short-circuits on first failure)
        -- =================================================================
        IF @ErrorMsg IS NULL AND (LTRIM(RTRIM(ISNULL(@admin_session, ''))) = '')
        BEGIN
            SET @ErrorMsg   = 'Session expired';
            SET @StatusCode = 401;   -- Unauthorized: no session token supplied
        END

        IF @ErrorMsg IS NULL AND (@doc_id IS NULL OR @doc_id <= 0)
        BEGIN
            SET @ErrorMsg   = 'Document id is required';
            SET @StatusCode = 400;   -- Bad Request: missing/invalid identifier
        END

        IF @ErrorMsg IS NULL AND (LTRIM(RTRIM(ISNULL(@reponse, ''))) = '')
        BEGIN
            SET @ErrorMsg   = 'Approved/Reject response is required';
            SET @StatusCode = 400;   -- Bad Request: missing required field
        END

        IF @ErrorMsg IS NULL AND (@reponse NOT IN ('A', 'R'))
        BEGIN
            SET @ErrorMsg   = 'Response must be either A (Approve) or R (Reject)';
            SET @StatusCode = 400;   -- Bad Request: invalid enum value
        END

        -- =================================================================
        -- 2. Response-specific validation
        --    Approve  -> reason is not user-supplied, forced to 'N.A.'
        --    Reject   -> reason is mandatory
        -- =================================================================
        IF @ErrorMsg IS NULL
        BEGIN
            IF @reponse = 'A'
            BEGIN
                SET @reject_reaseon = 'N.A.';
            END
            ELSE -- @reponse = 'R'
            BEGIN
                IF LTRIM(RTRIM(ISNULL(@reject_reaseon, ''))) = ''
                BEGIN
                    SET @ErrorMsg   = 'Reason for rejection is required';
                    SET @StatusCode = 400;   -- Bad Request: missing required field
                END
            END
        END

        -- =================================================================
        -- 3. Session / admin authentication
        -- =================================================================
        IF @ErrorMsg IS NULL
        BEGIN
            -- Resolve the admin id by decrypting stored session tokens and
            -- matching against the token presented by the caller.
            SELECT @uid = admin_id
            FROM   Payo_Admin_Sessions WITH (NOLOCK)
            WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_session
              AND  is_active = 'A' and expires_at > GETDATE();

            IF @uid IS NULL
            BEGIN
                SET @ErrorMsg   = 'Session expired';
                SET @StatusCode = 401;   -- Unauthorized: token didn't resolve to an admin
            END
        END

        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @name = first_name + ' ' + last_name
            FROM   Payo_Admins WITH (NOLOCK)
            WHERE  admin_id = @uid;

            IF NOT EXISTS (
                SELECT 1
                FROM   Payo_Admins WITH (NOLOCK)
                WHERE  isActive = 'A'
                  AND  admin_id = @uid
            )
            BEGIN
                SET @ErrorMsg   = 'User not found';
                SET @StatusCode = 401;   -- Unauthorized: admin inactive or missing
            END
        END

        -- =================================================================
        -- 4. Document existence check
        --    Also pulls the current KYC_status_id in the same lookup so we
        --    don't need a second round-trip to the table in step 4b.
        -- =================================================================
        IF @ErrorMsg IS NULL
        BEGIN
            SELECT @current_status_id = KYC_status_id
            FROM   Payo_User_KYC_Documents WITH (NOLOCK)
            WHERE  KYC_doc_id = @doc_id;

            IF @current_status_id IS NULL
            BEGIN
                SET @ErrorMsg   = 'KYC document not found';
                SET @StatusCode = 404;   -- Not Found: doc_id does not exist
            END
        END

        -- =================================================================
        -- 4b. Already-actioned check
        --     A document can only be approved/rejected once. If it has
        --     already been decided, short-circuit with a 409 Conflict
        --     instead of silently re-updating it.
        -- =================================================================
        IF @ErrorMsg IS NULL AND @current_status_id = 1
        BEGIN
            SET @ErrorMsg   = 'KYC document is already approved';
            SET @StatusCode = 409;   -- Conflict: no action taken, already approved
        END

        IF @ErrorMsg IS NULL AND @current_status_id = 3
        BEGIN
            SET @ErrorMsg   = 'KYC document is already rejected';
            SET @StatusCode = 409;   -- Conflict: no action taken, already rejected
        END

        -- =================================================================
        -- Return early if any validation/auth error was set above
        -- =================================================================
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

        -- =================================================================
        -- 5. Perform the approve/reject update
        --    KYC_status_id: 1 = Approved, 3 = Rejected
        -- =================================================================
        BEGIN TRANSACTION;

            IF @reponse = 'A'
            BEGIN
                UPDATE Payo_User_KYC_Documents
                SET    KYC_status_id                = 1,   -- Approved
                       updated_on                    = GETDATE(),
                       approved_rejected_by          = @name,
                       approved_rejected_by_admin_id = @uid,
                       rejection_reason              = @reject_reaseon
                WHERE  KYC_doc_id = @doc_id;

                SET @rows_affected = @@ROWCOUNT;

                SELECT (
                    SELECT
                        200                                   AS Status,
                        'KYC Document Approved Successfully'  AS Message,
                        @admin_session                        AS Token,
                        @doc_id                                AS DocumentId
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;
            END
            ELSE -- @reponse = 'R'
            BEGIN
                UPDATE Payo_User_KYC_Documents
                SET    KYC_status_id                = 3,   -- Rejected
                       updated_on                    = GETDATE(),
                       approved_rejected_by          = @name,
                       approved_rejected_by_admin_id = @uid,
                       rejection_reason              = @reject_reaseon
                WHERE  KYC_doc_id = @doc_id;

                SET @rows_affected = @@ROWCOUNT;

                SELECT (
                    SELECT
                        200                                   AS Status,
                        'KYC Document Rejected Successfully'  AS Message,
                        @admin_session                        AS Token,
                        @doc_id                                AS DocumentId
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;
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

        -- -----------------------------------------------------------------
        -- Failure response (500 Internal Server Error). Any unexpected SQL
        -- exception lands here (e.g. constraint violation, type conversion
        -- error, connectivity issue). Error number/message surfaced for
        -- diagnostics only; consider logging @ErrSeverity/@ErrState/@ErrLine
        -- to a dedicated error table for support triage.
        -- -----------------------------------------------------------------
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
