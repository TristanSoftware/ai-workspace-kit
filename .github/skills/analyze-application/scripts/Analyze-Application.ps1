#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Application,
    [ValidateSet('all','dotnet','angular','cpp')][string]$Engine = 'all',
    [string[]]$Project = @(),
    [switch]$NoRestore,
    [string]$WorkspaceRoot = ''
)
# Also works when APM deploys this skill inside an application repository.
if (-not $WorkspaceRoot) {
    $candidate = $PSScriptRoot
    while ($candidate -and -not ((Test-Path (Join-Path $candidate 'workspace.json')) -and (Test-Path (Join-Path $candidate 'tools/Common.ps1')))) { $candidate = Split-Path -Parent $candidate }
    if (-not $candidate) { throw 'Run within the team workspace or pass -WorkspaceRoot.' }
    $WorkspaceRoot = $candidate
}
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
$app = @(Get-Applications $WorkspaceRoot @($Application))[0]
$repo = Resolve-LocalPath $WorkspaceRoot $app.path
$config = Read-JsonFile (Join-Path $repo 'docs/analysis.json')
$selected = @(if ($Engine -eq 'all') {
    if (Get-Field (Get-Field $config 'dotnet') 'enabled' $true) { 'dotnet' }
    if (@(Get-Field $config 'angular' @()).Count) { 'angular' }
    if (@(Get-Field $config 'cpp' @()).Count) { 'cpp' }
} else { $Engine })
if (-not $selected.Count) { throw 'No analysis engine configured in docs/analysis.json.' }
if ($Project.Count -and $Engine -ne 'dotnet') { throw '-Project requires -Engine dotnet.' }
$failed = @()
foreach ($item in $selected) {
    try {
        $arguments = @{Application=$Application;WorkspaceRoot=$WorkspaceRoot}
        switch ($item) {
            'dotnet' { & (Join-Path $PSScriptRoot 'Analyze-DotNet.ps1') @arguments -Project $Project -NoRestore:$NoRestore }
            'angular' { & (Join-Path $PSScriptRoot 'Analyze-Angular.ps1') @arguments }
            'cpp' { & (Join-Path $PSScriptRoot 'Analyze-Cpp.ps1') @arguments }
        }
    } catch { $failed += $item; Write-Warning "${item}: $($_.Exception.Message)" }
}
if ($failed.Count) { throw "Incomplete analysis: $($failed -join ', '). Inspect per-engine reports." }
