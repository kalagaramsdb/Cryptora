# Review notes from the first export (fix before making the repo public)

## Secrets / risky code
- `usp_LoadCoinGeckoStaging` has the CoinGecko API key as a default parameter value. Default it to `NULL`, pass the key at call time, and **rotate the key**.
- `USP_User_Login` forces the OTP to `1234` for `@uid = 20419`. Remove it (script and live DB).
- Encryption passphrase `'Key'` is hardcoded in ~30 procedures/functions and decrypts mobile, email, wallet address, UPI, session tokens. Move to a certificate-protected symmetric key or an external secret store; at minimum use a strong value.
- `usp_FetchCryptoNews` uses `xp_cmdshell` and a `C:\Scripts\Temp` path. Prefer fetching news from the application layer.
- `USP_User_Login` / `USP_User_Resigtrations_Phase1` return the OTP in the API response. Send it via SMS only.

## Database settings
- `AUTO_CLOSE ON` - normally should be `OFF`.
- `ANSI_NULLS OFF` / `QUOTED_IDENTIFIER OFF` database defaults are deprecated.
- `.mdf` / `.ldf` paths are hard-coded to one machine.
- Several database users are `db_owner`; `backend_service` should only get the rights it needs.

## Naming
- Mixed `fn_` / `UFN_` / unprefixed function names and `USP_` / `usp_` / `sp_` procedure names.
- Typos in physical names (`deposti_uid`, `gateway_paymet_id`, `currancy_name`, `Expiers_at`, `Resigtrations`) - fix via a migration, not by hand-editing the baseline.
