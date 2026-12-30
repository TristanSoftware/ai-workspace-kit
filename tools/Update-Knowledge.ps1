#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Selected')]
param(
    [Parameter(Mandatory,ParameterSetName='Selected')][ValidateNotNullOrEmpty()][string[]]$Application,
    [Parameter(Mandatory,ParameterSetName='All')][switch]$AllEnabled,
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
if ($AllEnabled) {
    $selected = @(Get-Applications $WorkspaceRoot | Where-Object enabled)
} else {
    if (-not $Application) { throw 'Specify applications or -AllEnabled.' }
    $selected = @(Get-Applications $WorkspaceRoot $Application)
}
if (-not $selected.Count) { throw 'No enabled application selected for maintenance.' }

# Do not clone, switch branches, install templates or contact databases here.
$failed = @()
$analyzer = Join-Path $WorkspaceRoot '.github/skills/analyze-application/scripts/Analyze-Application.ps1'
foreach ($app in $selected) {
    try {
        if (-not $app.enabled) { throw 'Application disabled in workspace.json.' }
        $repo = Resolve-LocalPath $WorkspaceRoot $app.path
        if (-not (Test-AppRepository $repo)) { throw 'Missing checkout. Complete setup separately.' }
        if (-not (Test-Path -LiteralPath (Join-Path $repo 'docs/analysis.json') -PathType Leaf)) {
            throw 'Missing docs/analysis.json. Configure the application before maintenance.'
        }
        & $analyzer -WorkspaceRoot $WorkspaceRoot -Application $app.id
    } catch {
        $failed += $app.id
        Write-Warning "$($app.id): $($_.Exception.Message)"
    }
}
if ($failed.Count) {
    throw "Maintenance incomplete for $($failed -join ', '). System map left unchanged. Check per-application reports."
}
& (Join-Path $WorkspaceRoot 'tools/Export-SystemMap.ps1') -WorkspaceRoot $WorkspaceRoot
