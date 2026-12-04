/****** Object:  StoredProcedure [dbo].[USP_Admin_Get_Pending_Payo_Deposits]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[USP_Admin_Get_Pending_Payo_Deposits]
    @admin_session VARCHAR(250),
    @userid        BIGINT = 0          -- BUGFIX: default NULL (not 0) so "no filter" means "all users",
                                           -- matching fn_GetPendingPayoDeposits' NULL semantics.
AS
BEGIN
    SET NOCOUNT ON;

    SET @admin_session = LTRIM(RTRIM(ISNULL(@admin_session, '')));

    DECLARE @PassPhrase    VARCHAR(100) = 'Key';   -- TODO: move to a secured config/key store
    DECLARE @JsonResult    NVARCHAR(MAX);
    DECLARE @TotalRecords  INT;
    DECLARE @uid           BIGINT = NULL;          -- resolved admin id (auth only, never used as a data filter)

    BEGIN TRY

        -- -----------------------------------------------------------
        -- STEP 1: Reject blank session immediately (401 Unauthorized)
        -- -----------------------------------------------------------
        IF @admin_session = ''
        BEGIN
            SELECT (
                SELECT
                    CAST(401 AS INT) AS Status,
                    'Session Expired' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        -- -----------------------------------------------------------
        -- STEP 2: Resolve the admin id from the session token
        -- -----------------------------------------------------------
        SELECT @uid = admin_id
        FROM   Payo_Admin_Sessions WITH (NOLOCK)
        WHERE  CONVERT(VARCHAR(MAX), DecryptByPassPhrase(@PassPhrase, session_token)) = @admin_session
          AND  is_active = 'A' and expires_at > GETDATE();

        -- -----------------------------------------------------------
        -- STEP 3: Confirm the resolved admin id still maps to an
        -- active admin account -> 401 if not.
        -- -----------------------------------------------------------
        IF @uid IS NULL OR NOT EXISTS (
            SELECT 1
            FROM   Payo_Admins WITH (NOLOCK)
            WHERE  isActive = 'A'
              AND  admin_id = @uid
        )
        BEGIN
            SELECT (
                SELECT
                    CAST(401 AS INT) AS Status,
                    'User not found' AS Message
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            ) AS Result;
            RETURN;
        END

        -- -----------------------------------------------------------
        -- STEP 4: Fetch pending deposits + total count.
        -- NULL/0 => all users; a specific value => that user only.
        -- -----------------------------------------------------------
        SELECT @TotalRecords = COUNT(*)
        FROM dbo.fn_GetPendingPayoDeposits(@PassPhrase, NULLIF(@userid, 0));

        SELECT @JsonResult = (
            SELECT *
            FROM dbo.fn_GetPendingPayoDeposits(@PassPhrase, NULLIF(@userid, 0))
            FOR JSON PATH
        );

        -- -----------------------------------------------------------
        -- STEP 5: Return success in the same envelope shape as errors.
        -- Data is the deposits array (or [] if none); Status 200.
        -- -----------------------------------------------------------
        SELECT (
            SELECT
                CAST(200 AS INT) AS Status,
                ISNULL(@TotalRecords, 0) AS TotalRecords,
                JSON_QUERY(ISNULL(@JsonResult, '[]')) AS Data
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END TRY
    BEGIN CATCH
        -----------------------------------------------------------------
        -- Centralized error handling: same JSON shape as the early-exit
        -- error paths above, Status as a real INT (500).
        -----------------------------------------------------------------
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SELECT (
            SELECT
                CAST(500 AS INT) AS Status,
                ERROR_MESSAGE()  AS Message,
                ERROR_NUMBER()   AS ErrorNumber
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS Result;

    END CATCH
END
GO
