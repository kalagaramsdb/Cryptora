/****** Object:  StoredProcedure [dbo].[USP_Admin_Referal_Details]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE PROCEDURE [dbo].[USP_Admin_Referal_Details]
	@admin_session varchar(max)
AS
BEGIN
	-- SET NOCOUNT ON added to prevent extra result sets from
	-- interfering with SELECT statements.
	SET NOCOUNT ON;
	SET @admin_session = NULLIF(LTRIM(RTRIM(@admin_session)), '');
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
        SET @JsonResult = dbo.UFN_Get_Referral_Admin();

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
