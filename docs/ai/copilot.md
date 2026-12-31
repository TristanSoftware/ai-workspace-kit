# Shared coding guidance in Visual Studio 2026 and GitHub Copilot App

Keep persistent instructions short. Use them to point to the right documents
and explain how to select context. Store task-specific procedures in
`.github/skills/`. Visual Studio 2026 18.5+ and GitHub Copilot App recognize
repository skills. When you open an application, the client reads files from
that repository. It may ignore skills in the parent workspace.

## Install and update the package

Use Microsoft APM 1.0.2 or later. Workspace initialization with
`-InstallDocumentation` adds the [application manifest](../../.github/skills/init-workspace/assets/application/apm.yml)
when the app has none. Its Git dependency pins the shared package to a release
tag, so it also resolves from an application cloned on its own. The first
release must be tagged `coding-v1.0.0` on the merged workspace commit before
applications install it from GitHub.

```powershell
& ./tools/Install-AgentSkills.ps1 -Application catalog-api
# After changing the package ref in apm.yml, update the lock and installed files.
& ./tools/Install-AgentSkills.ps1 -Application catalog-api -Update
```

The script targets `copilot` with `--legacy-skill-paths` to keep skills in
`.github/skills/`, the location the target clients recognize. Shared
instructions land in `.github/instructions/workspace-coding.instructions.md`.
The first install creates the lockfile. Later installs use it in frozen mode.
Review and commit the manifest, lockfile and deployed files in the app so
clients can read them as soon as the repository is checked out. In a standalone
app repository, run `apm install --frozen --target copilot --legacy-skill-paths`
to restore the files from the committed lockfile.

Before updating, move any manual changes from installed copies back to the
shared source or to app-specific instructions. The `-Update` switch runs
without interactive prompts. The script omits `--force` to preserve local
customizations.

## Migrate an existing application

Replace the old workspace skill entries in the app's `apm.yml` with the Git
dependency from the template. Keep the app's other dependencies. From the
app repository, run `apm install --no-frozen --target copilot --legacy-skill-paths`
and review the resulting lockfile and deployed files. Keep app-specific
guidance in the app's instruction files. After verifying that the client loads
the packaged instructions, remove superseded shared text from any existing
`AGENTS.md` or `.github/copilot-instructions.md`.

Apps that use Codex can add `codex` to their manifest targets and run
`apm compile --target codex --single-agents` after installing the package.
APM protects a hand-authored `AGENTS.md` during compilation.

## Maintain the package

The [workspace manifest](../../apm.yml) packages
`code-context` and `cross-app-change` from their existing source directories.
Edit the [common instructions](../../.apm/instructions/workspace-coding.instructions.md)
in `.apm/instructions/`. Setup, analysis and schema export skills are available
in the workspace. When releasing a change, bump the package version and the
template's pinned ref together. Publish the matching `coding-v<version>` Git tag
after testing. Each existing app can adopt the release on its own schedule.

## What requires the workspace

A standalone clone can use the installed coding skills, application
documentation, source and tests. When available, the parent workspace
provides optional read-only lookups. Missing or stale results are a reason
to verify the relevant files directly. Generating new indexes is a separate
[maintenance task](../../README.md#maintenance).

APM's experimental `copilot-app` target supports features such as app workflows.
The native skills used here work without it. This repository enables no scheduled
workflows, hooks or MCP servers.

The [VS 2022 bridge](vs2022-bridge.md) is available for clients without native
skill support. The guide explains how to attach it manually.

## References

- [Visual Studio skills](https://learn.microsoft.com/en-us/visualstudio/ide/copilot-agent-skills?view=visualstudio)
- [Copilot App skills](https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/add-skills)
- [Installing APM packages](https://microsoft.github.io/apm/consumer/install-packages/)
- [Experimental Copilot App target](https://microsoft.github.io/apm/integrations/copilot-app/)
