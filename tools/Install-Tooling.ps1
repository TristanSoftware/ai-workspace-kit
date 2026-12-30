#requires -Version 5.1
[CmdletBinding()]
param([switch]$Node, [switch]$DotNet, [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot))
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
if (-not $Node -and -not $DotNet) { throw 'Select -Node and/or -DotNet. Doxygen and APM are separate optional prerequisites.' }
$logs = Join-Path $WorkspaceRoot '.artifacts/setup'
if ($Node) {
    $npm = if ($env:OS -eq 'Windows_NT') { 'npm.cmd' } else { 'npm' }
    Invoke-Logged $npm @('ci','--ignore-scripts','--no-audit') $WorkspaceRoot (Join-Path $logs 'npm.log')
    Write-Output 'Node tools restored from package-lock.json.'
}
if ($DotNet) {
    Invoke-Logged 'dotnet' @('tool','restore') $WorkspaceRoot (Join-Path $logs 'dotnet-tools.log')
    Write-Output 'DocFX restored from the local tool manifest.'
}
