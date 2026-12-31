#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Application,
    [switch]$Update,
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
$app = @(Get-Applications $WorkspaceRoot @($Application))[0]
$repo = Resolve-LocalPath $WorkspaceRoot $app.path
if (-not (Test-AppRepository $repo)) { throw "Clone $Application first." }
if (-not (Test-Path (Join-Path $repo 'apm.yml'))) { throw 'Install documentation first, then review apm.yml.' }
# Keep the native .github/skills location common to VS 2026 and Copilot App.
$arguments = @('install','--target','copilot','--legacy-skill-paths')
if ($Update) { $arguments = @('update','--yes','--target','copilot','--legacy-skill-paths') }
elseif (Test-Path (Join-Path $repo 'apm.lock.yaml')) { $arguments += '--frozen' }
Invoke-Logged 'apm' $arguments $repo (Join-Path $WorkspaceRoot ".artifacts/setup/$Application-apm.log")
Write-Output "$Application agent files installed with APM. Review and commit apm.yml, apm.lock.yaml and deployed files."
