/****** Object:  StoredProcedure [dbo].[USP_Admin_Scheme_Bonus_Update_Add]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE PROCEDURE [dbo].[USP_Admin_Scheme_Bonus_Update_Add]
    @admin_session              VARCHAR(MAX),        -- Decrypted session token identifying the calling admin; required for every @action.
    @action                     VARCHAR(50),         -- One of 'DELETE', 'ACTIVATE', 'INSERT', 'UPDATE'. Anything else returns 400.
    @scheme_code                VARCHAR(50),         -- Business key of the scheme. Required for every @action; must be <= 10 characters for INSERT/UPDATE.
    @scheme_name                VARCHAR(500)   = NULL,  -- Display name of the scheme. Required for INSERT/UPDATE; ignored by DELETE/ACTIVATE.
    @description                VARCHAR(1000)  = NULL,  -- Free-text description of the scheme. Required for INSERT/UPDATE; ignored by DELETE/ACTIVATE.
    @scheme_type                VARCHAR(100)   = NULL,  -- Category/type of the scheme (e.g. referral, cashback). Required for INSERT/UPDATE, must be a single word (no spaces); ignored by DELETE/ACTIVATE.
    @bonus_type                 VARCHAR(100)   = NULL,  -- 'PERCENTAGE' or a fixed-amount type; determines whether @bonus_value is stored as bonus_percentage or bonus_amount. Required for INSERT/UPDATE, must be a single word (no spaces).
    @bonus_value                DECIMAL(18,2)  = 0,     -- The bonus figure itself (percentage or amount, per @bonus_type). Must be non-zero for INSERT/UPDATE; ignored by DELETE/ACTIVATE.
    @trigger_event               VARCHAR(1000)  = NULL,  -- Event that triggers the bonus; stored upper-cased with spaces replaced by underscores. Required for INSERT/UPDATE, max 299 characters, must not contain digits.
    @max_redemptions_per_user   VARCHAR(20)    = NULL,  -- Numeric string, or the literal 'UNLIMITED' (stored as 0). Required for INSERT/UPDATE; ignored by DELETE/ACTIVATE.
    @max_total_redemptions      VARCHAR(20)    = NULL,  -- Numeric string, or the literal 'UNLIMITED' (stored as 0). Required for INSERT/UPDATE; ignored by DELETE/ACTIVATE.
    @valid_from                 DATETIME       = NULL,  -- Start of the scheme's validity window. Required for INSERT/UPDATE; ignored by DELETE/ACTIVATE.
    @valid_to                   DATETIME       = NULL   -- End of the scheme's validity window. Required for INSERT/UPDATE; ignored by DELETE/ACTIVATE.

AS
BEGIN
    /*===========================================================================
        PROCEDURE : USP_Admin_Scheme_Bonus_Update_Add
        PURPOSE   : Admin-authenticated maintenance entry point for
                    Payo_Bonus_Schemes. Implements:
                      @action = 'DELETE'   - soft-deactivate a scheme (A -> N)
                      @action = 'ACTIVATE' - reactivate a scheme        (N -> A)
                      @action = 'INSERT'   - create a new scheme
                      @action = 'UPDATE'   - edit an existing active scheme
                    Any other @action falls into the "unrecognized action"
                    branch and returns 400.

        RESPONSE SHAPE (always a single JSON object):
                {
                  "Status": <int>,          -- HTTP-style status code (see below)
                  "Message": <string>,      -- human-readable outcome
                  "Scheme_Code": <string>,  -- present only on a successful
                                                DELETE / ACTIVATE / INSERT / UPDATE
                  "Error_Number": <int>     -- present only when Status = 500
                }
            Scheme_Code / Error_Number are omitted from the JSON entirely when
            NULL - FOR JSON PATH drops NULL properties by default, so no
            special-casing is needed to hide them on non-applicable branches.

        SINGLE SOURCE OF TRUTH FOR THE RESPONSE:
          - @StatusCode / @ErrorMsg / @SchemeCodeOut / @ErrNumber are the only
            place outcome data lives. Every branch just SETs them; there is
            exactly ONE SELECT ... FOR JSON PATH in the whole procedure, at
            the very end, so the response can never drift out of sync with
            what actually happened.

        DELETE / ACTIVATE CONSOLIDATION:
          - DELETE and ACTIVATE share ONE toggle block. The required current
            state, the target state, and the wording are each derived once
            from @action via @RequiredFlag / @TargetFlag / @VerbInfinitive /
            @VerbPastTense / @RequiredStateLabel, so there is a single place
            that knows how to flip a scheme's active flag.

        INSERT / UPDATE CONSOLIDATION (BCNF-style de-duplication):
          - @action = 'UPDATE' had just been added as a near-verbatim copy of
            the INSERT branch: the entire ~20-branch field-validation chain,
            the bonus_type/redemption-cap parsing, even the scheme-code
            "already exists" existence check, were duplicated wholesale. As
            with the earlier DELETE/ACTIVATE copy-paste, the duplication had
            ALREADY drifted out of sync and broken by the time it got here:

              1. INVERTED EXISTENCE CHECK (the serious one): UPDATE's copy of
                 the "reject if EXISTS" check was carried over unchanged from
                 INSERT. For INSERT that check is correct (a new scheme_code
                 must NOT already exist). For UPDATE it is backwards - an
                 UPDATE's whole point is to target a scheme that DOES exist.
                 As written, calling UPDATE on any scheme_code that actually
                 exists would immediately fail with 400 "Scheme code already
                 exists", while calling UPDATE on a scheme_code that does
                 NOT exist would sail past the check, run an UPDATE ... WHERE
                 scheme_code = @scheme_code that matches zero rows, and still
                 report back "Scheme updated successfully". I.e. UPDATE could
                 never succeed on a real scheme, and would silently no-op
                 and lie about success on a fake one.
              2. The same "reject if EXISTS" check appeared a SECOND time,
                 near the bottom of the INSERT branch, with different
                 wording ("Scheme is already there with this code") - two
                 copies of the same fact were already disagreeing on
                 phrasing before UPDATE even copied it a third time.
              3. `max_total_redemptions = max_total_redemptions` in the
                 UPDATE's SET clause is a self-assignment (column set to
                 itself) - the parsed/validated @max_red value was computed
                 and then never actually written. Every other field in that
                 SET clause correctly assigns from its @-variable; this one
                 didn't.
              4. `scheme_code = @scheme_code` in the same SET clause is a
                 no-op self-assignment (the WHERE clause already matches on
                 scheme_code = @scheme_code, and there is no separate "new
                 code" parameter to rename to) - dead code, removed.
              5. UPDATE's success branch set @StatusCode = 201 (Created),
                 copied from INSERT - wrong for an UPDATE, which modifies an
                 existing resource rather than creating one.

            FIX: This is exactly the failure mode BCNF-style de-duplication
            exists to prevent, so - as with DELETE/ACTIVATE - INSERT and
            UPDATE now share ONE validation-and-write block
            (`@action IN ('INSERT', 'UPDATE')`). The field-validation chain
            (required fields, length checks, bonus/redemption-cap parsing)
            lives in exactly one place and runs for both actions. The two
            places the actions genuinely differ - what state @scheme_code
            must currently be in, and the write statement itself - are each
            driven from a single @IsUpdate flag derived once from @action,
            the same pattern already used for @RequiredFlag/@TargetFlag on
            the DELETE/ACTIVATE side:
              - INSERT requires scheme_code to NOT already exist -> 400
                "Scheme code already exists" if it does (checked ONCE now).
              - UPDATE requires scheme_code to exist AND be active -> 404
                "No active scheme found for this code" if it doesn't,
                matching the 404 wording style already used by DELETE/
                ACTIVATE for the same kind of "right key, wrong state" case.
              - On success: INSERT reports 201 "New scheme added
                successfully"; UPDATE reports 200 "Scheme updated
                successfully" - both derived from @IsUpdate rather than
                hardcoded per branch.

        VALIDATION - @trigger_event LENGTH:
          - No length check previously existed on @trigger_event even though
            it's stored after transformation (UPPER + spaces replaced with
            underscores, which does not change its length). Added: rejects
            with 400 when LEN(@trigger_event) >= 300, i.e. valid values are
            1-299 characters.

        NEW VALIDATION (this pass) - @trigger_event MUST NOT CONTAIN DIGITS:
          - @trigger_event is meant to be a descriptive event name (e.g.
            "USER_REGISTRATION", "FIRST_DEPOSIT"), not a value carrying
            numeric data. Added a check using LIKE '%[0-9]%' that rejects
            with 400 if any digit character (0-9) appears anywhere in the
            trimmed input, before the length check runs.

        NEW VALIDATION (this pass) - @scheme_type / @bonus_type MUST BE A
        SINGLE WORD:
          - Both fields are short categorical labels (e.g. "REFERRAL",
            "PERCENTAGE") and were not previously restricted to a single
            token. Added a check using LIKE '% %' on each (after trimming)
            that rejects with 400 if the value contains an internal space,
            immediately after each field's existing IS NULL check. This
            currently only blocks whitespace-separated multi-word input;
            it does not block other separators such as hyphens or
            underscores - flag if that should also be restricted.

        NOTE ON "schema_type": Payo_Bonus_Schemes' actual column is named
        schema_type (schema, not scheme) - this mirrors the pre-existing
        Payo_Admins.isActive camelCase inconsistency already called out
        below: it's a live physical column name, not an alias created by
        this procedure, so it is intentionally left unchanged in the INSERT
        column list / UPDATE SET clause. Every *parameter and local variable*
        in this procedure, by contrast, uses the corrected @scheme_type
        spelling, matching the rest of this procedure's naming convention.
        If the physical column is ever renamed, only the two DML statements
        below need to change.

        BUGFIXES (carried forward from prior passes, unchanged):
          - Hardcoded scheme code in the DELETE existence check
            (WHERE scheme_code = 'DEPB') fixed to reference @scheme_code.
          - ACTIVATE existence check tested the wrong is_active value; both
            directions now read from the same @RequiredFlag/@TargetFlag
            source of truth.
          - Missing rollback: CATCH now issues ROLLBACK TRANSACTION when
            @@TRANCOUNT > 0.
          - Silent no-op on unrecognized @action now returns an explicit
            400 instead of no result set at all.
          - @valid_from / @valid_to parameter defaults (`= getdate`, no
            parens - not valid T-SQL for a parameter default at all) changed
            to NULL; both are required inputs and already null-checked.
          - Decimal working variables (@bonus_amount, @bonus_percentage,
            @max_red_per_user, @max_red) declared DECIMAL(18,2) - a bare
            DECIMAL defaults to DECIMAL(18,0) and would truncate fractional
            values.
          - Redemption-cap parsing uses TRY_CAST + explicit NULL check
            instead of CAST, so malformed input is a 400, not a 500.

        HTTP STATUS CODES (assigned by actual failure category):
          - 401 Unauthorized - no session token supplied, or the token does
                                not resolve to an active session. The caller
                                is not authenticated at all.
          - 403 Forbidden     - the session resolves to a real admin_id, but
                                that admin account is inactive. The identity
                                IS known; it's just not permitted access.
          - 400 Bad Request   - malformed/missing input, an unrecognized
                                @action, a scheme code / trigger event that's
                                too long, a scheme_type / bonus_type with
                                more than one word, a trigger_event
                                containing digits, an unparsable numeric
                                field, or an INSERT whose scheme code
                                already exists.
          - 404 Not Found     - @scheme_code doesn't match any scheme
                                currently in the required state for the
                                requested action (active, for DELETE and
                                UPDATE; inactive, for ACTIVATE).
          - 200 OK            - DELETE / ACTIVATE / UPDATE completed
                                successfully.
          - 201 Created       - INSERT completed successfully (a new
                                resource was created, so 201 rather than
                                200 per standard REST convention).
          - 500 Internal Server Error - unhandled exception, caught in
                                CATCH; ERROR_NUMBER()/ERROR_MESSAGE() are
                                surfaced via Error_Number / Message.

        ALIAS / WORDING FIXES:
          - "ErrorNumber" -> "Error_Number".
          - "Scheme is in activated" -> "Scheme deactivated successfully".
          - "Invalid scheme code" -> "No <active/inactive> scheme found for
            this code".
          - @schema_name -> @scheme_name, @schema_type -> @scheme_type
            (parameters only - see NOTE ON "schema_type" above for why the
            physical column keeps the original spelling), and
            @max_totao_redemptions -> @max_total_redemptions.
            NOTE: renaming parameters is a breaking change to the procedure
            signature - callers using named parameters must be updated.
          - "redemptations" -> "redemptions" throughout caller-facing
            messages; "charecters" -> "characters".
          - Payo_Admins.isActive is left as-is (physical column name is out
            of scope for this procedure to rename).

        UNUSED-DECLARATION AUDIT:
          - Every DECLAREd variable in this procedure is read at least once;
            none were found to be dead.

        NOTES:
          - WITH (NOLOCK) / WITH (ROWLOCK) hints preserved as in the
            original - dirty-read and row-level locking behavior is
            unchanged by this pass.
          - Keyword casing standardized to uppercase throughout.
    ===========================================================================*/

    SET NOCOUNT ON;

    SET @admin_session = NULLIF(LTRIM(RTRIM(@admin_session)), '');
    SET @action         = NULLIF(LTRIM(RTRIM(@action)), '');
    SET @scheme_code    = NULLIF(LTRIM(RTRIM(@scheme_code)), '');

    DECLARE @PassPhrase VARCHAR(100) = 'Key';

    -- Response state - single source of truth; every branch below only
    -- ever SETs these, and exactly one SELECT at the bottom reads them.
    DECLARE @StatusCode    INT           = NULL;
    DECLARE @ErrorMsg      VARCHAR(500)  = NULL;
    DECLARE @SchemeCodeOut VARCHAR(50)   = NULL;  -- populated only on success

    -- Resolved admin id from the session token
    DECLARE @uid BIGINT;

    -- DELETE / ACTIVATE toggle parameters - the single source of truth for
    -- "what state must the scheme be in, what state does it move to, and
    -- how do we describe that" for whichever of the two actions was asked
    -- for. Populated only when @action IN ('DELETE', 'ACTIVATE').
    DECLARE @RequiredFlag       CHAR(1)     = NULL;  -- is_active the scheme must currently have
    DECLARE @TargetFlag         CHAR(1)     = NULL;  -- is_active to set it to
    DECLARE @VerbInfinitive     VARCHAR(20) = NULL;  -- 'deactivate' / 'activate'
    DECLARE @VerbPastTense      VARCHAR(20) = NULL;  -- 'deactivated' / 'activated'
    DECLARE @RequiredStateLabel VARCHAR(10) = NULL;  -- 'active' / 'inactive'

    -- INSERT / UPDATE working variables - populated only when
    -- @action IN ('INSERT', 'UPDATE').
    DECLARE @IsUpdate         BIT           = NULL;  -- 0 = INSERT, 1 = UPDATE
    DECLARE @bonus_amount     DECIMAL(18,2) = 0;
    DECLARE @bonus_percentage DECIMAL(18,2) = 0;
    DECLARE @max_red_per_user DECIMAL(18,2) = 0;
    DECLARE @max_red          DECIMAL(18,2) = 0;

    -- Error-handling diagnostics (populated only inside CATCH)
    DECLARE @ErrNumber  INT           = NULL;
    DECLARE @ErrMessage NVARCHAR(4000);

    BEGIN TRY

        IF @admin_session IS NULL
        BEGIN
            SET @StatusCode = 401;
            SET @ErrorMsg   = 'Session expired';
        END
        ELSE
        BEGIN
            -- -----------------------------------------------------------
            -- STEP 2: Resolve admin id from the encrypted session token
            --         -> 401 if no active session matches.
            -- -----------------------------------------------------------
            SELECT @uid = admin_id
            FROM   Payo_Admin_Sessions WITH (NOLOCK)
            WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_session
              AND  is_active = 'A';

            IF @uid IS NULL
            BEGIN
                SET @StatusCode = 401;
                SET @ErrorMsg   = 'Session expired';
            END
            ELSE IF NOT EXISTS (
                -- -------------------------------------------------------
                -- STEP 3: Confirm the resolved admin is an active user
                --         -> 403 (identity known, access not permitted)
                -- -------------------------------------------------------
                SELECT 1
                FROM   Payo_Admins WITH (NOLOCK)
                WHERE  isActive = 'A'
                  AND  admin_id = @uid
            )
            BEGIN
                SET @StatusCode = 403;
                SET @ErrorMsg   = 'User not found';
            END
            ELSE IF @action IS NULL
            BEGIN
                SET @StatusCode = 400;
                SET @ErrorMsg   = 'Process Declined!';
            END
            ELSE IF @action IN ('DELETE', 'ACTIVATE')
            BEGIN
                -- ---------------------------------------------------------
                -- Derive the toggle parameters ONCE from @action - the
                -- only place DELETE vs ACTIVATE behavior differs.
                -- ---------------------------------------------------------
                SET @RequiredFlag       = CASE WHEN @action = 'DELETE' THEN 'A' ELSE 'N' END;
                SET @TargetFlag         = CASE WHEN @action = 'DELETE' THEN 'N' ELSE 'A' END;
                SET @VerbInfinitive     = CASE WHEN @action = 'DELETE' THEN 'deactivate' ELSE 'activate' END;
                SET @VerbPastTense      = CASE WHEN @action = 'DELETE' THEN 'deactivated' ELSE 'activated' END;
                SET @RequiredStateLabel = CASE WHEN @action = 'DELETE' THEN 'active' ELSE 'inactive' END;

                IF @scheme_code IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Provide Scheme Code to ' + @VerbInfinitive + ' the scheme';
                END
                ELSE IF NOT EXISTS (
                    SELECT 1
                    FROM   Payo_Bonus_Schemes WITH (NOLOCK)
                    WHERE  scheme_code = @scheme_code
                      AND  is_active   = @RequiredFlag
                )
                BEGIN
                    SET @StatusCode = 404;
                    SET @ErrorMsg   = 'No ' + @RequiredStateLabel + ' scheme found for this code';
                END
                ELSE
                BEGIN
                    BEGIN TRANSACTION;

                        UPDATE Payo_Bonus_Schemes WITH (ROWLOCK)
                        SET    updated_on          = GETDATE(),
                               updated_by_admin_id  = @uid,
                               is_active            = @TargetFlag
                        WHERE  scheme_code = @scheme_code
                          AND  is_active   = @RequiredFlag;

                    COMMIT TRANSACTION;

                    SET @StatusCode    = 200;
                    SET @ErrorMsg      = 'Scheme ' + @VerbPastTense + ' successfully';
                    SET @SchemeCodeOut = @scheme_code;
                END
            END
            ELSE IF @action IN ('INSERT', 'UPDATE')
            BEGIN
                -- ---------------------------------------------------------
                -- Derive the one thing INSERT vs UPDATE differ on for the
                -- shared logic below - everything else (validation, parsing,
                -- the final write) branches off this single flag.
                -- ---------------------------------------------------------
                SET @IsUpdate = CASE WHEN @action = 'UPDATE' THEN 1 ELSE 0 END;

                SET @scheme_name              = NULLIF(LTRIM(RTRIM(@scheme_name)), '');
                SET @description              = NULLIF(LTRIM(RTRIM(@description)), '');
                SET @scheme_type               = NULLIF(LTRIM(RTRIM(@scheme_type)), '');
                SET @bonus_type                = NULLIF(LTRIM(RTRIM(@bonus_type)), '');
                SET @trigger_event             = NULLIF(LTRIM(RTRIM(@trigger_event)), '');
                SET @max_redemptions_per_user  = NULLIF(LTRIM(RTRIM(@max_redemptions_per_user)), '');
                SET @max_total_redemptions     = NULLIF(LTRIM(RTRIM(@max_total_redemptions)), '');

                -- ---------------------------------------------------------
                -- Shared validation - each branch SETs @StatusCode/@ErrorMsg
                -- once. Nothing below this chain executes the write unless
                -- @ErrorMsg is still NULL once the chain completes.
                -- ---------------------------------------------------------
                IF @scheme_code IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Scheme code not provided';
                END
                ELSE IF LEN(@scheme_code) > 10
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Scheme code must be 10 characters or fewer';
                END
                ELSE IF @scheme_name IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Scheme name not provided';
                END
                ELSE IF @description IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Provide description of the scheme';
                END
                ELSE IF @scheme_type IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter type of the scheme';
                END
                ELSE IF @scheme_type LIKE '% %'
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Scheme type must be a single word';
                END
                ELSE IF @bonus_type IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter type of bonus';
                END
                ELSE IF @bonus_type LIKE '% %'
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Bonus type must be a single word';
                END
                ELSE IF @trigger_event IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Provide the event that should trigger the bonus';
                END
                ELSE IF @trigger_event LIKE '%[0-9]%'
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Trigger event must not contain numbers';
                END
                ELSE IF LEN(@trigger_event) >= 300
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Trigger event must be less than 300 characters';
                END
                ELSE IF @bonus_value = 0
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter the bonus value';
                END
                ELSE IF @valid_from IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter from date';
                END
                ELSE IF @valid_to IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter to date';
                END
                ELSE IF @max_redemptions_per_user IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter maximum redemptions per user';
                END
                ELSE IF @max_total_redemptions IS NULL
                BEGIN
                    SET @StatusCode = 400;
                    SET @ErrorMsg   = 'Enter maximum total redemptions';
                END

                -- -----------------------------------------------------------
                -- Existence check - the one place INSERT and UPDATE require
                -- opposite things of @scheme_code. (This replaces two
                -- separate, already-contradictory copies of this check.)
                -- -----------------------------------------------------------
                IF @ErrorMsg IS NULL
                BEGIN
                    IF @IsUpdate = 1
                    BEGIN
                        -- UPDATE must target a scheme that exists and is active.
                        IF NOT EXISTS (
                            SELECT 1
                            FROM   Payo_Bonus_Schemes WITH (NOLOCK)
                            WHERE  scheme_code = @scheme_code
                              AND  is_active   = 'A'
                        )
                        BEGIN
                            SET @StatusCode = 404;
                            SET @ErrorMsg   = 'No active scheme found for this code';
                        END
                    END
                    ELSE
                    BEGIN
                        -- INSERT must use a scheme_code that doesn't exist yet.
                        IF EXISTS (
                            SELECT 1
                            FROM   Payo_Bonus_Schemes WITH (NOLOCK)
                            WHERE  scheme_code = @scheme_code
                        )
                        BEGIN
                            SET @StatusCode = 400;
                            SET @ErrorMsg   = 'Scheme code already exists';
                        END
                    END
                END

                -- -----------------------------------------------------------
                -- Derive bonus_amount vs bonus_percentage from @bonus_type.
                -- -----------------------------------------------------------
                IF @ErrorMsg IS NULL
                BEGIN
                    IF @bonus_type = 'PERCENTAGE'
                        SET @bonus_percentage = @bonus_value;
                    ELSE
                        SET @bonus_amount = @bonus_value;
                END

                -- -----------------------------------------------------------
                -- Parse the redemption-cap strings. TRY_CAST (rather than
                -- CAST) so a malformed value is reported as a 400 instead of
                -- bubbling up as an unhandled 500 from the CATCH block.
                -- -----------------------------------------------------------
                IF @ErrorMsg IS NULL
                BEGIN
                    IF @max_redemptions_per_user = 'UNLIMITED'
                        SET @max_red_per_user = 0;
                    ELSE
                        SET @max_red_per_user = TRY_CAST(@max_redemptions_per_user AS DECIMAL(18,2));

                    IF @max_red_per_user IS NULL
                    BEGIN
                        SET @StatusCode = 400;
                        SET @ErrorMsg   = 'Maximum redemptions per user must be a number or ''UNLIMITED''';
                    END
                END

                IF @ErrorMsg IS NULL
                BEGIN
                    IF @max_total_redemptions = 'UNLIMITED'
                        SET @max_red = 0;
                    ELSE
                        SET @max_red = TRY_CAST(@max_total_redemptions AS DECIMAL(18,2));

                    IF @max_red IS NULL
                    BEGIN
                        SET @StatusCode = 400;
                        SET @ErrorMsg   = 'Maximum total redemptions must be a number or ''UNLIMITED''';
                    END
                END

                -- -----------------------------------------------------------
                -- Write. Gated on validation having actually passed. INSERT
                -- vs UPDATE is the only remaining branch point.
                -- -----------------------------------------------------------
                IF @ErrorMsg IS NULL
                BEGIN
                    BEGIN TRANSACTION;

                        IF @IsUpdate = 1
                        BEGIN
                            UPDATE Payo_Bonus_Schemes WITH (ROWLOCK)
                            SET    scheme_name               = @scheme_name,
                                   description                = @description,
                                   schema_type                = UPPER(@scheme_type),
                                   bonus_type                 = UPPER(@bonus_type),
                                   bonus_amount               = @bonus_amount,
                                   bonus_percentage           = @bonus_percentage,
                                   trigger_event              = REPLACE(UPPER(@trigger_event), ' ', '_'),
                                   max_redemptions_per_user   = @max_red_per_user,
                                   max_total_redemptions      = @max_red,
                                   valid_from                 = @valid_from,
                                   valid_to                   = @valid_to,
                                   updated_on                 = GETDATE(),
                                   updated_by_admin_id        = @uid
                            WHERE  scheme_code = @scheme_code
                              AND  is_active   = 'A';
                        END
                        ELSE
                        BEGIN
                            INSERT INTO Payo_Bonus_Schemes WITH (ROWLOCK)
                                (scheme_name, scheme_code, description, schema_type, bonus_type,
                                 bonus_amount, bonus_percentage, trigger_event,
                                 max_redemptions_per_user, max_total_redemptions,
                                 total_redemptions_so_far, valid_from, valid_to, is_active,
                                 created_on, created_by_admin_id, updated_on, updated_by_admin_id)
                            VALUES
                                (@scheme_name, @scheme_code, @description, @scheme_type, @bonus_type,
                                 @bonus_amount, @bonus_percentage, REPLACE(UPPER(@trigger_event), ' ', '_'),
                                 @max_red_per_user, @max_red,
                                 0, @valid_from, @valid_to, 'A',
                                 GETDATE(), @uid, GETDATE(), @uid);
                        END

                    COMMIT TRANSACTION;

                    SET @StatusCode    = CASE WHEN @IsUpdate = 1 THEN 200 ELSE 201 END;
                    SET @ErrorMsg      = 'Scheme ' + CASE WHEN @IsUpdate = 1 THEN 'updated' ELSE 'added' END + ' successfully';
                    SET @SchemeCodeOut = @scheme_code;
                END
            END
            ELSE
            BEGIN
                -- Any @action other than 'DELETE', 'ACTIVATE', 'INSERT', or 'UPDATE'.
                SET @StatusCode = 400;
                SET @ErrorMsg   = 'Invalid action';
            END
        END

    END TRY
    BEGIN CATCH

        -- Roll back any open transaction before reporting failure, so a
        -- mid-write error doesn't leave the connection in an open
        -- transaction state.
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        -- -------------------------------------------------------------------
        -- Capture diagnostics for any unexpected error (constraint
        -- violation, type conversion error, connectivity issue, etc.)
        -- -------------------------------------------------------------------
        SELECT
            @ErrNumber  = ERROR_NUMBER(),
            @ErrMessage = ERROR_MESSAGE();

        SET @StatusCode = 500;
        SET @ErrorMsg   = @ErrMessage;

    END CATCH

    -- -------------------------------------------------------------------------
    -- Single, canonical response builder - the only SELECT ... FOR JSON PATH
    -- in this procedure. NULL columns (Scheme_Code / Error_Number on branches
    -- where they don't apply) are omitted from the JSON automatically.
    -- -------------------------------------------------------------------------
    SELECT (
        SELECT
            @StatusCode    AS Status,
            @ErrorMsg      AS Message,
            @SchemeCodeOut AS Scheme_Code,
            @ErrNumber     AS Error_Number
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    ) AS Result;

END
GO
