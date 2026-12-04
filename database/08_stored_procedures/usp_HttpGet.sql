/****** Object:  StoredProcedure [dbo].[usp_HttpGet]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE   PROCEDURE [dbo].[usp_HttpGet]
    @Url          NVARCHAR(4000),
    @ResponseText NVARCHAR(MAX) OUTPUT,
    @Success      BIT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Success = 0;
    SET @ResponseText = NULL;

    DECLARE @Obj INT;
    DECLARE @Status INT;
    DECLARE @HR INT;

    EXEC @HR = sp_OACreate 'MSXML2.ServerXMLHTTP.6.0', @Obj OUT;
    IF @HR <> 0
    BEGIN
        PRINT 'usp_HttpGet: Failed to create HTTP object (HR=' + CAST(@HR AS VARCHAR(20)) + ')';
        RETURN;
    END

    -- explicit timeouts (ms): resolve, connect, send, receive.
    -- Without this, a stalled/rate-limited connection can hang the call
    -- indefinitely with no error and no feedback ("looks like an infinite loop").
    EXEC sp_OAMethod @Obj, 'setTimeouts', NULL, 5000, 5000, 5000, 30000;

    EXEC sp_OAMethod @Obj, 'open', NULL, 'GET', @Url, 'false';
    EXEC sp_OAMethod @Obj, 'setRequestHeader', NULL, 'Accept', 'application/json';
    EXEC @HR = sp_OAMethod @Obj, 'send';
    IF @HR <> 0
    BEGIN
        EXEC sp_OADestroy @Obj;
        PRINT 'usp_HttpGet: HTTP send failed or timed out (HR=' + CAST(@HR AS VARCHAR(20)) + '). URL=' + @Url;
        RETURN;
    END

    EXEC sp_OAGetProperty @Obj, 'status', @Status OUT;

    IF @Status <> 200
    BEGIN
        EXEC sp_OADestroy @Obj;
        PRINT 'usp_HttpGet: HTTP call failed. Status=' + CAST(@Status AS VARCHAR(10)) + ' URL=' + @Url;
        RETURN;
    END

    -- insert into a table variable instead of assigning directly to
    -- @ResponseText, which avoids the 8000-char truncation bug.
    DECLARE @ResponseTbl TABLE (ResponseText NVARCHAR(MAX));

    INSERT INTO @ResponseTbl (ResponseText)
    EXEC sp_OAGetProperty @Obj, 'responseText';

    SELECT @ResponseText = ResponseText FROM @ResponseTbl;

    EXEC sp_OADestroy @Obj;

    SET @Success = 1;
END

GO
