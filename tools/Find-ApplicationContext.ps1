#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Application,
    [ValidateSet('dotnet','angular','cpp')][string]$Engine = 'dotnet',
    [ValidateSet('Symbols','Classes','Structure','Packages','References')][string]$Kind = 'Symbols',
    [string]$Pattern = '*',
    [ValidateRange(1,100)][int]$Limit = 20,
    [switch]$LatestAttempt,
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
$app = @(Get-Applications $WorkspaceRoot @($Application))[0]
$base = Join-Path $WorkspaceRoot ".artifacts/apps/$Application/$Engine"
$analysis = Get-AnalysisRun $base -LatestAttempt:$LatestAttempt
if (-not $analysis) {
    Write-Output "No $Engine index for $Application. Check $($app.path)/docs/README.md, the relevant module, source and tests directly."
    return
}
$run = $analysis.path
$files = @{Symbols='classes.csv';Classes='classes.csv';Structure='structure.csv';Packages='packages.csv';References=$(if ($Engine -eq 'dotnet') { 'project-references.csv' } else { 'references.csv' })}
$report = $analysis.report
Write-Output "Extraction: $($report.status); revision: $($report.revision); dirty: $($report.dirty); date: $($report.createdUtc)"
if ($Engine -eq 'dotnet') {
    Write-Output "Project selection: $($analysis.selection)"
    if ($analysis.latestAttempt) {
        $attempt = $analysis.latestAttempt
        Write-Output "Latest attempt: $($attempt.selection) $($attempt.status). Use -LatestAttempt to inspect $base/$($attempt.run)/report.json"
    }
}
$freshness = Get-AnalysisFreshness (Resolve-LocalPath $WorkspaceRoot $app.path) $report
Write-Output "Source: $freshness. Coverage and errors: $run/report.json"
if (-not (Test-Path (Join-Path $run $files[$Kind]))) { throw "$Kind is not available for $Engine. Check report.json." }
$matchesFound = 0
Import-Csv -LiteralPath (Join-Path $run $files[$Kind]) | ForEach-Object {
    foreach ($field in $_.PSObject.Properties) {
        if ([string]$field.Value -like $Pattern) {
            $matchesFound++
            if ($matchesFound -le $Limit) { $_ }
            break
        }
    }
} | ConvertTo-Csv -NoTypeInformation
Write-Output "Shown: $([Math]::Min($Limit,$matchesFound)) / $matchesFound. Refine -Pattern to narrow the result."
