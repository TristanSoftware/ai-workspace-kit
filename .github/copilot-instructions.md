# AI Workspace Kit

Prioritize Visual Studio 2026 and GitHub Copilot App. In Visual Studio 2022 or a
client without native skills, read the [VS 2022 bridge](../docs/ai/vs2022-bridge.md).
Apply the task boundaries below to every client.

Default to coding. Select the requested application in `workspace.json`, read its
`docs/README.md` and relevant business module. Use `code-context` for one app or
`cross-app-change` for connected apps. Look up only small existing excerpts with
`tools/Find-ApplicationContext.ps1` or `tools/Find-SystemContext.ps1`. Verify
findings against source and tests. If an index is missing, partial or outdated,
report the limitation and inspect relevant files directly.

Never run setup, documentation generators, schema extraction or model exports
for coding tasks. Use `init-workspace` only for explicit setup. Reserve
`analyze-application` for explicit maintenance and `extract-database` for explicit
schema exports. Consumers own outgoing dependencies, producers own contracts.
