#requires -Version 5.1
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Application, [Parameter(Mandatory)][string]$WorkspaceRoot, [string]$ToolingRoot = '')
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
if (-not $ToolingRoot) { $ToolingRoot = $WorkspaceRoot }
. (Join-Path $WorkspaceRoot 'tools/Convert-Extraction.ps1')
$app = @(Get-Applications $WorkspaceRoot @($Application))[0]
$repo = Resolve-LocalPath $WorkspaceRoot $app.path
if (-not (Test-AppRepository $repo)) { throw "Clone $Application first." }
$projects = @(Get-Field (Read-JsonFile (Join-Path $repo 'docs/analysis.json')) 'angular' @())
if (-not $projects.Count) { throw 'Configure angular entries (id, tsconfig) in docs/analysis.json.' }
$initial = Get-RepositoryState $repo
$run = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$output = Join-Path $WorkspaceRoot ".artifacts/apps/$Application/angular/$run"
$symbols = @(); $references = @(); $errors = @(); $coverage = @(); $ids = @{}
foreach ($project in $projects) {
    try {
        if ($project.id -notmatch '^[a-z][a-z0-9-]*$' -or $ids.ContainsKey($project.id)) { throw 'Invalid/duplicate Angular project id.' }
        $ids[$project.id] = $true
        $tsconfig = Resolve-LocalPath $repo $project.tsconfig
        if (-not (Test-Path $tsconfig -PathType Leaf)) { throw "Missing tsconfig: $tsconfig" }
        $raw = Join-Path $output "raw/$($project.id)"
        $cli = Get-NodeTool $ToolingRoot '@compodoc/compodoc' 'compodoc'
        Invoke-Logged 'node' @($cli,'--version') $repo (Join-Path $output 'tool-version.log')
        # Compodoc resolves the config against the process's physical working
        # directory, which can differ from an absolute path via a macOS alias.
        Invoke-Logged 'node' @($cli,'-p',(Get-RelativeName $repo $tsconfig),'-d',$raw,'--exportFormat','json','--disableGraph') $repo (Join-Path $output "$($project.id).log")
        $result = Convert-Compodoc (Join-Path $raw 'documentation.json') $project.id
        $symbols += $result.symbols; $references += $result.references
        $coverage += @{project=$project.id;status='extracted';tsconfig=$project.tsconfig}
    } catch { $errors += $_.Exception.Message; $coverage += @{project=(Get-Field $project 'id' '?');status='failed'} }
}
Write-CsvFile (Join-Path $output 'classes.csv') $symbols
Write-CsvFile (Join-Path $output 'references.csv') $references
Write-CsvFile (Join-Path $output 'structure.csv') @($symbols | Select-Object project,source -Unique)
$final = Get-RepositoryState $repo
if ($initial.revision -ne $final.revision) { $errors += 'Git revision changed during extraction.' }
$status = if ($errors.Count) { 'partial' } else { 'complete' }
Write-JsonFile (Join-Path $output 'report.json') @{application=$Application;engine='angular';status=$status;revision=$initial.revision;dirty=($initial.dirty -or $final.dirty);createdUtc=[DateTime]::UtcNow.ToString('o');coverage=$coverage;errors=$errors;scope='Compodoc declarations and syntactic relations. Not a complete runtime or HTTP call graph. Routes and full metadata remain in raw/documentation.json.'}
Write-JsonFile (Join-Path (Split-Path -Parent $output) 'latest.json') @{run=$run;status=$status}
Write-Output "$Application | angular | $status | $($symbols.Count) symbols | $($errors.Count) errors"
Write-Output "Outputs: $output"
if ($errors.Count) { throw 'Angular extraction incomplete; see report.json.' }
