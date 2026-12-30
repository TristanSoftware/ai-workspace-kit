# One source of truth for each dependency

**Each consumer declares its outgoing relationships in its own
`docs/architecture/model.c4`.** LikeC4 combines the application models. The
workspace defines the shared vocabulary and views. It generates one root
element per application ID in `workspace.json`, including repositories that
have yet to be cloned.

## Declare a dependency

In this example, the portal calls the catalog API to list documents. Adapt
the paths and contract to your code before adding the relationship to the
consumer's model.

```c4
model {
  extend portal {
    metadata { reviewStatus 'reviewed' }
    library = component 'Document library'
  }
  portal.library -[http]-> catalog-api 'Lists documents' {
    metadata {
      ownerApp 'portal'
      evidence 'src/app/library/catalog-client.ts:listDocuments'
      contract 'catalog-api:contracts/openapi.yaml#/paths/~1documents'
    }
  }
}
```

Set `reviewStatus` to `unreviewed` or `reviewed` in the application model. The
workspace assigns `missing` if it cannot find the model. An empty, unreviewed
model leaves the application's dependencies unknown.

| Relationship metadata | Meaning |
| --- | --- |
| `ownerApp` | Required ID of the consuming application |
| `evidence` | Required source reference. Use a LikeC4 metadata array for multiple references. |
| `contract` | Location of the contract in the producer's repository |
| `origin` | Reserved for the generator |

Use `http`, `grpc`, `event`, `data` or `file` for declared dependencies. The
generator reserves `build` for extracted compilation references. For events,
the arrow points **from the consumer to the producer** to show which application
depends on the other. The event travels in the opposite direction.

Place resources owned by one application under its root element. Define shared
external resources in [externals.c4](architecture/externals.c4).

## Query the existing model

```powershell
& ./tools/Find-SystemContext.ps1 -Application catalog-api -Direction incoming -Limit 5
```

If the map is absent or outdated, check the relevant consumer models and
producer contracts directly. Keep coding independent of model generation.

## Refresh the map during maintenance

Run `tools/Export-SystemMap.ps1` for a map-only refresh. The regular maintenance
batch already does this once after all requested extractions succeed.

A successful run produces the assembled model, the native `likec4.json` export,
a normalized `dependencies.json` and a `report.json` file. Each relationship
records whether it came from a declaration or an extraction. To explore the
views, run the local `likec4 start` command on the `model` subdirectory listed
in the report.

The exporter checks each declared evidence file relative to the consumer.
Contract paths are relative to the target application unless prefixed with
an application ID. The check covers file existence only. Method names, line
numbers and schema fragments remain for the reviewer to check. The report
lists missing files and unavailable repositories separately. External URLs
are recorded without network access.

An incoming query checks the review status and Git state of every potential
consumer, including those with no known edge. A zero result with incomplete
coverage means that additional consumers may exist. Build references have
a separate count. They come from the [selected .NET index](structure.md#index-selection).
Include a map refresh in maintenance after changes to the application list.

## Migrate older declarations

Move relationships from an application's `docs/dependencies.json` into its
LikeC4 model. Review the migration, then remove the old file. The exporter
rejects legacy declarations to prevent duplicate sources.

See the [LikeC4 language guide](https://likec4.dev/dsl/intro/).
