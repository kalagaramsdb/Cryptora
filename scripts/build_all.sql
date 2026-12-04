-- Build the whole database from source. Run from the repo root in SQLCMD mode:
--   sqlcmd -S <server> -E -i scripts/build_all.sql
-- (In SSMS: Query menu > SQLCMD Mode.)
-- Order: database, security, sequences, functions, tables, views, indexes,
--        constraints (FKs need all tables), stored procedures.

:on error exit

:r database/00_create_database.sql
GO
USE [Payo]
GO
:r database/01_security/users_and_roles.sql
GO
:r database/03_functions/fn_BuildStatusResponseJSON.sql
GO
:r database/03_functions/fn_FormatIndianCurrencyUnit.sql
GO
:r database/03_functions/fn_GenerateTransactionId.sql
GO
:r database/03_functions/fn_Get_Payo_Bonus_Schemes_JSON.sql
GO
:r database/03_functions/fn_GetPartnerRewardMilestonesJson.sql
GO
:r database/03_functions/fn_GetPayoNewsArticlesJson.sql
GO
:r database/03_functions/fn_GetPayoRewardMilestoneConfig.sql
GO
:r database/03_functions/fn_GetUserKYCDocumentsJSON.sql
GO
:r database/03_functions/fn_GetUserKYCDocumentsJSON_Admin.sql
GO
:r database/03_functions/GenerateReferralCode.sql
GO
:r database/03_functions/GetCryptoMarketDataJson.sql
GO
:r database/03_functions/GetCryptoMarketJson.sql
GO
:r database/03_functions/GetCryptoMarketListJson.sql
GO
:r database/03_functions/GetCryptoOrderBookJson.sql
GO
:r database/03_functions/GetCryptoTimeframeJson.sql
GO
:r database/03_functions/GetCryptoTimeframesJson.sql
GO
:r database/03_functions/GetUserDetailsJson.sql
GO
:r database/03_functions/UFN_Get_Referral_Admin.sql
GO
:r database/03_functions/UFN_Get_User_Deposit_History.sql
GO
:r database/03_functions/UFN_Get_Wallet_Details_JSON.sql
GO
:r database/03_functions/ufn_GetPayoRewardMilestonesJson.sql
GO
:r database/03_functions/ufn_GetPayoRewardMilestonesJsonAdmin.sql
GO
:r database/03_functions/fn_GetPendingPayoDeposits.sql
GO
:r database/03_functions/GetCryptoMarketJsonList.sql
GO
:r database/03_functions/fn_GetUserKYCDocumentDetails_Admin.sql
GO
:r database/04_tables/Payo_Wallets.sql
GO
:r database/04_tables/Payo_Ledger_Transactions.sql
GO
:r database/04_tables/Payo_Users_Registration.sql
GO
:r database/04_tables/Payo_Deposit_Requests.sql
GO
:r database/04_tables/Payo_User_Sessions.sql
GO
:r database/04_tables/Payo_admin_permissions.sql
GO
:r database/04_tables/Payo_Crypto_Market_Staging.sql
GO
:r database/04_tables/Payo_User_KYC_Documents.sql
GO
:r database/04_tables/Payo_Country_List.sql
GO
:r database/04_tables/CoinKlines.sql
GO
:r database/04_tables/CoinMarketSnapshot.sql
GO
:r database/04_tables/Coins.sql
GO
:r database/04_tables/OrderBookSnapshot.sql
GO
:r database/04_tables/Payo_Admin_Role_Permissions.sql
GO
:r database/04_tables/Payo_Admin_Roles.sql
GO
:r database/04_tables/Payo_Admin_Sessions.sql
GO
:r database/04_tables/Payo_Admins.sql
GO
:r database/04_tables/Payo_Audit_Log.sql
GO
:r database/04_tables/Payo_Bonus_Schemes.sql
GO
:r database/04_tables/Payo_Bonus_Transactions.sql
GO
:r database/04_tables/Payo_Crypto_Candles.sql
GO
:r database/04_tables/Payo_Crypto_CanonicalId.sql
GO
:r database/04_tables/Payo_Crypto_Market.sql
GO
:r database/04_tables/Payo_Crypto_Market_Data.sql
GO
:r database/04_tables/Payo_Crypto_OrderBook_Latest.sql
GO
:r database/04_tables/Payo_Currencies.sql
GO
:r database/04_tables/Payo_Deposit_Approvals.sql
GO
:r database/04_tables/Payo_Helpdesk_Question.sql
GO
:r database/04_tables/Payo_Ledger_Entries.sql
GO
:r database/04_tables/Payo_News_Articles.sql
GO
:r database/04_tables/Payo_News_FailedPages.sql
GO
:r database/04_tables/Payo_Otp_verifications.sql
GO
:r database/04_tables/Payo_Partner_Business_Transactions.sql
GO
:r database/04_tables/Payo_Partner_Milestone_Achievements.sql
GO
:r database/04_tables/Payo_Partner_Reward_Transactions.sql
GO
:r database/04_tables/Payo_Partner_Settlements.sql
GO
:r database/04_tables/Payo_Partner_Slab_Reward_Calculations.sql
GO
:r database/04_tables/Payo_Partners.sql
GO
:r database/04_tables/Payo_Payment_Gateways.sql
GO
:r database/04_tables/Payo_Payment_Webhook_Logs.sql
GO
:r database/04_tables/Payo_Province_List.sql
GO
:r database/04_tables/payo_receipts.sql
GO
:r database/04_tables/Payo_Reward_Milestones.sql
GO
:r database/04_tables/Payo_Security_Events.sql
GO
:r database/04_tables/Payo_User_Bonus_Awards.sql
GO
:r database/04_tables/Payo_User_Notification_Preferences.sql
GO
:r database/04_tables/Payo_User_Security_Pins.sql
GO
:r database/04_tables/Payo_Users_Addresses.sql
GO
:r database/04_tables/Payo_Users_login_history.sql
GO
:r database/04_tables/Payo_Withdrawal_Approvals.sql
GO
:r database/04_tables/Payo_Withdrawal_Requests.sql
GO
:r database/05_views/Payo_bbb.sql
GO
:r database/06_indexes/CoinKlines.IX_Kline_Coin_Interval_OpenTime.sql
GO
:r database/06_indexes/CoinMarketSnapshot.IX_Snapshot_Coin_CapturedAt.sql
GO
:r database/06_indexes/OrderBookSnapshot.IX_OrderBook_Coin_CapturedAt.sql
GO
:r database/06_indexes/Payo_Crypto_Candles.IX_Payo_Crypto_Candles_Symbol_TF_Time_Desc.sql
GO
:r database/06_indexes/Payo_Crypto_Candles.UX_Payo_Crypto_Candles_Symbol_TF_Time.sql
GO
:r database/06_indexes/Payo_Crypto_Market.IX_Market_MarketCapRank.sql
GO
:r database/06_indexes/Payo_Crypto_Market.IX_Market_Symbol.sql
GO
:r database/06_indexes/Payo_Crypto_Market.IX_Market_VsCurrency.sql
GO
:r database/06_indexes/Payo_Currencies.IX_Payo_Currencies.sql
GO
:r database/06_indexes/Payo_Deposit_Requests.IX_Payo_Deposit_Requests_1.sql
GO
:r database/06_indexes/Payo_Partner_Business_Transactions.IX_Payo_PBT_Partner_Status.sql
GO
:r database/06_indexes/Payo_Partner_Milestone_Achievements.IX_Payo_PMA_Partner_Status.sql
GO
:r database/06_indexes/Payo_Partner_Reward_Transactions.IX_Payo_PRT_Partner_Status.sql
GO
:r database/06_indexes/Payo_Partner_Slab_Reward_Calculations.IX_Payo_PSRC_Partner_Milestone.sql
GO
:r database/06_indexes/Payo_Partners.IX_Payo_Partners_User.sql
GO
:r database/07_constraints/CoinKlines.sql
GO
:r database/07_constraints/CoinMarketSnapshot.sql
GO
:r database/07_constraints/Coins.sql
GO
:r database/07_constraints/OrderBookSnapshot.sql
GO
:r database/07_constraints/Payo_Admin_Role_Permissions.sql
GO
:r database/07_constraints/Payo_Admin_Sessions.sql
GO
:r database/07_constraints/Payo_Audit_Log.sql
GO
:r database/07_constraints/Payo_Bonus_Schemes.sql
GO
:r database/07_constraints/Payo_Bonus_Transactions.sql
GO
:r database/07_constraints/Payo_Crypto_Candles.sql
GO
:r database/07_constraints/Payo_Crypto_CanonicalId.sql
GO
:r database/07_constraints/Payo_Crypto_Market.sql
GO
:r database/07_constraints/Payo_Crypto_Market_Data.sql
GO
:r database/07_constraints/Payo_Crypto_Market_Staging.sql
GO
:r database/07_constraints/Payo_Crypto_OrderBook_Latest.sql
GO
:r database/07_constraints/Payo_Deposit_Approvals.sql
GO
:r database/07_constraints/Payo_Deposit_Requests.sql
GO
:r database/07_constraints/Payo_Ledger_Entries.sql
GO
:r database/07_constraints/Payo_News_Articles.sql
GO
:r database/07_constraints/Payo_News_FailedPages.sql
GO
:r database/07_constraints/Payo_Otp_verifications.sql
GO
:r database/07_constraints/Payo_Partner_Business_Transactions.sql
GO
:r database/07_constraints/Payo_Partner_Milestone_Achievements.sql
GO
:r database/07_constraints/Payo_Partner_Reward_Transactions.sql
GO
:r database/07_constraints/Payo_Partner_Settlements.sql
GO
:r database/07_constraints/Payo_Partner_Slab_Reward_Calculations.sql
GO
:r database/07_constraints/Payo_Partners.sql
GO
:r database/07_constraints/Payo_Payment_Webhook_Logs.sql
GO
:r database/07_constraints/Payo_Province_List.sql
GO
:r database/07_constraints/payo_receipts.sql
GO
:r database/07_constraints/Payo_Reward_Milestones.sql
GO
:r database/07_constraints/Payo_Security_Events.sql
GO
:r database/07_constraints/Payo_User_Bonus_Awards.sql
GO
:r database/07_constraints/Payo_User_KYC_Documents.sql
GO
:r database/07_constraints/Payo_User_Notification_Preferences.sql
GO
:r database/07_constraints/Payo_User_Security_Pins.sql
GO
:r database/07_constraints/Payo_User_Sessions.sql
GO
:r database/07_constraints/Payo_Users_Addresses.sql
GO
:r database/07_constraints/Payo_Users_login_history.sql
GO
:r database/07_constraints/Payo_Users_Registration.sql
GO
:r database/07_constraints/Payo_Wallets.sql
GO
:r database/07_constraints/Payo_Withdrawal_Approvals.sql
GO
:r database/07_constraints/Payo_Withdrawal_Requests.sql
GO
:r database/08_stored_procedures/FetchAndStoreCryptoData.sql
GO
:r database/08_stored_procedures/GenerateDailyUniqueToken.sql
GO
:r database/08_stored_procedures/GetCountryProvinceListJson.sql
GO
:r database/08_stored_procedures/sp_GenerateIdempotencyKey.sql
GO
:r database/08_stored_procedures/USP_Add_Money_To_Wallet.sql
GO
:r database/08_stored_procedures/USP_ADD_Reward_milestone.sql
GO
:r database/08_stored_procedures/USP_Add_Reward_Milestone_Get.sql
GO
:r database/08_stored_procedures/USP_Admin_Deposit_Approval.sql
GO
:r database/08_stored_procedures/USP_Admin_Get_Pending_Payo_Deposits.sql
GO
:r database/08_stored_procedures/USP_Admin_KYC_Approval_Reject.sql
GO
:r database/08_stored_procedures/USP_Admin_Login.sql
GO
:r database/08_stored_procedures/USP_Admin_Referal_Details.sql
GO
:r database/08_stored_procedures/USP_Admin_Referral_Details.sql
GO
:r database/08_stored_procedures/USP_Admin_Reward_Milestone_Edit.sql
GO
:r database/08_stored_procedures/USP_Admin_Scheme_Bonus_Update_Add.sql
GO
:r database/08_stored_procedures/usp_FetchCryptoNews.sql
GO
:r database/08_stored_procedures/USP_Get_Admin_Bonus_Schemes_Details.sql
GO
:r database/08_stored_procedures/USP_Get_KYC_Details.sql
GO
:r database/08_stored_procedures/USP_Get_KYC_Details_Admin.sql
GO
:r database/08_stored_procedures/USP_Get_Market_Crypto.sql
GO
:r database/08_stored_procedures/USP_Get_Partner_Reward_MilestonesJson.sql
GO
:r database/08_stored_procedures/USP_Get_Reward_Details.sql
GO
:r database/08_stored_procedures/USP_Get_User_Deposit_History.sql
GO
:r database/08_stored_procedures/USP_Get_User_Profile.sql
GO
:r database/08_stored_procedures/USP_Get_Wallet_Details.sql
GO
:r database/08_stored_procedures/usp_GetCoinDetail.sql
GO
:r database/08_stored_procedures/usp_GetCoinMarketList.sql
GO
:r database/08_stored_procedures/usp_HttpGet.sql
GO
:r database/08_stored_procedures/USP_KYC_Documents_Upload.sql
GO
:r database/08_stored_procedures/usp_LoadBinanceIntoStaging.sql
GO
:r database/08_stored_procedures/usp_LoadBinanceKlinesIntoCandles.sql
GO
:r database/08_stored_procedures/usp_LoadCoinGeckoStaging.sql
GO
:r database/08_stored_procedures/usp_MergeMarketStaging.sql
GO
:r database/08_stored_procedures/usp_MergeStagingToFinal.sql
GO
:r database/08_stored_procedures/USP_Money_To_Wallet.sql
GO
:r database/08_stored_procedures/USP_News_Fetch.sql
GO
:r database/08_stored_procedures/USP_Registration_Final.sql
GO
:r database/08_stored_procedures/usp_RunCryptoMarketPipeline.sql
GO
:r database/08_stored_procedures/usp_TruncateStaging.sql
GO
:r database/08_stored_procedures/usp_UpsertCoinKlines.sql
GO
:r database/08_stored_procedures/usp_UpsertCoinMarkets.sql
GO
:r database/08_stored_procedures/usp_UpsertOrderBook.sql
GO
:r database/08_stored_procedures/USP_User_Dashboard.sql
GO
:r database/08_stored_procedures/USP_User_Login.sql
GO
:r database/08_stored_procedures/USP_User_Registrations_Phase2.sql
GO
:r database/08_stored_procedures/USP_User_Resigtrations_Phase1.sql
GO
:r database/08_stored_procedures/USP_User_Tpin_Mpin_Registration.sql
GO
:r database/08_stored_procedures/USP_VerifyOTP.sql
GO
:r database/08_stored_procedures/USP_Wallet_To_Wallet_Transactions.sql
GO
:r database/09_extended_properties/extended_properties.sql
GO
