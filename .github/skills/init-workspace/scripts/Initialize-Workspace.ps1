#requires -Version 5.1
[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Application = @(),
    [switch]$PrepareOnly,
    [switch]$InstallDocumentation,
    [switch]$InstallSkills,
    [ValidateNotNullOrEmpty()][string]$ExistingPath,
    [string]$WorkspaceRoot = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))),
    [switch]$NonInteractive
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
$all = @(Get-Applications $WorkspaceRoot)
$selected = @(Get-Applications $WorkspaceRoot $Application)
$logRoot = Join-Path $WorkspaceRoot '.artifacts/setup'
if ($PSBoundParameters.ContainsKey('ExistingPath')) {
    if ($PrepareOnly -or $Application.Count -ne 1 -or -not $selected[0].enabled) {
        throw 'Moving a checkout requires one enabled -Application and cannot use -PrepareOnly.'
    }
    . (Join-Path $PSScriptRoot 'CheckoutLock.ps1')
    $app = $selected[0]
    :checkoutMove while ($true) {
        $destination = Resolve-LocalPath $WorkspaceRoot $app.path
        $source = (Get-Item -LiteralPath $ExistingPath -Force).FullName
        $separator = [IO.Path]::DirectorySeparatorChar
        $appsRoot = (Resolve-LocalPath $WorkspaceRoot 'apps') + $separator
        if ($destination.StartsWith($source + $separator, [StringComparison]::OrdinalIgnoreCase) -or
            $source.StartsWith($appsRoot, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Choose a separate checkout outside the workspace applications.'
        }
        if ((Test-Path -LiteralPath $destination) -and
            (-not (Test-Path -LiteralPath $destination -PathType Container) -or
             @(Get-ChildItem -LiteralPath $destination -Force).Count)) {
            throw "Destination must be absent or empty: $destination"
        }
        $gitDir = Resolve-LocalPath $source '.git'
        if (-not (Test-AppRepository $source) -or -not (Test-Path -LiteralPath $gitDir -PathType Container) -or
            ((Get-Item -LiteralPath $source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Expected an independent checkout with a local .git directory. Linked worktrees are unsupported.'
        }
        $origin = & git -C $source config --get remote.origin.url
        if ($LASTEXITCODE -ne 0 -or $origin -cne $app.remote) {
            throw 'The checkout origin must match the configured remote exactly.'
        }
        $worktrees = @(& git -C $source worktree list --porcelain | Where-Object { $_ -like 'worktree *' })
        if ($LASTEXITCODE -ne 0 -or $worktrees.Count -ne 1) { throw 'Cannot move a repository with linked worktrees.' }
        & git -C $source config --get core.worktree | Out-Null
        if ($LASTEXITCODE -ne 1) { throw 'Cannot move a repository with a separate working tree.' }
        $locks = @(Get-ChildItem -LiteralPath $gitDir -File -Filter '*.lock' -Force)
        $refs = Join-Path $gitDir 'refs'
        if (Test-Path -LiteralPath $refs) { $locks += @(Get-ChildItem -LiteralPath $refs -File -Filter '*.lock' -Recurse -Force) }
        if ($locks.Count) {
            Request-CheckoutLockRetry -Problem "Files are locked by Git at '$($locks[0].FullName)'. Finish the Git operation before retrying." -NonInteractive:$NonInteractive
            continue checkoutMove
        }
        $vs = Resolve-LocalPath $source '.vs'
        if (Test-Path -LiteralPath $vs -PathType Container) {
            foreach ($file in Get-RepositoryFiles $vs) {
                try { [IO.File]::Open($file.FullName, 'Open', 'Read', 'None').Dispose() }
                catch {
                    $problem = "Files may be locked or inaccessible. Could not open '$($file.FullName)'. $($_.Exception.Message)"
                    Request-CheckoutLockRetry -Problem $problem -File $file.FullName -NonInteractive:$NonInteractive
                    continue checkoutMove
                }
            }
        }
        if (-not $PSCmdlet.ShouldProcess($source, "Move the entire checkout to $destination")) { return }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $destination))
        $placeholder = Test-Path -LiteralPath $destination -PathType Container
        # Rename on the same filesystem only. Never copy/delete or reset source files.
        if ($placeholder) { [IO.Directory]::Delete($destination, $false) }
        try { [IO.Directory]::Move($source, $destination) }
        catch {
            if ($placeholder -and -not (Test-Path -LiteralPath $destination)) {
                [void][IO.Directory]::CreateDirectory($destination)
            }
            $cause = $_.Exception.GetBaseException()
            # Windows access denied, sharing violations and lock violations can indicate a busy checkout.
            if ($cause.HResult -in @(0x80070005, 0x80070020, 0x80070021)) {
                $problem = "The checkout at '$source' may be locked or inaccessible. $($cause.Message)"
                Request-CheckoutLockRetry -Problem $problem -NonInteractive:$NonInteractive
                continue checkoutMove
            }
            throw "Move failed. Close tools using the checkout and verify that the source and destination are on the same volume. $($cause.Message)"
        }
        Write-Output "$($app.id): moved $source to $destination"
        break
    }
} elseif (-not $PSCmdlet.ShouldProcess($WorkspaceRoot, 'Initialize workspace')) { return }
foreach ($app in $all) { [void][IO.Directory]::CreateDirectory((Resolve-LocalPath $WorkspaceRoot $app.path)) }
foreach ($app in $selected) {
    $repo = Resolve-LocalPath $WorkspaceRoot $app.path
    if (-not (Test-AppRepository $repo)) {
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
