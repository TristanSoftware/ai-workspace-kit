# Mixed .NET Framework and C++ analysis example

Copy the files under `docs/` into the application repository's `docs/` directory.
In `docs/analysis.json`, replace the sample `.csproj` paths with your projects or
use `"projects": []` to discover all C# projects in the repository. The example
uses Visual Studio MSBuild for classic .NET Framework projects.

Each `cpp[].doxyfile` value is relative to the application repository root.
`docs/analysis/` is the location used in this example. To place the native client
configuration at the repository root, set `"doxyfile": "Doxyfile.native-client"`.

The kit starts Doxygen in the application repository root. Set `INPUT` and
`INCLUDE_PATH` in each Doxyfile relative to that root, wherever you store the
Doxyfile. Replace the sample source and header directories with your own and
quote any paths that contain spaces.
