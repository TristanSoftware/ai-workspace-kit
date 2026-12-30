---
name: init-workspace
description: Explicit setup only. Initialize the multi-repository workspace or add an application by cloning or moving an existing checkout, with optional templates and APM coding skills.
---

# Initialize the workspace

From the directory containing `workspace.json`, check the application ID, URL
and enabled flag. For a new checkout run the initialization script.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -Application catalog-api -InstallDocumentation
```

All placeholder remotes start disabled. Replace only the URLs you know, then
enable the entries you need. Use `-Application catalog-api` to limit cloning to one
application. Use `-PrepareOnly` to prepare the directories and VS Code workspace
without cloning. The script preserves existing branches and files and never
runs `git pull` or `git commit`.

## Reuse a local checkout

Only move a checkout when the user explicitly requests relocation. Close
Visual Studio, terminals in that directory and processes using the checkout.
Run a preview first. Remove `-WhatIf` to perform the requested move.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -Application catalog-api -ExistingPath 'C:\Dev\catalog-api' -WhatIf
```

Use one enabled application with a matching `origin`, an independent Git
directory, no linked worktrees and an empty or absent destination on the same
volume. Setup checks Git lock files and tries to open local `.vs` files
exclusively. These checks cannot detect every process or unsaved editor buffer.
Resolve busy files at their source. Never delete locks, stash, clean or reset
to make a checkout movable. A move alone leaves repository contents intact.

## Optional templates and skills

`-InstallDocumentation` adds only missing template files. If APM is installed,
add `-InstallSkills` to deploy the coding skills to the application
repositories. Otherwise, run `tools/Install-AgentSkills.ps1` later. Manage installed
copies through the APM manifest and lockfile. Edit the shared source directly.

Return a brief summary and list any entries that still need configuration.
Stop after setup. Run maintenance only when separately requested.
