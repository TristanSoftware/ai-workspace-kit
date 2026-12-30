# {{APP_ID}}

Prioritize Visual Studio 2026 and GitHub Copilot App. Read `docs/ai/vs2022-bridge.md`
when using VS 2022 or a client without native skills.

Default to coding. Read `docs/README.md` and the relevant business module.
Use `code-context` for this repository or `cross-app-change` when another
application is involved. Query only short excerpts of existing indexes.
If unavailable or stale, inspect the relevant source, tests and contracts.
Never run installation, documentation generation, schema exports or index
refreshes during coding. Keep the application's SDKs, tests and CI.

This application owns its outgoing dependencies in `docs/architecture/model.c4`
and its published contracts. Document changes to business rules in `docs/modules/`.
