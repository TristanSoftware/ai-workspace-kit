# AI Workspace Kit

A reusable multi-repository workspace for .NET, Angular and C++ teams. Set up
independent checkouts, give coding assistants focused context from code and
contracts, and map dependencies across repositories. Each application keeps
its own Git history, SDKs, tests and CI. The kit provides shared PowerShell
scripts, documentation templates, Copilot skills and a LikeC4 architecture
model.

The primary clients are **Visual Studio 2026 18.5+** and **GitHub Copilot App**.
VS Code users can open `ai-workspace-kit.code-workspace`. For Visual Studio 2022
or a client without native skills, follow the [VS 2022 bridge](docs/ai/vs2022-bridge.md).

## Example workspace

Five disabled placeholders describe a fictional document library. Run the
[test suite](#tests) to try the kit with temporary Git repositories.

| Repository ID | Stack | Example role |
| --- | --- | --- |
| `portal` | Angular | Browse and search documents |
| `catalog-api` | .NET | Manage document metadata |
| `search-api` | .NET | Serve search queries |
| `indexing-worker` | .NET | Build and update the search index |
| `document-reader` | C++ | Extract text from document files |

## Get started

With Git and PowerShell installed, run this from the workspace root to create
the example directories and populate the VS Code workspace.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -PrepareOnly
```

To adopt the kit, clone it into your team's environment. On a machine with
existing checkouts, [import a list of folders](#import-existing-checkouts).
For a fresh start, [configure the repositories to clone](#start-from-scratch-or-add-one-application).

| Workflow | When to use it | Entry point |
| --- | --- | --- |
| [Coding](#coding) | Everyday questions, changes and reviews | Read relevant modules and look up existing indexes |
| [Setup](#setup) | Import local checkouts, start from scratch or add one application | `Initialize-Workspace.ps1` |
| [Maintenance](#maintenance) | Explicit index refresh, locally or in a CI job | `tools/Update-Knowledge.ps1` |

Run example commands in PowerShell from the workspace root.

## Coding

Open the application's solution in Visual Studio or its repository in Copilot
App. Start at `docs/README.md` inside the application and read the module that
owns the feature. Open the source and tests directly when you know their paths.
For a cross-repository change, start with the affected applications and follow
only relevant contracts and relationships.

When useful, these optional lookups read small excerpts of existing data.

```powershell
& ./tools/Find-ApplicationContext.ps1 -Application catalog-api -Engine dotnet -Pattern '*Document*' -Limit 5
& ./tools/Find-SystemContext.ps1 -Application catalog-api -Direction incoming -Limit 5
```

Check scope, revision and coverage. If an index is missing, partial or outdated,
continue with targeted source, tests and declarations. Never trigger a refresh
as a side effect of coding. No extraction tool or database connection is needed
for these lookups.

**If the portal depends on the catalog API, declare the relationship in the
portal.** The catalog API owns its contract. Build references alone cannot prove
runtime communication. Review changes to business rules and contracts with
the code. See [application layout](docs/structure.md) and
[LikeC4 dependencies](docs/dependencies.md).

For a feature that needs a shared agreement across repositories, use the
optional [OpenSpec store](docs/openspec.md) in `planning/`. This checkout
includes a [working example](planning/openspec/specs/cross-repository-planning/spec.md).
Setup, coding, maintenance and CI all work without OpenSpec. A ticket or PR
can link to the shared Markdown for teammates who don't use the CLI.

## Setup

### Import existing checkouts

Copy [apps.example.json](apps.example.json) to `apps.local.json` and list the
Git checkout folders. Git ignores `*.local.json` in this workspace. Use absolute
paths or paths relative to the JSON file.

```json
[
  "C:/Dev/backend",
  "../my-web-checkout"
]
```

Close Visual Studio and stop tools using these folders. **Import moves each
checkout into `apps/<id>`** on the same volume. Preview the source, destination
and remote first. Remove `-WhatIf` to apply the plan.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -ImportFile ./apps.local.json -WhatIf
```

The list can include standalone checkouts and linked Git worktrees. Import uses
`git worktree move` for linked worktrees, preserving the branch, index, local
files and shared repository. Git applies its move restrictions, including
worktree locks and submodules.

Each checkout needs one local Git `origin` URL. Setup uses its last segment as the ID.
For example, `git@host:team/Catalog.API.git` becomes `catalog-api`, even when
the folder is named `backend`. Supply an explicit ID to resolve a name collision
by replacing a path with `{ "path": "C:/Dev/backend", "id": "store-api" }`.
Use origins without credentials, query strings or fragments.

Setup checks the entire list before moving anything. It adds or enables the
listed applications in [workspace.json](workspace.json), replaces matching
disabled sample remotes and updates the VS Code workspace. A different real
remote under the same ID blocks the import. Other applications stay unchanged.
Checkouts already in their target folders can be registered in place.
After moving, use the registered IDs for future setup commands.

### Start from scratch or add one application

All sample remotes in [workspace.json](workspace.json) start disabled. Set
the URL and enable the desired application. To add another one, register a
unique ID, `apps/<id>` path, remote and enabled flag in the same manifest.
Choose one of the following setup paths.

**New checkout.** Clone one application and copy any missing documentation
templates and instructions. Omit `-Application` for the whole workspace.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -Application catalog-api -InstallDocumentation
```

**Existing standalone checkout.** Close Visual Studio and stop tools working in the
directory. Preview the move from the workspace root, then remove `-WhatIf`
to move the directory, including its branch, staged, untracked and ignored files.

```powershell
& ./.github/skills/init-workspace/scripts/Initialize-Workspace.ps1 -Application catalog-api -ExistingPath 'C:\Dev\catalog-api' -WhatIf
```

### Move checks and optional setup

If a file blocks the move, choose **Retry**, **Stop process**, or **Cancel**.
Setup asks for confirmation with the process name and PID before stopping a
verified process. If the lock owner cannot be identified, close the application
manually and retry. Git locks and move errors without a specific file offer
**Retry** and **Cancel**. Use `-NonInteractive` to fail on a lock without prompting.

The [setup skill](.github/skills/init-workspace/SKILL.md) lists the checks and
limitations. Add `-InstallDocumentation` to copy missing templates. It does
not generate documentation or run extractors. Add `-InstallSkills` if
[Microsoft APM](docs/ai/copilot.md) is available and the application has
a reviewed `apm.yml`. Each repository receives the two coding skills.

## Maintenance

Install the [tooling](docs/tooling.md) on the machine doing the refresh.
Configure each application's `docs/analysis.json`. Choose one batch command.

```powershell
& ./tools/Install-Tooling.ps1 -Node -DotNet
& ./tools/Update-Knowledge.ps1 -Application catalog-api,search-api
# Alternatively, refresh every enabled checkout
& ./tools/Update-Knowledge.ps1 -AllEnabled
```

The batch refreshes code indexes with the configured engines, then exports
one workspace map. It uses existing checkouts and writes to local
`.artifacts/`. A failed extraction fails the batch and leaves the previous
map in place. Successful per-application results remain available. A database
schema export requires a separate explicit request. Business rules, workflows
and architecture declarations remain hand-written.

For a map-only refresh run `tools/Export-SystemMap.ps1`. See the
[maintenance skill](.github/skills/analyze-application/SKILL.md) for a single
engine or project. The extractors use neither NDepend nor LLMs.

A future CI job can invoke the same batch command after checking out the
desired revisions. It will need to make the generated indexes available to
developers. The current CI only tests fixtures. No scheduled refresh or
artifact publication is enabled.

## Repository layout

```text
ai-workspace-kit/
├── workspace.json, ai-workspace-kit.code-workspace
├── .github/skills/               # Shared procedures, scripts and templates
├── integrations/openspec/       # Optional planning CLI and separate lockfile
├── planning/                    # Shared OpenSpec store, versioned in this repo
├── docs/
│   ├── ai/vs2022-bridge.md       # Compatibility guide
│   ├── architecture/*.c4         # Shared vocabulary and system views
│   ├── decisions/                # Decisions that affect multiple applications
│   └── flows/                    # Business workflows across applications
├── tools/                        # Setup, model assembly and targeted queries
├── apps/<id>/                   # Independent repositories ignored by Git here
└── .artifacts/                   # Local exports, logs and source revisions
```

For portal options, see the [Backstage and EventCatalog decision](docs/decisions/0001-documentation-portal.md).

## Tests

Run the core checks with Git and PowerShell. They use temporary repositories and
sample exports to test the scripts and data normalization.

```powershell
& ./tests/Test-Workspace.ps1
```

Add `-Integration` for .NET, `-Architecture` for LikeC4, `-Cpp` for Doxygen or
`-Angular` for Compodoc after installing the corresponding tools.
[Workspace CI](.github/workflows/workspace.yml) runs the .NET, LikeC4 and
Compodoc fixtures on Windows, Linux and macOS, plus Doxygen on Linux. It uses
`-Framework net10.0` for the temporary projects. Application CI stays independent.
Test APM and live databases separately. Review and commit each application's
APM lockfile after the first installation.
