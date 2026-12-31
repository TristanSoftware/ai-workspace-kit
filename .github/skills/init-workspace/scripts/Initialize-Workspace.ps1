#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Application = @(),
    [switch]$PrepareOnly,
    [switch]$InstallDocumentation,
    [switch]$InstallSkills,
    [ValidateNotNullOrEmpty()][string]$ExistingPath,
    [string]$WorkspaceRoot = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))),
    [switch]$NonInteractive,
    [ValidateNotNullOrEmpty()][string]$ImportFile
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
$import = $PSBoundParameters.ContainsKey('ImportFile')
$move = $PSBoundParameters.ContainsKey('ExistingPath')
if ($import -and ($move -or $PSBoundParameters.ContainsKey('Application') -or $PrepareOnly)) {
    throw 'Use -ImportFile without -Application, -ExistingPath or -PrepareOnly.'
}
$originalJson = [IO.File]::ReadAllText((Join-Path $WorkspaceRoot 'workspace.json'))
$manifest = $originalJson | ConvertFrom-Json
$all = @(Get-Applications $WorkspaceRoot -Manifest $manifest)
$logRoot = Join-Path $WorkspaceRoot '.artifacts/setup'
if ($move -or $import) {
    . (Join-Path $PSScriptRoot 'CheckoutLock.ps1')
    . (Join-Path $PSScriptRoot 'CheckoutMove.ps1')
}
if ($import) {
    . (Join-Path $PSScriptRoot 'ImportCheckouts.ps1')
    $plan = @(Get-CheckoutImportPlan $WorkspaceRoot $manifest $ImportFile)
    $all = @(Get-Applications $WorkspaceRoot -Manifest $manifest)
    $selected = @($plan | ForEach-Object { $_.App })
    foreach ($entry in $plan) {
        if (-not $entry.InPlace) {
            Move-Checkout $WorkspaceRoot $entry.App $entry.Source -NonInteractive:$NonInteractive -CheckOnly -ExpectedGitLayout $entry.GitLayout
        }
        Write-Output "$($entry.App.id): $($entry.Source) -> $($entry.App.path) ($($entry.App.remote))"
    }
    if (-not $PSCmdlet.ShouldProcess($WorkspaceRoot, "Import $($plan.Count) checkouts and update workspace.json")) { return }
    Import-Checkouts $WorkspaceRoot $manifest $plan $originalJson -NonInteractive:$NonInteractive
} else {
    $selected = @(Get-Applications $WorkspaceRoot $Application -Manifest $manifest)
    if ($move) {
        if ($PrepareOnly -or $Application.Count -ne 1 -or -not $selected[0].enabled) {
            throw 'Moving a checkout requires one enabled -Application and cannot use -PrepareOnly.'
        }
        $app = $selected[0]
        $source = Resolve-CheckoutPath $ExistingPath
        $destination = Resolve-LocalPath $WorkspaceRoot $app.path
        Move-Checkout $WorkspaceRoot $app $source -NonInteractive:$NonInteractive -CheckOnly
        if (-not $PSCmdlet.ShouldProcess($source, "Move the entire checkout to $destination")) { return }
        [void](Move-Checkout $WorkspaceRoot $app $source -NonInteractive:$NonInteractive)
        Write-Output "$($app.id): moved $source to $destination"
    } elseif (-not $PSCmdlet.ShouldProcess($WorkspaceRoot, 'Initialize workspace')) { return }
    foreach ($app in $all) { [void][IO.Directory]::CreateDirectory((Resolve-LocalPath $WorkspaceRoot $app.path)) }
}
foreach ($app in $selected) {
    $repo = Resolve-LocalPath $WorkspaceRoot $app.path
    if (-not (Test-AppRepository $repo)) {
        if ($import) { throw "Imported checkout is unavailable: $repo" }
        if ($PrepareOnly -or -not $app.enabled) { Write-Output "$($app.id): prepared, not cloned."; continue }
        if (@(Get-ChildItem -LiteralPath $repo -Force).Count) { throw "Nonempty directory without independent Git repository: $repo" }
        Invoke-Logged 'git' @('clone','--',$app.remote,$repo) $WorkspaceRoot (Join-Path $logRoot "$($app.id)-clone.log")
    }
    if ($InstallDocumentation -and -not $PrepareOnly) {
        $assets = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../assets/application'))
        foreach ($file in Get-ChildItem -LiteralPath $assets -Recurse -File -Force) {
            $relative = Get-RelativeName $assets $file.FullName
            $destination = Resolve-LocalPath $repo $relative
            if (-not (Test-Path -LiteralPath $destination)) {
                Write-Utf8 $destination ([IO.File]::ReadAllText($file.FullName).Replace('{{APP_ID}}',$app.id))
            }
        }
        $bridge = Join-Path $repo 'docs/ai/vs2022-bridge.md'
        if (-not (Test-Path $bridge)) { Write-Utf8 $bridge ([IO.File]::ReadAllText((Join-Path $WorkspaceRoot 'docs/ai/vs2022-bridge.md'))) }
    }
    if ($InstallSkills -and -not $PrepareOnly) { & (Join-Path $WorkspaceRoot 'tools/Install-AgentSkills.ps1') -Application $app.id -WorkspaceRoot $WorkspaceRoot }
    Write-Output "$($app.id): ready; existing branch and files preserved."
}
$folders = @([ordered]@{ name='workspace'; path='.' }) + @($all | ForEach-Object { [ordered]@{ name=$_.id; path=$_.path } })
function New-WorkspaceTask([string]$Label, [string]$Script, [string[]]$Options = @()) {
    [ordered]@{
        label=$Label; type='process'; command='pwsh'
        args=@('-NoProfile','-File',('${workspaceFolder:workspace}/' + $Script)) + $Options
        problemMatcher=@()
    }
}
$target = @('-Application','${input:app}')
$tasks = @(
    New-WorkspaceTask 'Coding - Find symbols' 'tools/Find-ApplicationContext.ps1' ($target + @('-Engine','${input:engine}','-Pattern','*${input:symbol}*','-Limit','5'))
    New-WorkspaceTask 'Coding - Find dependencies' 'tools/Find-SystemContext.ps1' ($target + @('-Limit','5'))
    New-WorkspaceTask 'Setup - Initialize workspace' '.github/skills/init-workspace/scripts/Initialize-Workspace.ps1' @('-InstallDocumentation')
    New-WorkspaceTask 'Maintenance - Refresh one application and map' 'tools/Update-Knowledge.ps1' $target
    New-WorkspaceTask 'Maintenance - Refresh map only' 'tools/Export-SystemMap.ps1'
)
$inputs = @(
    [ordered]@{id='app';type='pickString';description='Application';options=@($all.id)}
    [ordered]@{id='engine';type='pickString';description='Index';options=@('dotnet','angular','cpp')}
    [ordered]@{id='symbol';type='promptString';description='Symbol or file name'}
)
Write-JsonFile (Join-Path $WorkspaceRoot 'ai-workspace-kit.code-workspace') ([ordered]@{
    folders=$folders
    settings=@{ 'search.exclude'=[ordered]@{'**/bin'=$true;'**/obj'=$true;'**/.artifacts'=$true} }
    extensions=@{ recommendations=@('ms-dotnettools.csharp','ms-dotnettools.csdevkit','GitHub.copilot') }
    tasks=[ordered]@{ version='2.0.0'; tasks=$tasks; inputs=$inputs }
})
Write-Output 'ai-workspace-kit.code-workspace ready. In Visual Studio, open the existing application .sln.'
