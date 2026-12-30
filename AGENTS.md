# AI Workspace Kit

Users may write in French. Always write responses, code, comments, documentation
and user-facing messages in English.

Prioritize Visual Studio 2026 and GitHub Copilot App, then VS Code. Read
`docs/ai/vs2022-bridge.md` only when using VS 2022 or a client without native skills.

Default to coding. Select only the requested applications in `workspace.json`.
Start at each application's `docs/README.md`, then the relevant business module.
Use one skill from `.github/skills/` for the requested task.

- **Coding** uses `code-context` or `cross-app-change`. Read existing documentation
  and query small excerpts with `tools/Find-ApplicationContext.ps1` or
  `tools/Find-SystemContext.ps1` when useful. Check revision and coverage.
  Missing or stale results call for targeted source and test inspection.
  Never start setup, extraction, schema export or map generation during coding.
- **Setup** uses `init-workspace` on explicit request to clone or move a checkout
  and optionally add templates and APM skills. Do not generate indexes here.
- **Maintenance** uses `analyze-application` only for an explicit refresh.
  Use `extract-database` only for an explicitly requested schema export.
  Keep native exports in `.artifacts/` and NDepend and LLMs out of extractors.

Consumers own outgoing relationships in `docs/architecture/model.c4`. Producers
own contracts. Build references alone do not prove runtime communication.
Preserve application SDKs, tests and CI. Keep tooling SDKs separate. APM deploys
coding skills into each repository. Do not assume parent skill discovery.
