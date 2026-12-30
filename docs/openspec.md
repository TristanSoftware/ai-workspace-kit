# Optional cross-repository planning

Use one [OpenSpec Store](https://github.com/Fission-AI/OpenSpec/blob/v2.5.0/docs-lab/multi-repo/stores.md)
when several teams need to agree on a behavior or rollout. For routine work,
keep using the ticket, application docs and tests. Anyone can read or review
the plan in Git. Neither the CLI nor a spec is a prerequisite for a PR.

## Enable once in a private workspace

Stores is a beta feature in the pinned release. This kit ships with
`openspec.enabled` set to `false` in [workspace.json](../workspace.json).
Omitting the block also disables it. To opt in, set the flag to `true` and
choose a stable `storeId` for the client, for example `library-platform`.
Keep client plans inside the client's private copy of the kit.

With the workspace's Node.js 24+ runtime, run these commands from its root.

```powershell
npm ci --prefix integrations/openspec --ignore-scripts
node ./integrations/openspec setup
```

Commit `workspace.json` and `planning/` together. Setup creates the store
only in a new `planning/` directory. It shares the workspace's Git history.
Keeping it alongside `apps/` prevents an application from discovering the
store as an ancestor project. No application files or APM settings change.

## Join an existing store

Pull the workspace branch with the plan. Only CLI users need to install OpenSpec.

```powershell
npm ci --prefix integrations/openspec --ignore-scripts
node ./integrations/openspec list
node ./integrations/openspec list --specs
```

The launcher registers the checkout under `.artifacts/openspec/` and passes
`--store` for you. It isolates the registry and config per workspace, disables
telemetry and update checks, and refuses a mismatched store ID or CLI version.
If OpenSpec suggests a command, replace `openspec` with
`node ./integrations/openspec` and omit `--store <id>`. From an application
checkout use `node ../../integrations/openspec list`. Git sync is manual.

## One change, several PRs

For example, the portal and catalog API might need to agree on what a user
sees after losing access to a document.

```powershell
node ./integrations/openspec new change document-visibility
node ./integrations/openspec instructions proposal --change document-visibility
node ./integrations/openspec status --change document-visibility
```

Write the plan in `planning/openspec/changes/document-visibility/`. Start with
the ticket, affected application IDs and a testable outcome. Use `instructions`
for the remaining artifacts, including the behavior change in
`specs/<capability>/spec.md`. Link the same plan from each PR. Include
compatibility and deployment order when they matter. The teams choose the
implementation and run their own tests.

Keep contracts with producers, outgoing LikeC4 declarations with consumers
and durable end-to-end flows in [docs/flows](flows/README.md). Link to them.
When the change is delivered, validate, archive and review the resulting
changes to `planning/openspec/specs/` before committing.

```powershell
node ./integrations/openspec validate document-visibility --strict
node ./integrations/openspec archive document-visibility
node ./integrations/openspec validate --all --strict
```

## Disable or upgrade

Set `openspec.enabled` to `false` to stop the launcher. Git retains the plans.
Normal setup, maintenance, coding skills and CI never invoke the launcher.

OpenSpec **2.5.0** and its dependency tree live in a
[separate npm project](../integrations/openspec/package.json). For an upgrade,
review the release and exact pin, regenerate only that lockfile, restore it
with the install command above and run `node --test tests/openspec.test.js`.
The integration test uses temporary Git repositories. Verify an existing
store with `node ./integrations/openspec validate --all --strict` as well.
