# Maintenance tools and configuration

The generators below are for maintenance. Coding agents use existing indexes
or inspect targeted files directly. No generator is required for a lookup.

| Purpose | Tool | Installation and license |
| --- | --- | --- |
| .NET | MSBuild, NuGet, DocFX 2.81.0 | Use the project's SDK and workloads. Restore DocFX (MIT) from `.config/dotnet-tools.json`. |
| Angular | Compodoc 1.1.32 | Workspace `package.json`, MIT |
| Architecture | LikeC4 1.61.1 | Workspace `package.json`, MIT |
| C++ | Doxygen | Put the executable on `PATH`. Each run records the version. GPL. |
| Skills | Microsoft APM | Separate CLI, Apache-2.0 for the code |
| Databases | pg_dump or SqlPackage | PostgreSQL is open source. Microsoft offers SqlPackage as a free option for SQL Server. |

Use Git and preferably PowerShell 7. The scripts retain PowerShell 5.1 syntax.
The workspace tools require **Node.js 24 or later**. Applications keep their
own Node.js and .NET versions. `Install-Tooling.ps1` uses `npm ci --ignore-scripts`
with the workspace lockfile. For a deliberate tooling upgrade update
`package.json`, run `npm install --package-lock-only --ignore-scripts`, then
restore the tools and run the integration checks. Review both files together.

## Configure an application

Adapt the paths in this sample `docs/analysis.json` for an application that uses
all three engines.

```json
{
  "dotnet": {
    "enabled": true,
    "projects": ["src/Api/Api.csproj"],
    "configuration": "Debug",
    "frameworks": [],
    "msbuild": "dotnet"
  },
  "angular": [{ "id": "web", "tsconfig": "web/tsconfig.app.json" }],
  "cpp": [{ "id": "native", "doxyfile": "docs/analysis/Doxyfile" }]
}
```

### .NET

An empty `projects` array enables automatic discovery of `.csproj` files. For
large applications, list only the projects in scope. JSON exports require
MSBuild 17.8+ and SDK 8+. For classic .NET Framework projects on Windows, set
`msbuild` to `visualstudio`. The report flags partial coverage when projects
fail to load.

The full scan covers the projects, configuration and frameworks selected in
`docs/analysis.json`. Passing `-Project` marks a scan as targeted. To inspect
the results of that particular attempt immediately after running it, use
`Find-ApplicationContext.ps1 -Application catalog-api -Engine dotnet -LatestAttempt`.
See [index selection](structure.md#index-selection) for fallback behavior.

### Angular

Restore dependencies using the application's package manager and lockfile
before running the analysis. Compodoc reads the selected tsconfig. Relationship
names alone cannot confirm that a reference resolves or an HTTP call occurs.

### C++

Create a Doxyfile for the project. Relative paths start at the application
repository root. Set `INPUT`, `FILE_PATTERNS`, `INCLUDE_PATH`, `PREDEFINED`
and exclusions as needed. A minimal configuration might look like this.

```ini
INPUT = src/native include
FILE_PATTERNS = *.h *.hpp *.cpp
RECURSIVE = YES
EXCLUDE_PATTERNS = */build/* */third_party/*
```

The script requests XML output, omits source listings and HTML, and treats
Doxygen warnings as errors. If your Doxygen distribution supports it, use
`CLANG_ASSISTED_PARSING` and `CLANG_DATABASE_PATH` with a `compile_commands.json`
compilation database. Doxygen references cover only part of the C++ call graph.

## Check the results

Review the revision, working tree status, coverage, errors and tool version.
Results from a modified working tree remain unverified. Include configuration
and external dependency changes in the next maintenance run, even when the
Git revision stays the same.

## References

- [DocFX](https://dotnet.github.io/docfx/docs/dotnet-api-docs.html)
- [Compodoc](https://compodoc.app/guides/options.html)
- [Doxygen](https://www.doxygen.nl/manual/config.html)
- [LikeC4 CLI](https://likec4.dev/tooling/cli/)
