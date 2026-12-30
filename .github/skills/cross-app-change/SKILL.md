---
name: cross-app-change
description: Investigate or implement a change involving several applications using existing dependency declarations, contracts and code indexes.
---

# Work across applications

Begin with the requested applications in `workspace.json`. Read their
`docs/README.md` and relevant modules. Follow only dependencies that affect
the task. In a checkout under `apps/<id>`, the workspace root is two levels up.

When the task names an OpenSpec change, read its relevant Markdown under
`planning/openspec/changes/<id>/` in the workspace or use the supplied link.
Check the shared scenarios and rollout against the requested apps. If the
plan is unavailable, flag the gap and continue with the ticket and contracts.
Do not require the CLI, start a change or archive one during coding.

Choose the direction that answers the question. Use incoming for consumers
of a changed API and outgoing for services used by a caller. From the workspace
root, query existing results only when useful.

```powershell
& ./tools/Find-SystemContext.ps1 -Application catalog-api -Direction incoming -Limit 5
& ./tools/Find-ApplicationContext.ps1 -Application portal -Engine angular -Pattern '*CatalogClient*' -Limit 5
```

Check revision, scope, coverage and file evidence. A build reference alone does
not prove a runtime call. A missing or unreviewed consumer leaves impact unknown.
If the workspace or a reliable index is unavailable, inspect the relevant
consumer models in `docs/architecture/model.c4`, producer contracts, source and
tests directly. Name gaps. Keep full exports and logs out of context.

For implementation, update affected hand-written contracts, outgoing declarations
and workflow notes when the behavior changes. Check compatibility, run the
relevant tests and report any required release order. For investigation, leave
files untouched. Never install tools, run extractors, generate documentation,
export schemas or rebuild the model as part of coding.
