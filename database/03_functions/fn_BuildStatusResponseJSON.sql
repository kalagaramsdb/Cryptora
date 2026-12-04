/****** Object:  UserDefinedFunction [dbo].[fn_BuildStatusResponseJSON]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

-- =============================================================================
-- Function:    fn_BuildStatusResponseJSON
--
-- Purpose:     Builds the standard { "Status": ..., "Message": ...,
--              "ErrorNumber": ... } JSON envelope used for early-exit and
--              error responses across stored procedures.
--
-- Normalization: This envelope (Status + Message [+ ErrorNumber]) was
--              previously built inline, separately, in two places inside
--              USP_Get_Wallet_Details: once for the early-exit validation
--              path, once in the CATCH block. Status/Message/ErrorNumber
--              are a single functional dependency (they always travel
--              together as one response shape) that was being defined in
--              more than one place -- a Boyce-Codd Normal Form (BCNF)
--              violation at the query level, the same category of issue
--              already fixed once in fn_GetUserKYCDocumentsJSON_Admin.
--              This function is the single, unambiguous definition of
--              that shape; callers just supply the values.
--
-- Parameters:  @Status      VARCHAR(5)   - HTTP-style status code, e.g.
--                                           '401', '404', '500'.
--              @Message     VARCHAR(500) - Human-readable message.
--              @ErrorNumber INT          - Optional. SQL error number for
--                                           unexpected-exception responses.
--                                           Pass NULL (default) for normal
--                                           validation failures.
--
-- Returns:     NVARCHAR(MAX) JSON object. NOTE: FOR JSON PATH omits NULL
--              columns by default, so when @ErrorNumber is NULL the
--              "ErrorNumber" key is simply absent from the output --
--              this preserves the original two-shape behavior (plain
--              {Status, Message} for validation failures vs. {Status,
--              Message, ErrorNumber} for unexpected exceptions) even
--              though both now go through the same function.
-- =============================================================================
CREATE FUNCTION [dbo].[fn_BuildStatusResponseJSON]
(
    @Status      VARCHAR(5),
    @Message     VARCHAR(500),
    @ErrorNumber INT = NULL
)
RETURNS NVARCHAR(MAX)
AS
BEGIN

    DECLARE @Result NVARCHAR(MAX);

    SELECT @Result = (
        SELECT
            @Status      AS Status,
            @Message     AS Message,
            @ErrorNumber AS ErrorNumber
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );

    RETURN @Result;

END;

GO
