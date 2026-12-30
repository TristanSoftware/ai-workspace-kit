#requires -Version 5.1
[CmdletBinding()]
param([switch]$PrepareOnly, [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot), [string]$ToolingRoot = '')
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
if (-not $ToolingRoot) { $ToolingRoot = $WorkspaceRoot }
$apps = @(Get-Applications $WorkspaceRoot)
$runId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$output = Join-Path $WorkspaceRoot ".artifacts/system/$runId"
$modelRoot = Join-Path $output 'model'
[void][IO.Directory]::CreateDirectory($modelRoot)
$sources = @(); $roots = @('model {'); $buildEdges = @('model {')
$inputs = @(); $status = 'prepared'; $failure = ''
$warnings = [Collections.Generic.List[string]]::new()
$repositories = @{}
function Get-EndpointId($Endpoint) {
    # LikeC4 1.61 and 1.62 export element references as { "model": "app.component" }.
    $id = if ($Endpoint -is [string]) { $Endpoint } else { Get-Field $Endpoint 'model' }
    if ($id -isnot [string] -or [string]::IsNullOrWhiteSpace($id)) {
        throw 'Unexpected LikeC4 relationship endpoint. Expected a model element ID.'
    }
    return $id
}
function Get-ReferenceStatus([string]$AppId, [string]$Reference, [switch]$Contract) {
    # File existence only. Method names, line numbers and schema fragments are
    # locators for the reader. Never fetch an external URI during an export.
    if ($Reference -match '^[a-z][a-z0-9+.-]*://') { return 'external' }
    if ($Contract -and $Reference -match '^([a-z][a-z0-9-]*):(.+)$') {
        $AppId = $Matches[1]
        $Reference = $Matches[2]
    }
    if (-not $repositories.ContainsKey($AppId)) { return 'unknown-application' }
    $repo = $repositories[$AppId]
    if (-not $repo) { return 'repository-unavailable' }
    $file = ($Reference -split '[:#]',2)[0]
    try { $path = Resolve-LocalPath $repo $file }
    catch { return 'invalid-path' }
    if (Test-Path -LiteralPath $path -PathType Leaf) { return 'file-present' }
    return 'file-missing'
}
try {
    foreach ($file in Get-ChildItem (Join-Path $WorkspaceRoot 'docs/architecture') -Filter '*.c4' -File) {
        Copy-Item $file.FullName (Join-Path $modelRoot $file.Name)
    }
    foreach ($app in $apps) {
        $repo = Resolve-LocalPath $WorkspaceRoot $app.path
        $fragment = Join-Path $repo 'docs/architecture/model.c4'
        if (Test-Path (Join-Path $repo 'docs/dependencies.json')) { throw "Migrate $($app.id)/docs/dependencies.json into docs/architecture/model.c4 before exporting. See docs/dependencies.md." }
        $hasModel = Test-Path $fragment
        $roots += ('  {0} = application "{0}"' -f $app.id)
        if (-not $hasModel) { $roots += ('  extend {0} {{ metadata {{ reviewStatus "missing" }} }}' -f $app.id) }
        if ($hasModel) {
            foreach ($file in Get-RepositoryFiles (Split-Path -Parent $fragment) | Where-Object Extension -in @('.c4','.likec4')) {
                $relative = Get-RelativeName (Split-Path -Parent $fragment) $file.FullName
                $target = Resolve-LocalPath $modelRoot ("applications/$($app.id)/$relative")
                Write-Utf8 $target ([IO.File]::ReadAllText($file.FullName))
            }
        }
        $repositories[$app.id] = if (Test-AppRepository $repo) { $repo }
        $state = if ($repositories[$app.id]) { Get-RepositoryState $repo }
        $analyses = @()
        foreach ($engine in @('dotnet','angular','cpp')) {
            $analysis = Get-AnalysisRun (Join-Path $WorkspaceRoot ".artifacts/apps/$($app.id)/$engine")
            if (-not $analysis) { $analyses += @{engine=$engine;status='not-run'}; continue }
            $run = $analysis.path
            $report = $analysis.report
            $analyses += @{
                engine=$engine; status=$report.status; revision=$report.revision; dirty=$report.dirty
                createdUtc=$report.createdUtc; freshness=(Compare-RepositoryState $state $report)
                selection=$analysis.selection; latestAttempt=$analysis.latestAttempt
                report=(Get-RelativeName $WorkspaceRoot (Join-Path $run 'report.json'))
            }
            if ($engine -ne 'dotnet') { continue }
            $refs = Join-Path $run 'project-references.csv'
            if (-not (Test-Path $refs)) { continue }
            foreach ($ref in @(Import-Csv $refs)) {
                foreach ($target in $apps | Where-Object id -ne $app.id) {
                    $targetRoot = (Resolve-LocalPath $WorkspaceRoot $target.path) + [IO.Path]::DirectorySeparatorChar
                    if ($ref.absoluteTarget.StartsWith($targetRoot,[StringComparison]::OrdinalIgnoreCase)) {
                        # A generated compilation link is distinct from declared runtime relations.
                        $origin = (Get-RelativeName $WorkspaceRoot $refs).Replace('"','\"')
                        $buildEdges += ('  {0} -[build]-> {1} "ProjectReference" {{ metadata {{ evidence "{2}" origin "extracted" ownerApp "{0}" }} }}' -f $app.id,$target.id,$origin)
                    }
                }
            }
        }
        $sources += @{application=$app.id;modelPresent=$hasModel;revision=(Get-Field $state 'revision' '');dirty=(Get-Field $state 'dirty' $false);analyses=$analyses}
    }
    Write-Utf8 (Join-Path $modelRoot 'applications.c4') ((($roots + '}') -join "`n") + "`n")
    Write-Utf8 (Join-Path $modelRoot 'extracted.c4') ((($buildEdges + '}') -join "`n") + "`n")
    $inputs = @(Get-ChildItem $modelRoot -Recurse -File | ForEach-Object { @{path=(Get-RelativeName $modelRoot $_.FullName);sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash} })
    if (-not $PrepareOnly) {
        $cli = Get-NodeTool $ToolingRoot 'likec4' 'likec4'
        Invoke-Logged 'node' @($cli,'--version') $WorkspaceRoot (Join-Path $output 'tool-version.log')
        Invoke-Logged 'node' @($cli,'validate',$modelRoot,'--no-layout') $WorkspaceRoot (Join-Path $output 'validate.log')
        Invoke-Logged 'node' @($cli,'export','json',$modelRoot,'--skip-layout','--pretty','-o',(Join-Path $output 'likec4.json')) $WorkspaceRoot (Join-Path $output 'export.log')
        $model = Read-JsonFile (Join-Path $output 'likec4.json')
        if ($model -is [array] -or $null -eq $model.PSObject.Properties['elements'] -or $null -eq $model.PSObject.Properties['relations']) { throw 'Unexpected LikeC4 export format; retain the raw model for diagnosis.' }
        $nodes = @($model.elements.PSObject.Properties | ForEach-Object { $_.Value })
        $edges = @($model.relations.PSObject.Properties | ForEach-Object {
            $edge = $_.Value
            $sourceId = Get-EndpointId $edge.source
            $targetId = Get-EndpointId $edge.target
            $metadata = Get-Field $edge 'metadata' ([pscustomobject]@{})
            $owner = [string](Get-Field $metadata 'ownerApp' '')
            $origin = Get-Field $metadata 'origin' 'declared'
            if ($origin -notin @('declared','extracted')) { throw 'Invalid relation origin.' }
            if (((Get-Field $edge 'kind' '') -eq 'build') -ne ($origin -eq 'extracted')) { throw 'The build relationship kind and extracted origin are reserved for generated compilation references.' }
            if ($owner -notin $apps.id -or ($sourceId -ne $owner -and -not $sourceId.StartsWith($owner + '.'))) { throw "Relationship source must belong to ownerApp: $sourceId" }
            $evidence = @(Get-Field $metadata 'evidence' @())
            if (-not $evidence.Count) { throw "Relationship without evidence: $sourceId -> $targetId" }
            $checks = @(foreach ($ref in $evidence) {
                if ($ref -isnot [string] -or [string]::IsNullOrWhiteSpace($ref)) { throw "Invalid evidence: $sourceId -> $targetId" }
                if ($origin -eq 'extracted') { continue }
                $check = Get-ReferenceStatus $owner $ref
                if ($check -ne 'file-present') { $warnings.Add("$sourceId -> $targetId evidence $ref ($check)") }
                $check
            })
            $contract = Get-Field $metadata 'contract' ''
            $contractStatus = 'unspecified'
            if ($contract) {
                $contractStatus = Get-ReferenceStatus $targetId.Split('.')[0] $contract -Contract
                if ($contractStatus -ne 'file-present') { $warnings.Add("$sourceId -> $targetId contract $contract ($contractStatus)") }
            }
            [pscustomobject]@{
                source=$sourceId; target=$targetId; transport=(Get-Field $edge 'kind' ''); title=(Get-Field $edge 'title' '')
                ownerApp=$owner; evidence=$metadata.evidence; origin=$origin; contract=$contract
                evidenceStatus=$checks; contractStatus=$contractStatus
            }
        })
        foreach ($app in $apps) {
            $node = @($nodes | Where-Object id -eq $app.id)
            if ($node.Count -ne 1 -or (Get-Field (Get-Field $node[0] 'metadata') 'reviewStatus' '') -notin @('missing','unreviewed','reviewed')) { throw "Invalid/missing reviewStatus for $($app.id)." }
        }
        Write-JsonFile (Join-Path $output 'dependencies.json') @{applications=$sources;elements=$nodes;edges=$edges}
        $status = 'complete'
    }
} catch { $status = 'failed'; $failure = $_.Exception.Message }
Write-JsonFile (Join-Path $output 'report.json') @{status=$status;createdUtc=[DateTime]::UtcNow.ToString('o');applications=$sources;inputs=$inputs;error=$failure;warnings=$warnings.ToArray()}
Write-JsonFile (Join-Path $WorkspaceRoot '.artifacts/system/latest.json') @{run=$runId;status=$status}
Write-Output "System model | $status | $($apps.Count) applications | $output"
if ($warnings.Count) { Write-Warning "$($warnings.Count) unresolved references. See $output/report.json" }
if ($status -eq 'failed') { throw "LikeC4 export failed. $failure See $output/report.json" }
