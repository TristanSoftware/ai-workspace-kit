---
name: init-workspace
description: Explicit setup only. Import existing Git checkouts from a JSON list, initialize the workspace or add one application by cloning or moving a checkout. Optionally install templates and APM coding skills.
---

# Initialize the workspace

Run setup from the directory containing `workspace.json`. Only move checkouts
when the user explicitly requests relocation. Close Visual Studio, terminals in
those directories and processes using the checkouts. Preview moves first.
Remove `-WhatIf` to perform the requested moves.

## Import a list of existing checkouts

Copy `apps.example.json` to `apps.local.json`. Use a JSON array with one or more
paths, absolute or relative to that file. Use an object with an explicit ID if
two repositories would get the same name.

```json
[
  "C:/Dev/backend",
  "../my-web-checkout",
  { "path": "C:/Dev/other/backend", "id": "other-backend" }
]
```

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -ImportFile ./apps.local.json -WhatIf
```

Each checkout needs one local `origin` URL. Setup strips the trailing slash
and `.git`, lowercases the last segment and replaces punctuation with hyphens.
Numeric names receive an `app-` prefix. Check the preview for conflicts and
keep credentials out of the shared manifest. Use an ignored `*.local.json`
file for machine-specific paths.

Import validates all moves, relocates checkouts to `apps/<id>` and merges
enabled entries into `workspace.json`. Matching disabled examples can be
replaced. Checkouts already at their destination stay there. Only listed
checkouts receive optional setup. Omit `-Application`, `-ExistingPath` and
`-PrepareOnly` when importing.

The list can mix standalone checkouts and linked Git worktrees. Import moves
linked worktrees with Git so their branch, index, local files and shared
repository are preserved. Git applies its move restrictions, including
worktree locks and submodules.

## Clone configured applications

Check the application ID, URL and enabled flag in `workspace.json`.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -Application catalog-api -InstallDocumentation
```

All placeholder remotes start disabled. Replace only the URLs you know, then
enable the entries you need. Use `-Application catalog-api` to limit cloning to one
application. Use `-PrepareOnly` to prepare the directories and VS Code workspace
without cloning. The script preserves existing branches and files and never
runs `git pull` or `git commit`.

## Reuse a local checkout

For one application already registered and enabled, use a standalone checkout
with a matching `origin`. Use `-ImportFile` for linked worktrees.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -Application catalog-api -ExistingPath 'C:\Dev\catalog-api' -WhatIf
```

## Checks for all moves

Use empty or absent destinations on the same volume. Keep the main checkout
in place while it has linked worktrees. Setup checks Git lock files and tries
to open local `.vs` files exclusively. These checks cannot detect every
process or unsaved editor buffer.
Resolve busy files at their source. Never delete locks, stash, clean or reset
to make a checkout movable. A move alone leaves repository contents intact.

## Optional templates and skills

`-InstallDocumentation` adds only missing template files. If APM is installed,
add `-InstallSkills` to deploy the shared coding skills and instructions to the
application repositories. Otherwise, run `tools/Install-AgentSkills.ps1` later.
Manage installed copies through the APM manifest and lockfile. Edit the shared
source directly.

Return a brief summary and list any entries that still need configuration.
Stop after setup. Run maintenance only when separately requested.
