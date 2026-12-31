# Application layout

Initialization adds missing template files and preserves existing files and
source directories. Organize documentation by business domain.

```text
apps/catalog-api/
├── Catalog.Api.sln                  # Existing solution
├── src/ … tests/ …                  # Existing source and tests
├── .github/instructions/           # Shared coding instructions deployed by APM
├── .github/skills/                  # Coding skills deployed by APM
├── apm.yml, apm.lock.yaml
├── docs/
│   ├── README.md                    # Index, setup, tests and owners
│   ├── analysis.json                # Engines and projects to analyze
│   ├── ai/vs2022-bridge.md
│   ├── architecture/
│   │   ├── overview.md              # Internal boundaries and decisions
│   │   └── model.c4                 # Components and outgoing dependencies
│   ├── modules/<domain>/README.md    # Rules, entry points, data and tests
│   ├── data/<database>/README.md     # Table ownership and mappings
│   └── contracts/README.md          # Links to the original specifications
└── catalog-info.yaml                # Optional Backstage descriptor
```

Create domain directories as you work, using the names that appear in the
business domain. Follow the `_template.md` files for guidance. Use the generated
index to look up individual classes. Link to existing OpenAPI, AsyncAPI,
Protobuf or JSON Schema contracts where the producer maintains them.

## Index selection

Each extraction writes CSV indexes, native exports, a report and logs to
`.artifacts/apps/<id>/<engine>/<run>/`. Each engine has a separate `latest.json`
that points to its most recent attempt, including partial runs. Running Angular
analysis leaves the .NET results for the same application intact.

For .NET, `latest-full.json` points to the last successful scan of the configured
scope without a `-Project` override. The system exporter and application query
prefer this index, report its revision and surface any later attempt separately.
Use `-LatestAttempt` on the application query to inspect that attempt.
Until a successful full scan exists, both tools use the latest attempt and show
its scope and status. Older reports have an unspecified scope. During coding,
check source directly if the index is stale or missing. Refresh changed
checkouts during [maintenance](../README.md#maintenance).

## Documentation ownership

Keep the system scope, LikeC4 views, shared decisions and cross-application
workflows in the workspace. Review application-specific documentation in the
same merge request as the corresponding code.
