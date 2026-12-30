# Visual Studio 2022 bridge

## Why this guide exists

The workspace's normal workflow relies on repository instructions and skills:
the client reads a task's `SKILL.md` and follows the procedure with the relevant
application documentation. Visual Studio 2022 and other clients may not discover
skills or follow links to instructions automatically. This guide provides the
manual steps for those cases: attach the relevant files to the chat, select the
procedure yourself and run its commands when the client cannot.

The bridge is a compatibility guide, not a separate tool or a replacement for
the application's SDK. Use the normal native-skill workflow when the client
supports it.

## Workflow

Use this workflow in Visual Studio 2022 or any client without native skills.
The primary clients are Visual Studio 2026 and GitHub Copilot App. Each application
keeps the SDK specified in its own repository.

1. Read the repository's Copilot instructions and the application's `docs/README.md`.
   Visual Studio may not load a linked Markdown file automatically. If this guide
   does not open from the instructions, attach it to the chat along with the
   relevant `SKILL.md`.
2. Find the workspace root by looking for both `workspace.json` and `tools/Common.ps1`.
   From `apps/<id>`, go up two directories. If you have only the application
   repository, you also need the workspace to run the shared scripts.
3. Choose one procedure under `.github/skills/` for the task. Use `code-context`
   for work in one application or `cross-app-change` for changes across applications.
   Setup and maintenance procedures are for explicit requests.
4. If the chat cannot run scripts, give the developer the relevant PowerShell
   command. Read the summary and a short excerpt from the index. Keep full logs
   and class lists on disk.

For coding, run these optional read-only lookups from the workspace root. Replace
`catalog-api` with the application ID and choose `dotnet`, `angular` or `cpp` for the
engine. If results are missing or stale, inspect the relevant source and tests.

```powershell
& ./tools/Find-ApplicationContext.ps1 -Application catalog-api -Engine dotnet -Pattern '*Document*' -Limit 20
& ./tools/Find-SystemContext.ps1 -Application catalog-api
```

PowerShell 7 is recommended. The scripts use PowerShell 5.1 syntax. Do not assume
that VS 2022 supports native skills, custom agents, subagents or autonomous
execution. Use VS 2026 if VS 2022 does not support the application's SDK.
