<<<<<<< HEAD
# Payo Database

SQL Server schema for Payo (`Payo`), kept as one file per object.

## Layout

| Folder | Contents |
|---|---|
| `database/00_create_database.sql` | CREATE DATABASE + database options |
| `database/01_security/` | Users and role membership (**review before sharing**) |
| `database/02_sequences/` | Sequences |
| `database/03_functions/` | User-defined functions |
| `database/04_tables/` | `CREATE TABLE` incl. primary keys |
| `database/05_views/` | Views |
| `database/06_indexes/` | `<Table>.<IndexName>.sql` |
| `database/07_constraints/` | Defaults, foreign keys, CHECK constraints (one file per table) |
| `database/08_stored_procedures/` | Stored procedures |
| `database/09_extended_properties/` | Extended properties (e.g. view designer layout) |
| `migrations/` | Every change made after the baseline, in order |
| `seed-data/` | Master / lookup data only |
| `scripts/build_all.sql` | Builds everything from scratch (SQLCMD mode) |
| `docs/` | Inventory, conventions, review notes |
| `tools/split_schema.py` | Splits a fresh SSMS export into this layout |

## First-time setup (load the Payo script into this structure)

1. In SSMS: right-click the `Payo` database > Tasks > Generate Scripts > all objects > **single file**
   (schema only, no data). Save it as `schema_export.sql` in the repo root (it is git-ignored).
2. Run:

       python tools/split_schema.py schema_export.sql --out .

3. Read the **"REVIEW BEFORE PUSHING"** warnings the tool prints and fix them (see `docs/review-notes.md`).
4. `git diff` / `git status`, then commit.

## Build a database from scratch

Run from the repo root:

    sqlcmd -S <server> -E -i scripts/build_all.sql

(In SSMS, enable Query > SQLCMD Mode and open `scripts/build_all.sql`.)

## Making a change

1. Create a branch: `feature/<short-description>`.
2. Edit the object file under `database/` (the "current state").
3. Add a migration in `migrations/` (copy `_template.sql`) - this is what gets run on existing databases.
4. Open a pull request; a second person reviews.
5. After it is deployed, merge to `main`.

See `docs/conventions.md` for naming and script rules.

## Never commit

Passwords, API keys, encryption passphrases, connection strings, real customer or KYC data,
`.bak` / `.mdf` / `.ldf` files.
=======
# Payo
>>>>>>> ff103c00376856917efdcc873af9966afc80a6a3
