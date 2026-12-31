---
description: Coding workflow and documentation ownership for AI Workspace Kit applications.
applyTo: "**"
---

Prioritize Visual Studio 2026 and GitHub Copilot App. Read
`docs/ai/vs2022-bridge.md` when using VS 2022 or a client without native skills.

Default to coding. Start at `docs/README.md` and the relevant business module.
Use `code-context` for one application or `cross-app-change` when another
application is involved. Query only short excerpts of existing indexes. If the
workspace or a reliable index is unavailable, inspect the relevant source,
tests and contracts directly. Keep full exports out of chat.

Never run setup, generate documentation, export schemas or refresh indexes
during coding. Preserve the application's SDKs, tests and CI.

Declare outgoing dependencies in the consuming application's
`docs/architecture/model.c4`. Keep published contracts with the producer and
document changes to business rules in `docs/modules/`.
