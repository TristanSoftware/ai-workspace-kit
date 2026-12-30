#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Application,
    [ValidateSet('both','incoming','outgoing')][string]$Direction = 'both',
    [ValidateRange(1,100)][int]$Limit = 20,
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
$apps = @(Get-Applications $WorkspaceRoot)
if ($Application -notin $apps.id) { throw "Unknown application: $Application" }
$base = Join-Path $WorkspaceRoot '.artifacts/system'
$fallback = "Inspect relevant consumer docs/architecture/model.c4 files and producer contracts directly. Coverage is unknown."
$latestPath = Join-Path $base 'latest.json'
if (-not (Test-Path -LiteralPath $latestPath)) {
    Write-Output "No system index. $fallback"
    return
}
$latest = Read-JsonFile $latestPath
if ($latest.status -ne 'complete') { throw "The latest model was not successfully built. $fallback" }
$run = Resolve-LocalPath $base $latest.run
$model = Read-JsonFile (Join-Path $run 'dependencies.json')
if (Compare-Object @($apps.id) @($model.applications.application)) {
    throw "The application list changed. $fallback"
}
$rows = @($model.edges | Where-Object {
    $outgoing = $_.source -eq $Application -or $_.source.StartsWith($Application + '.')
    $incoming = $_.target -eq $Application -or $_.target.StartsWith($Application + '.')
    ($Direction -ne 'incoming' -and $outgoing) -or ($Direction -ne 'outgoing' -and $incoming)
})
$involved = @($Application) + @($rows | ForEach-Object { $_.source.Split('.')[0]; $_.target.Split('.')[0] })
$gaps = @()
$buildCoverage = 0
foreach ($entry in $model.applications) {
    $showDetails = $entry.application -in $involved
    if (-not $showDetails -and $Direction -eq 'outgoing') { continue }
    $repo = Resolve-LocalPath $WorkspaceRoot "apps/$($entry.application)"
    $state = if (Test-AppRepository $repo) { Get-RepositoryState $repo }
    $freshness = Compare-RepositoryState $state $entry
    $node = @($model.elements | Where-Object id -eq $entry.application)[0]
    # Every other app owns its declarations, including those with no known edge.
    if ($entry.application -ne $Application -and
        ($node.metadata.reviewStatus -ne 'reviewed' -or $freshness -ne 'same-clean-revision')) {
        $gaps += "$($entry.application) ($($node.metadata.reviewStatus), $freshness)"
    }
    if ($entry.application -ne $Application -and $Direction -ne 'outgoing') {
        $dotnet = $entry.analyses | Where-Object engine -eq 'dotnet'
        if ($dotnet -and $dotnet.status -eq 'complete' -and (Get-Field $dotnet 'selection') -eq 'full' -and
            (Compare-RepositoryState $state $dotnet) -eq 'same-clean-revision') {
            $buildCoverage++
        }
    }
    if (-not $showDetails) { continue }
    Write-Output "$($entry.application): model=$($node.metadata.reviewStatus); source=$freshness"
    foreach ($analysis in $entry.analyses) {
        $analysisFreshness = if ($analysis.status -eq 'not-run') { 'not-run' } else { Compare-RepositoryState $state $analysis }
        Write-Output "  $($analysis.engine): $($analysis.status); source=$analysisFreshness"
        if ($analysis.engine -eq 'dotnet' -and $analysis.status -ne 'not-run') {
            Write-Output "    Project selection: $(Get-Field $analysis 'selection' 'unspecified'). Report: $($analysis.report)"
            $attempt = Get-Field $analysis 'latestAttempt'
            if ($attempt) { Write-Output "    Latest attempt at export: $($attempt.selection) $($attempt.status) ($($attempt.run))" }
        }
    }
}
if ($Direction -ne 'outgoing') {
    $possible = $apps.Count - 1
    Write-Output "Incoming declarations: $($possible - $gaps.Count) / $possible potential consumers reviewed at the current clean revision."
    if ($gaps.Count) { Write-Output "Incomplete coverage. Unknown consumers possible: $($gaps -join ', ')." }
    Write-Output "Build coverage: $buildCoverage / $possible other applications have a current full .NET scan."
}
$declared = @($rows | Where-Object origin -eq 'declared')
$build = @($rows | Where-Object origin -eq 'extracted')
Write-Output "Declared relationships: $($declared.Count). Extracted build references: $($build.Count)."
($declared + $build) | Select-Object -First $Limit | ConvertTo-Json -Depth 10
Write-Output "Shown: $([Math]::Min($Limit,$rows.Count)) / $($rows.Count). Provenance: $run/report.json"
