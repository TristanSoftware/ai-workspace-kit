---
name: extract-database
description: Maintenance only. Export a SQL Server or PostgreSQL schema with SqlPackage or pg_dump when explicitly requested.
---

# Extract a database schema

For code questions or changes, consult existing schema notes, migrations and
mappings. Never connect to a database as a side effect of coding or a regular
code index refresh.

From the workspace root containing `workspace.json`, read `apps/<id>/docs/data/`
to identify the database engine, name and owner. Use the target the user
requested. Never default to production. Ask for the engine, server or database
name if any of them are missing. The script uses existing local authentication.
Keep passwords out of command arguments.

```powershell
# SQL Server with integrated Windows authentication
& ./.github/skills/extract-database/scripts/Export-DatabaseSchema.ps1 `
  -Application catalog-api -Name documents -Engine SqlServer -Server localhost -Database Documents

# PostgreSQL with PGUSER and the local libpq password file
& ./.github/skills/extract-database/scripts/Export-DatabaseSchema.ps1 `
  -Application catalog-api -Name documents -Engine PostgreSQL -Server localhost -Database documents
```

Install `SqlPackage` for SQL Server or `pg_dump` and `pg_restore` for PostgreSQL.
Choose a PostgreSQL client compatible with the server. The script exports DDL
only. It excludes data rows and never runs migrations or restores to a database.

Read the summary, then open `objects.csv` (SQL Server) or `objects.list`
(PostgreSQL) in the reported directory. Filter by object name before reading
definitions. Keep the full schema out of the chat. Check `report.json` for the
source, date and status. The export describes the database you queried. Treat
migrations and code mappings as separate sources.

Document business relationships in `docs/data/<database>/README.md`. Declare
access to an external database in the application's `docs/architecture/model.c4`.

## References

- [SqlPackage Extract](https://learn.microsoft.com/en-us/sql/tools/sqlpackage/sqlpackage-extract)
- [pg_dump](https://www.postgresql.org/docs/current/app-pgdump.html)
- [Writing pg_restore output to a file](https://www.postgresql.org/docs/current/app-pgrestore.html)
