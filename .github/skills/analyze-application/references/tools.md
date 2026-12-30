# Extraction formats and limitations

| Engine | Normalized output | Native output |
| --- | --- | --- |
| dotnet | `classes.csv`, `structure.csv`, `project-references.csv`, `packages.csv` | MSBuild and NuGet JSON, DocFX models with members |
| angular | `classes.csv` (symbols), `structure.csv`, `references.csv` | Compodoc `documentation.json` with routes and metadata |
| cpp | `classes.csv` (types and members), `structure.csv`, `references.csv` | Doxygen XML |

`Find-ApplicationContext.ps1 -Engine <engine> -Kind Symbols|Structure|References`
returns up to 20 rows by default. Choose one value for `-Kind`. Only .NET supports
`Packages`. The legacy name `Classes` remains an alias for `Symbols`.

## .NET

Exports require MSBuild 17.8+ and SDK 8+. The local tool manifest pins DocFX.
Set `msbuild` to `visualstudio` to use MSBuild.exe for classic projects on Windows.
DocFX includes private and internal types. Coverage may be incomplete for types
with `<exclude/>` annotations, projects that fail to load or generated code.
NuGet extraction may be partial for projects that use `packages.config`.

## Angular

Restore dependencies in the application repository using its lockfile. The
workspace supplies the Compodoc CLI. Specify the tsconfig files to analyze.
Compodoc may report a target name without resolving it to a unique identifier.

## C++

Keep the Doxyfile in the application repository. Configure include paths, macros,
scope and an optional compilation database. The wrapper requests XML, omits full
source listings and treats warnings as errors. Doxygen's parser determines which
relationships appear in the export. It cannot provide full compiler coverage.

## Running the tools

The scripts do not start the application. Package restore, MSBuild evaluation
and generators can run repository tasks. Use them only on trusted team code.
The .NET switch `-NoRestore` assumes the tools and packages are already available.

## References

- [MSBuild](https://learn.microsoft.com/en-us/visualstudio/msbuild/evaluate-items-and-properties)
- [DocFX](https://dotnet.github.io/docfx/docs/dotnet-api-docs.html)
- [Compodoc](https://compodoc.app/guides/options.html)
- [Doxygen](https://www.doxygen.nl/manual/config.html)
