/****** Object:  StoredProcedure [dbo].[sp_GenerateIdempotencyKey]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE PROCEDURE [dbo].[sp_GenerateIdempotencyKey]
    @user_id BIGINT,
    @IdempotencyKey VARCHAR(100) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @randomBytes VARBINARY(32) = CRYPT_GEN_RANDOM(32);
    SET @IdempotencyKey = CONCAT('DEP-', @user_id, '-', CONVERT(VARCHAR(64), @randomBytes, 2), '-', CONVERT(VARCHAR(8), GETDATE(), 112));
END;
GO
