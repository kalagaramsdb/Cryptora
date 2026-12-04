/****** Object:  View [dbo].[Payo_bbb]    Script Date: 12/4/2026 11:30:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE VIEW [dbo].[Payo_bbb]
AS
SELECT        dbo.Payo_Users_Registration.userid, dbo.Payo_User_Sessions.session_id, dbo.Payo_admin_permissions.permission_id
FROM            dbo.Payo_Users_Registration INNER JOIN
                         dbo.Payo_User_Sessions ON dbo.Payo_Users_Registration.userid = dbo.Payo_User_Sessions.user_id CROSS JOIN
                         dbo.Payo_admin_permissions
GO
