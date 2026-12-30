---
name: code-context
description: Answer code questions, debug, review or implement a change in one application using existing documentation, source, tests and optional read-only index lookups.
---

# Work in one application

1. Start in the requested repository. If starting from the workspace, resolve
   its path in `workspace.json`. Read `docs/README.md` and just the relevant
   business module. Follow its entry points, rules and test instructions.
   If the task links an OpenSpec change, read the relevant Markdown when
   available. No CLI is required. Flag missing context and keep working from
   the ticket, application contracts and tests.
2. If the file is already known, open it directly. Otherwise use a narrow lookup
   if the parent workspace is available. From `apps/<id>`, the workspace is
   two levels up. Run the example from the workspace root with the actual ID,
   engine (`dotnet`, `angular` or `cpp`) and search term.

   ```powershell
   & ./tools/Find-ApplicationContext.ps1 -Application catalog-api -Engine dotnet -Pattern '*Document*' -Limit 5
   ```

3. Check revision, scope and coverage. Verify hits against source. When the
   workspace or index is absent, stale or partial, search only the relevant
   source folders, contracts and tests. Mention uncertainty when it matters.
4. For implementation, change only the requested behavior and run the
   application's relevant tests. Update hand-written rules only when they
   change. Follow a cross-repository dependency only when the task needs it.

Keep full exports and logs out of context. Never install tools, generate
documentation, refresh indexes, export schemas or rebuild a map during coding.
