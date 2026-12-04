-- !! REVIEW BEFORE COMMITTING TO A SHARED REPO !!
-- Contains people's user names and role membership (many are db_owner).
-- Consider keeping the real file private and committing a trimmed version.
-- No passwords are present in this export.

/****** Object:  User [prem]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE USER [prem] WITHOUT LOGIN WITH DEFAULT_SCHEMA=[dbo]
GO

/****** Object:  User [payo_testing_db]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE USER [payo_testing_db] WITHOUT LOGIN WITH DEFAULT_SCHEMA=[dbo]
GO

/****** Object:  User [hm_payo1]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE USER [hm_payo1] FOR LOGIN [hm_payo1] WITH DEFAULT_SCHEMA=[dbo]
GO

/****** Object:  User [hm_payo]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE USER [hm_payo] WITHOUT LOGIN WITH DEFAULT_SCHEMA=[dbo]
GO

/****** Object:  User [harish]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE USER [harish] WITHOUT LOGIN WITH DEFAULT_SCHEMA=[dbo]
GO

/****** Object:  User [backend_service]    Script Date: 12/4/2026 11:30:25 AM ******/
CREATE USER [backend_service] WITHOUT LOGIN WITH DEFAULT_SCHEMA=[dbo]
GO
ALTER ROLE [db_owner] ADD MEMBER [prem]
GO
ALTER ROLE [db_owner] ADD MEMBER [payo_testing_db]
GO
ALTER ROLE [db_owner] ADD MEMBER [hm_payo1]
GO
ALTER ROLE [db_owner] ADD MEMBER [hm_payo]
GO
ALTER ROLE [db_owner] ADD MEMBER [harish]
GO
ALTER ROLE [db_datareader] ADD MEMBER [backend_service]
GO
ALTER ROLE [db_datawriter] ADD MEMBER [backend_service]
GO
