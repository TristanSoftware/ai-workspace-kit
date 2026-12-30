# System overview

Describe the shared business scope, external actors and constraints here. Keep
internal implementation details in each application's `docs/modules/` directory.

- [specification.c4](specification.c4) defines element and relationship types.
- [views.c4](views.c4) defines system-wide views.
- [externals.c4](externals.c4) describes external resources shared by applications.

Each application owns its components and outgoing relationships in
`docs/architecture/model.c4`. See the [dependency guidelines](../dependencies.md).

During coding use `tools/Find-SystemContext.ps1` or read consumer models directly.
During maintenance run `tools/Export-SystemMap.ps1` to assemble, validate and export the model to
`.artifacts/system/<run>/`. The report records input file hashes and application
Git states. Use `-PrepareOnly` to assemble the files without validating them.
