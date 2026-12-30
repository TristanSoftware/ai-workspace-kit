---
name: analyze-application
description: Maintenance only. Refresh generated .NET, Angular or C++ indexes or rebuild the workspace architecture map on explicit request.
---

# Refresh generated knowledge

Use only for an explicit maintenance task. For code questions, reviews, fixes
and implementation, use the coding skills and existing data even when stale.

Find the workspace root containing both `workspace.json` and `tools/Common.ps1`.
From an application under `apps/`, go up two directories. Run commands from that
root. Start with `apps/<id>/docs/analysis.json` and the relevant section of the
[tool reference](references/tools.md).

```powershell
& ./tools/Update-Knowledge.ps1 -Application catalog-api
```

The maintenance command refreshes the selected apps and exports the map once.
Use `-AllEnabled` only for an explicitly requested batch. For a map-only
refresh, use `tools/Export-SystemMap.ps1`. Leave setup, live schemas and
hand-written business documentation outside the batch.

For a single engine, run
`.github/skills/analyze-application/scripts/Analyze-Application.ps1 -Application catalog-api`
with `-Engine dotnet`, `-Engine angular` or `-Engine cpp`.
The default, `all`, runs every configured engine. With `-Engine dotnet`, use
`-Project src/Api/Api.csproj` to select one project. After a targeted run, pass
`-LatestAttempt` to `Find-ApplicationContext.ps1` to query that run. Otherwise the
query and system export prefer the last successful full .NET scan. Check its
revision and the latest attempt status separately. Limit analysis to the
application in question. Reuse a current report and rerun the analysis after
changes to the source or configuration.

The extractors run without LLMs. They write to `.artifacts/apps/<id>/<engine>/`
and return a short summary. Keep native exports and logs out of the chat.
Query the index, then open only the relevant source files. Check `report.json`
for errors, coverage and revision. Explicitly flag partial results.

DocFX lists types, Compodoc lists Angular declarations and Doxygen reports the
symbols and relationships its parser recognizes. None provides a complete call
graph here. Record confirmed HTTP, event and database dependencies in the
consumer's LikeC4 model at `docs/architecture/model.c4`.
