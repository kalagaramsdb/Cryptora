/****** Object:  StoredProcedure [dbo].[USP_KYC_Documents_Upload]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
-- =============================================
-- Procedure : USP_KYC_Documents_Upload
-- Purpose   : Validates input and inserts a new KYC document record for a
--             user, or updates the existing one for that (user, doc_type)
--             pair if it already exists (upsert).
--
--             Re-upload gate: if an existing document for this
--             (user, doc_type) is already Under Review (0), Approved (1),
--             or In Progress (2), the upload is rejected with an error.
--             Only a Rejected (3) document can be re-uploaded/updated.
--
-- Params    :
--   @session_token - Session/refresh token (string) identifying the caller.
--                     Compared against the *decrypted* session_token /
--                     refresh_token columns in Payo_User_Sessions.
--   @doc_type       - Type of KYC document being uploaded (e.g. PAN, AADHAR).
--   @front_img      - URL of the front image of the document. Required.
--   @back_img       - URL of the back image of the document (optional;
--                      defaults to 'N.A.' when not supplied or NULL).
-- Returns   : Single-row JSON object { Status, Message, ... } describing
--             the outcome.
--             Status codes:
--                200 - Success (document inserted or updated)
--                400 - Validation error (missing/invalid input), or
--                      document already Approved / Under Review / In Progress
--                401 - Session expired / invalid or inactive session token
--                404 - User not found or inactive
--                500 - Unhandled server error (see CATCH block)
-- KYC_status_id map:
--     0 = Under Review
--     1 = Approved
--     2 = In Progress
--     3 = Rejected
--
-- BUGFIX (this revision): @back_img was previously left un-sanitized and
-- checked via "ELSE IF @back_img = ''". In T-SQL, NULL = '' evaluates to
-- NULL (not TRUE), so a caller passing @back_img = NULL would skip the
-- default entirely and NULL would be written to back_end_image_url
-- instead of 'N.A.'. Fixed by sanitizing @back_img up front (same as the
-- other three params) so the later '' comparison is always well-defined.
-- =============================================
CREATE PROCEDURE [dbo].[USP_KYC_Documents_Upload]
    @session_token  VARCHAR(MAX),
    @doc_type       VARCHAR(500),
    @front_img      VARCHAR(MAX),
    @back_img       VARCHAR(MAX)
AS
BEGIN
    -- Prevents extra result sets from interfering with SELECT statements
    SET NOCOUNT ON;

    -- ---------------------------------------------
    -- Input sanitation: trim whitespace, default NULLs to empty string.
    -- All four params are sanitized here up front (see BUGFIX note above
    -- re: @back_img) so every later string comparison against '' behaves
    -- consistently regardless of whether the caller passed NULL or ''.
    -- @session_token is a plain VARCHAR (not varbinary) - it is compared
    -- against the decrypted values of Payo_User_Sessions.session_token /
    -- refresh_token below, so no CONVERT is needed here.
    -- ---------------------------------------------
    SET @session_token = LTRIM(RTRIM(ISNULL(@session_token, '')));
    SET @doc_type       = LTRIM(RTRIM(ISNULL(@doc_type, '')));
    SET @front_img      = LTRIM(RTRIM(ISNULL(@front_img, '')));
    SET @back_img        = LTRIM(RTRIM(ISNULL(@back_img, '')));

    -- SECURITY NOTE: this passphrase is hardcoded in source. It should be
    -- pulled from a secure config / key vault instead of being embedded
    -- in the procedure body. Left unchanged here because changing it
    -- would break decryption of tokens encrypted with the current value -
    -- needs to be coordinated with whatever code encrypts these tokens.
    DECLARE @PassPhrase   VARCHAR(100) = 'Key';

    DECLARE @ErrorMsg           VARCHAR(500) = NULL;
    DECLARE @StatusCode         INT          = NULL;
    DECLARE @uid                BIGINT;
    DECLARE @doc_count          INT          = 0;
    DECLARE @existing_status_id INT          = NULL;

    -- ---------------------------------------------
    -- Resolve the user from an active session.
    -- Parentheses around the (session_token OR refresh_token) pair are
    -- required - without them, "OR ... AND ..." lets a matching
    -- session_token bypass the is_active check entirely (operator
    -- precedence bug).
    -- ---------------------------------------------
    SELECT @uid = user_id
    FROM Payo_User_Sessions WITH (NOLOCK)
    WHERE (
              CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @session_token
           OR CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, refresh_token))  = @session_token
          )
      AND is_active = 'A' AND Expiers_at > GETDATE();

    -- ---------------------------------------------
    -- Validation checks (evaluated in order; first failure wins).
    -- ---------------------------------------------
    IF DATALENGTH(@session_token) = 0
    BEGIN
        SET @ErrorMsg   = 'Session expired';
        SET @StatusCode = 401;
    END
    ELSE IF @uid IS NULL
    BEGIN
        -- Token didn't match any active session
        SET @ErrorMsg   = 'Session expired';
        SET @StatusCode = 401;
    END
    ELSE IF @doc_type = ''
    BEGIN
        SET @ErrorMsg   = 'Provide document type';
        SET @StatusCode = 400;
    END
    ELSE IF @front_img = ''
    BEGIN
        SET @ErrorMsg   = 'Provide front image URL';
        SET @StatusCode = 400;
    END
    ELSE IF NOT EXISTS (
        SELECT 1
        FROM Payo_Users_Registration WITH (NOLOCK)
        WHERE userid = @uid AND isactive = 'A'
    )
    BEGIN
        SET @ErrorMsg   = 'User not found';
        SET @StatusCode = 401;
    END
    ELSE IF @back_img = ''
    BEGIN
        -- No back image supplied (or it was NULL, now normalized to ''
        -- by the sanitation step above): default to 'N.A.' (only reached
        -- once all prior validations have passed). Not an error -
        -- execution continues below.
        SET @back_img = 'N.A.';
    END

    -- ---------------------------------------------
    -- If any validation failed, return the error as JSON and exit
    -- immediately. This must happen before the doc_count / status lookup
    -- and TRY block below so we don't run unnecessary queries on a
    -- failed call.
    -- ---------------------------------------------
    IF @ErrorMsg IS NOT NULL
    BEGIN
        SELECT (
            SELECT @StatusCode AS Status, @ErrorMsg AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
        RETURN;
    END

    -- ---------------------------------------------
    -- Validation passed - determine whether this user already has a
    -- document of this type on file, to decide insert vs. update.
    -- ---------------------------------------------
    SELECT @doc_count = COUNT(KYC_doc_id)
    FROM Payo_User_KYC_Documents WITH (NOLOCK)
    WHERE document_type = @doc_type AND userid = @uid;

    -- ---------------------------------------------
    -- If a document already exists for this (user, doc_type), check its
    -- current status before allowing an update:
    --   0 Under Review / 1 Approved / 2 In Progress -> block the upload
    --   3 Rejected                                  -> allow re-upload
    -- ---------------------------------------------
    IF @doc_count <> 0
    BEGIN
        SELECT @existing_status_id = KYC_status_id
        FROM Payo_User_KYC_Documents WITH (NOLOCK)
        WHERE userid = @uid AND document_type = @doc_type;
        
        IF @existing_status_id IN (0, 1, 2)
        BEGIN
            SET @StatusCode = 400;
            SET @ErrorMsg =
                CASE @existing_status_id
                    WHEN 0 THEN 'Document is already under review'
                    WHEN 1 THEN 'Document is already approved'
                    WHEN 2 THEN 'Document is already in progress'
                END;

            SELECT (
                SELECT @StatusCode AS Status, @ErrorMsg AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END
        -- else: @existing_status_id = 3 (Rejected) -> fall through to
        -- the update branch below.
    END

    -- ---------------------------------------------
    -- Insert or update the KYC document record
    -- ---------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;

            -- Look up the user's country to store as the issuing country
            DECLARE @countcode VARCHAR(20) = (
                SELECT country_id
                FROM Payo_Users_Registration WITH (NOLOCK)
                WHERE userid = @uid
            );

            DECLARE @NewDocId BIGINT;

            IF @doc_count <> 0
            BEGIN
                -- Existing (Rejected) document for this (user, doc_type):
                -- update it and reset its status back to under review (0).
                UPDATE Payo_User_KYC_Documents
                SET front_image_url    = @front_img,
                    back_end_image_url = @back_img,
                    KYC_status_id      = 0,
                    updated_on         = GETDATE()
                WHERE userid = @uid AND document_type = @doc_type;

                -- SCOPE_IDENTITY() only applies to INSERTs, so fetch the
                -- existing row's id explicitly for the response.
                SELECT @NewDocId = KYC_doc_id
                FROM Payo_User_KYC_Documents WITH (NOLOCK)
                WHERE userid = @uid AND document_type = @doc_type;

                SELECT (
                    SELECT
                        200 AS Status,
                        'Document updated successfully' AS Message,
                        @session_token AS Token,
                        @NewDocId AS DocumentId
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;
            END
            ELSE
            BEGIN
                -- No existing document for this (user, doc_type): insert
                -- a new one.
                INSERT INTO Payo_User_KYC_Documents (
                    userid,
                    document_type,
                    document_number,
                    issuing_country,
                    expiry_date,
                    front_image_url,
                    back_end_image_url,
                    selfie_url,
                    KYC_status_id,
                    reviewed_on,
                    rejection_reason,
                    submitted_on,
                    updated_on,
                    approved_rejected_by,
                    approved_rejected_by_admin_id
                )
                VALUES (
                    @uid,
                    @doc_type,
                    'N.A.',                        -- document_number: not collected at upload time
                    @countcode,
                    CAST(0 AS DATETIME),           -- expiry_date: placeholder, set later during review
                    @front_img,
                    @back_img,
                    'N.A.',                         -- selfie_url: not collected at upload time
                    0,                              -- KYC_status_id: 0 = under review
                    CAST(0 AS DATETIME),            -- reviewed_on: not yet reviewed
                    'N.A.',                         -- rejection_reason: none yet
                    CAST(GETDATE() AS DATETIME),    -- submitted_on: now
                    CAST(0 AS DATETIME),            -- updated_on: not yet updated
                    'N.A.',
                    'N.A.'
                );

                SET @NewDocId = SCOPE_IDENTITY();

                SELECT (
                    SELECT
                        200 AS Status,
                        'Document uploaded successfully' AS Message,
                        @session_token AS Token,
                        @NewDocId AS DocumentId
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                ) AS Result;
            END

        COMMIT TRANSACTION;

    END TRY
    BEGIN CATCH
        -- Roll back only if a transaction is still active
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        DECLARE @CatchErrorMsg VARCHAR(500) = ERROR_MESSAGE();

        -- Return the error as JSON instead of letting it bubble up
        SELECT (
            SELECT 500 AS Status, @CatchErrorMsg AS Message
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;
    END CATCH

END
GO
