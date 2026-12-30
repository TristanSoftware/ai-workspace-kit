#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Application, [Parameter(Mandatory)][string]$WorkspaceRoot)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
. (Join-Path $WorkspaceRoot 'tools/Convert-Extraction.ps1')
$app = @(Get-Applications $WorkspaceRoot @($Application))[0]
$repo = Resolve-LocalPath $WorkspaceRoot $app.path
if (-not (Test-AppRepository $repo)) { throw "Clone $Application first." }
$projects = @(Get-Field (Read-JsonFile (Join-Path $repo 'docs/analysis.json')) 'cpp' @())
if (-not $projects.Count) { throw 'Configure cpp entries (id, doxyfile) in docs/analysis.json.' }
$initial = Get-RepositoryState $repo
$run = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$output = Join-Path $WorkspaceRoot ".artifacts/apps/$Application/cpp/$run"
$symbols = @(); $references = @(); $errors = @(); $coverage = @(); $ids = @{}
foreach ($project in $projects) {
    try {
        if ($project.id -notmatch '^[a-z][a-z0-9-]*$' -or $ids.ContainsKey($project.id)) { throw 'Invalid/duplicate C++ project id.' }
        $ids[$project.id] = $true
        $doxyfile = Resolve-LocalPath $repo $project.doxyfile
        if (-not (Test-Path $doxyfile -PathType Leaf)) { throw "Missing Doxyfile: $doxyfile" }
        $raw = Join-Path $output "raw/$($project.id)"
        if (($doxyfile + $raw) -match '["\r\n]') { throw 'Doxygen paths cannot contain quotes or newlines.' }
        $effective = Join-Path $raw 'Doxyfile'
        $configuration = @(
            ('@INCLUDE = "{0}"' -f $doxyfile.Replace('\','/')),
            ('OUTPUT_DIRECTORY = "{0}"' -f $raw.Replace('\','/')),
            'GENERATE_XML = YES','XML_OUTPUT = xml','XML_PROGRAMLISTING = NO',
            'GENERATE_HTML = NO','GENERATE_LATEX = NO','GENERATE_RTF = NO',
            'GENERATE_MAN = NO','GENERATE_DOCBOOK = NO','INLINE_SOURCES = NO',
            'VERBATIM_HEADERS = NO','EXTRACT_ALL = YES',
            'EXTRACT_PRIVATE = YES','EXTRACT_STATIC = YES','QUIET = YES',
            'REFERENCES_RELATION = YES','REFERENCED_BY_RELATION = YES',
            'WARN_AS_ERROR = YES'
        )
        Write-Utf8 $effective (($configuration -join "`n") + "`n")
        Invoke-Logged 'doxygen' @('--version') $repo (Join-Path $output 'tool-version.log')
        Invoke-Logged 'doxygen' @($effective) $repo (Join-Path $output "$($project.id).log")
        $result = Convert-Doxygen (Join-Path $raw 'xml') $project.id
        $symbols += $result.symbols; $references += $result.references
        $coverage += @{project=$project.id;status='extracted';doxyfile=$project.doxyfile}
    } catch { $errors += $_.Exception.Message; $coverage += @{project=(Get-Field $project 'id' '?');status='failed'} }
}
Write-CsvFile (Join-Path $output 'classes.csv') $symbols
Write-CsvFile (Join-Path $output 'references.csv') $references
Write-CsvFile (Join-Path $output 'structure.csv') @($symbols | Select-Object project,source -Unique)
$final = Get-RepositoryState $repo
if ($initial.revision -ne $final.revision) { $errors += 'Git revision changed during extraction.' }
$status = if ($errors.Count) { 'partial' } else { 'complete' }
Write-JsonFile (Join-Path $output 'report.json') @{application=$Application;engine='cpp';status=$status;revision=$initial.revision;dirty=($initial.dirty -or $final.dirty);createdUtc=[DateTime]::UtcNow.ToString('o');coverage=$coverage;errors=$errors;scope='Doxygen declarations, inheritance, includes and available member references. Coverage depends on INPUT, defines, includes and parser configuration; not compiler-level or runtime completeness.'}
Write-JsonFile (Join-Path (Split-Path -Parent $output) 'latest.json') @{run=$run;status=$status}
Write-Output "$Application | cpp | $status | $($symbols.Count) symbols | $($errors.Count) errors"
Write-Output "Outputs: $output"
if ($errors.Count) { throw 'C++ extraction incomplete; see report.json.' }
