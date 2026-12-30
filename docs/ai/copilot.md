# Sharing skills in Visual Studio 2026 and GitHub Copilot App

Keep persistent instructions short. Use them to point to the right documents
and explain how to select context. Store task-specific procedures in
`.github/skills/`. Visual Studio 2026 18.5+ and GitHub Copilot App recognize
repository skills. When you open an application, the client reads files from
that repository. It may ignore skills in the parent workspace.

## Install and update skills

Install Microsoft APM separately. Workspace initialization with
`-InstallDocumentation` adds `apm.yml` to each application that lacks one. The
manifest references only `code-context` and `cross-app-change` by local path.
`init-workspace`, `analyze-application` and `extract-database` stay in the
workspace. The last two are for explicitly requested maintenance.

For existing repositories, setup preserves the current files. Review
`apm.yml` alongside the [template](../../.github/skills/init-workspace/assets/application/apm.yml).
Replace the old analysis and schema skill entries with `code-context` and
keep `cross-app-change`. Merge the updated coding instructions into any
customized files. After updating APM, review the lockfile and installed
folders for obsolete skill copies.

```powershell
& ./tools/Install-AgentSkills.ps1 -Application catalog-api
# After reviewing changes to the shared skills, update the installed copies.
& ./tools/Install-AgentSkills.ps1 -Application catalog-api -Update
```

The script targets `copilot` with `--legacy-skill-paths` to keep skills in
`.github/skills/`, the location the target clients recognize. The first install
creates the lockfile. Later installs use the existing lockfile in frozen mode.
Review and commit the generated files in the application repository.

Before updating, move any manual changes from installed copies back to the
shared source and review them. The `-Update` switch runs the update without
interactive prompts. The script omits `--force` to preserve local customizations.

## What requires the workspace

A standalone clone can use the installed coding skills, application
documentation, source and tests. When available, the parent workspace
provides optional read-only lookups. Missing or stale results are a reason
to verify the relevant files directly. Generating new indexes is a separate
[maintenance task](../../README.md#maintenance).

APM's experimental `copilot-app` target supports features such as app workflows.
The native skills used here work without it. This repository enables no scheduled
workflows, hooks or MCP servers.

Both the shared and application-specific instructions point to the
[VS 2022 bridge](vs2022-bridge.md) when needed. The guide explains how to attach
it manually if the client does not follow Markdown links.

## References

- [Visual Studio skills](https://learn.microsoft.com/en-us/visualstudio/ide/copilot-agent-skills?view=visualstudio)
- [Copilot App skills](https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-cloud-agent/add-skills)
- [Installing APM packages](https://microsoft.github.io/apm/consumer/install-packages/)
- [Experimental Copilot App target](https://microsoft.github.io/apm/integrations/copilot-app/)
