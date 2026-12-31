#requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$Integration,
    [switch]$Architecture,
    [switch]$Cpp,
    [switch]$Angular,
    [ValidatePattern('^net[0-9]+\.[0-9]+$')][string]$Framework = 'net8.0'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$source = Split-Path -Parent $PSScriptRoot
. (Join-Path $source 'tools/Common.ps1')
. (Join-Path $source 'tools/Convert-Extraction.ps1')
$checks = 0
function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "FAIL: $Message" }
    $script:checks++
}
function Assert-Throws([scriptblock]$Action, [string]$Message, [string]$ExpectedError = '') {
    $caught = $null
    try { & $Action 3>$null | Out-Null } catch { $caught = $_ }
    Assert-True ($null -ne $caught) $Message
    if ($ExpectedError) {
        Assert-True ($caught.Exception.Message -match $ExpectedError) "Expected error matching '$ExpectedError'. Received '$($caught.Exception.Message)'."
    }
}

# Parse every script with the actual installed PowerShell parser.
foreach ($file in Get-ChildItem (Join-Path $source 'tools'),(Join-Path $source '.github/skills'),$PSScriptRoot -Filter '*.ps1' -Recurse -File) {
    $tokens = $null; $issues = $null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$issues)
    Assert-True (@($issues).Count -eq 0) "PowerShell syntax: $($file.FullName): $issues"
}

$lockHelper = Join-Path $source '.github/skills/init-workspace/scripts/CheckoutLock.ps1'
& {
    . $lockHelper
    $state = @{Lookups=0; Stops=0; ChangeIdentity=$false}
    $holder = [pscustomobject]@{Id=42; ProcessName='FixtureEditor'; StartTime=[datetime]::Today}
    function Get-CheckoutLockingProcess($File) {
        $state.Lookups++
        if ($state.ChangeIdentity -and $state.Lookups -gt 1) {
            [pscustomobject]@{Id=$holder.Id; ProcessName=$holder.ProcessName; StartTime=$holder.StartTime.AddSeconds(1)}
        } else { $holder }
    }
    function Stop-Process($InputObject, [switch]$Confirm, $ErrorAction) {
        Assert-True ($InputObject -eq $holder) 'Setup stops only the confirmed holder.'
        $state.Stops++
    }

    $menu = [pscustomobject]@{
        Answers = [Collections.Generic.Queue[int]]::new()
        Prompts = [Collections.Generic.List[object]]::new()
    }
    $menu | Add-Member -MemberType ScriptMethod -Name PromptForChoice -Value {
        param($Caption, $Message, $Choices, $DefaultChoice)
        $this.Prompts.Add(@{Caption=$Caption; Message=$Message; Choices=$Choices; Default=$DefaultChoice})
        $this.Answers.Dequeue()
    }
    $prompt = @{Problem='Fixture lock'; File='fixture.suo'; UserInterface=$menu}

    $menu.Answers.Enqueue(0)
    Request-CheckoutLockRetry @prompt
    Assert-True ($state.Lookups -eq 0 -and $state.Stops -eq 0) 'Retry checks the checkout again without stopping a process.'
    Assert-True (($menu.Prompts[0].Choices.Label -join ',') -eq '&Retry,&Stop process,&Cancel') 'The lock menu offers all three actions.'
    Assert-True ($menu.Prompts[0].Default -eq 2) 'The lock menu defaults to Cancel.'

    $menu.Answers.Enqueue(2)
    Assert-Throws { Request-CheckoutLockRetry @prompt } 'Cancel aborts setup.' 'Setup cancelled'
    Assert-True ($state.Stops -eq 0) 'Cancel never stops a process.'

    foreach ($answer in 1, 1, 0) { $menu.Answers.Enqueue($answer) }
    Request-CheckoutLockRetry @prompt
    Assert-True ($state.Stops -eq 0) 'Declining confirmation leaves the process running.'
    Assert-True ($menu.Prompts[3].Default -eq 1 -and $menu.Prompts[3].Message -match 'FixtureEditor \(PID 42\)') 'Confirmation shows the process name and PID and defaults to No.'

    $state.Lookups = 0
    foreach ($answer in 1, 0) { $menu.Answers.Enqueue($answer) }
    Request-CheckoutLockRetry @prompt
    Assert-True ($state.Stops -eq 1 -and $state.Lookups -eq 2) 'Setup rechecks the lock and stops the process after explicit confirmation.'

    $state.Lookups = 0
    $state.ChangeIdentity = $true
    foreach ($answer in 1, 0) { $menu.Answers.Enqueue($answer) }
    Request-CheckoutLockRetry @prompt
    Assert-True ($state.Stops -eq 1) 'Setup does not stop a different process that reused the PID.'
}

$fixture = Join-Path ([IO.Path]::GetTempPath()) ('dotnet-workspace-test-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
$root = Join-Path $fixture 'workspace with spaces'
$remote = Join-Path $fixture 'local origin'
try {
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'tools'))
    Copy-Item (Join-Path $source 'tools/Common.ps1') (Join-Path $root 'tools/Common.ps1')
    Copy-Item (Join-Path $source 'tools/Convert-Extraction.ps1') (Join-Path $root 'tools/Convert-Extraction.ps1')
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'docs/architecture'))
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'docs/ai'))
    Copy-Item (Join-Path $source 'docs/architecture/*.c4') (Join-Path $root 'docs/architecture')
    Copy-Item (Join-Path $source 'docs/ai/vs2022-bridge.md') (Join-Path $root 'docs/ai/vs2022-bridge.md')
    [void][IO.Directory]::CreateDirectory($remote)
    $gitLog = Join-Path $fixture 'git.log'
    Invoke-Logged 'git' @('init',$remote) $fixture $gitLog
    Write-Utf8 (Join-Path $remote 'README.md') "Existing application`n"
    Write-Utf8 (Join-Path $remote '.gitignore') "**/bin/`n**/obj/`n"
    Invoke-Logged 'git' @('-C',$remote,'add','.') $fixture $gitLog
    Invoke-Logged 'git' @('-C',$remote,'-c','user.name=Workspace Test','-c','user.email=test@example.invalid','commit','-m','Fixture') $fixture $gitLog
    $manifest = @{version=2;applications=@(
        @{id='app1';path='apps/app1';remote=$remote;enabled=$true},
        @{id='app2';path='apps/app2';remote=$remote;enabled=$true},
        @{id='app3';path='apps/app3';remote='https://example.invalid/team/app3.git';enabled=$false}
    )}
    Write-JsonFile (Join-Path $root 'workspace.json') $manifest
    $init = Join-Path $source '.github/skills/init-workspace/scripts/Initialize-Workspace.ps1'
    & $init -WorkspaceRoot $root -PrepareOnly | Out-Null
    Assert-True (-not (Test-AppRepository (Join-Path $root 'apps/app1'))) 'PrepareOnly does not clone.'
    $incoming = Join-Path $fixture 'existing checkout'
    $moved = Join-Path $root 'apps/app2'
    Invoke-Logged 'git' @('clone','--',$remote,$incoming) $fixture $gitLog
    Invoke-Logged 'git' @('-C',$incoming,'config','remote.origin.url',$remote) $fixture $gitLog
    Invoke-Logged 'git' @('-C',$incoming,'checkout','-b','work-in-progress') $fixture $gitLog
    Write-Utf8 (Join-Path $incoming 'README.md') 'staged'
    Invoke-Logged 'git' @('-C',$incoming,'add','README.md') $fixture $gitLog
    Write-Utf8 (Join-Path $incoming 'README.md') 'unstaged'
    Write-Utf8 (Join-Path $incoming 'local.txt') 'untracked'
    Write-Utf8 (Join-Path $incoming 'bin/private.txt') 'ignored'
    $move = @{WorkspaceRoot=$root;Application='app2';ExistingPath=$incoming}
    Assert-Throws { & $init -WorkspaceRoot $root -ExistingPath $incoming } 'A move must name exactly one app.'
    Assert-Throws { & $init @move -PrepareOnly } 'A move cannot be combined with preparation.'
    $manifest.applications[1].remote = 'different-origin'
    Write-JsonFile (Join-Path $root 'workspace.json') $manifest
    Assert-Throws { & $init @move } 'A different origin blocks the move.'
    $manifest.applications[1].remote = $remote
    Write-JsonFile (Join-Path $root 'workspace.json') $manifest
    $linked = Join-Path $fixture 'secondary worktree'
    Invoke-Logged 'git' @('-C',$incoming,'worktree','add','--detach',$linked) $fixture $gitLog
    Assert-Throws { & $init @move } 'A main checkout with linked worktrees cannot be moved.'
    Assert-Throws { & $init -WorkspaceRoot $root -Application app2 -ExistingPath $linked } 'A linked checkout cannot be moved independently.'
    Invoke-Logged 'git' @('-C',$incoming,'worktree','remove',$linked) $fixture $gitLog
    $gitLock = Join-Path $incoming '.git/index.lock'
    Write-Utf8 $gitLock 'locked'
    Assert-Throws { & $init @move -NonInteractive } 'A Git lock blocks the move.' 'Finish the Git operation before retrying'
    Assert-True (Test-Path -LiteralPath $gitLock) 'The move never deletes locks.'
    Remove-Item -LiteralPath $gitLock
    $vsFile = Join-Path $incoming '.vs/solution.suo'
    Write-Utf8 $vsFile 'local settings'
    $handle = [IO.File]::Open($vsFile,'Open','ReadWrite','None')
    try {
        $lockedPath = [regex]::Escape((Get-Item -LiteralPath $vsFile).FullName)
        $lockError = "(?s)Files may be locked.*${lockedPath}.*Close applications.*rerun the same setup command"
        Assert-Throws { & $init @move -NonInteractive } 'An exclusive Visual Studio file lock blocks the move and explains how to retry.' $lockError
        Assert-Throws { & $init @move -WhatIf } 'A locked checkout preview fails without prompting.' $lockError
        if ([IO.Path]::DirectorySeparatorChar -eq '\') {
            . $lockHelper
            Assert-True (@(Get-CheckoutLockingProcess $vsFile).Count -eq 0) 'Windows lock discovery excludes the current PowerShell process.'
        }
    } finally { $handle.Dispose() }
    $occupied = Join-Path $moved 'existing.txt'
    Write-Utf8 $occupied 'work'
    Assert-Throws { & $init @move } 'A nonempty target is never replaced.'
    Remove-Item -LiteralPath $occupied
    & $init @move -WhatIf | Out-Null
    Assert-True ((Test-AppRepository $incoming) -and -not (Test-AppRepository $moved)) 'A move preview leaves the checkout in place.'
    Invoke-Logged 'git' @('-C',$incoming,'config','--add','remote.origin.url',$remote) $fixture $gitLog
    & $init @move | Out-Null
    Assert-True (@(& git -C $moved config --get-all remote.origin.url).Count -eq 2) 'A configured single move preserves existing Git origin settings.'
    Invoke-Logged 'git' @('-C',$moved,'config','--replace-all','remote.origin.url',$remote) $fixture $gitLog
    Assert-True ((Test-AppRepository $moved) -and -not (Test-Path $incoming)) 'The original directory moves into the workspace.'
    Assert-True ((& git -C $moved branch --show-current) -eq 'work-in-progress') 'Moving preserves the branch.'
    Assert-True ((& git -C $moved show ':README.md') -eq 'staged' -and [IO.File]::ReadAllText((Join-Path $moved 'README.md')) -eq 'unstaged') 'Staged and unstaged changes both survive.'
    Assert-True ([IO.File]::ReadAllText((Join-Path $moved 'local.txt')) -eq 'untracked' -and [IO.File]::ReadAllText((Join-Path $moved 'bin/private.txt')) -eq 'ignored') 'Untracked and ignored files survive.'
    Assert-True (-not (Test-Path (Join-Path $moved 'docs'))) 'A move alone does not scaffold documentation.'
    & $init -WorkspaceRoot $root -InstallDocumentation | Out-Null
    $app1 = Join-Path $root 'apps/app1'
    $app2 = Join-Path $root 'apps/app2'
    Assert-True (Test-AppRepository $app1) 'app1 cloned as independent Git repository.'
    Assert-True (Test-AppRepository $app2) 'app2 cloned as independent Git repository.'
    Assert-True (-not (Test-AppRepository (Join-Path $app1 'docs'))) 'Subdirectories are not independent worktrees.'
    Assert-True (-not (Test-AppRepository (Join-Path $root 'apps/app3'))) 'Placeholder remains uncloned.'
    $appDoc = Join-Path $app1 'docs/README.md'
    Assert-True (([IO.File]::ReadAllText($appDoc)) -match '# app1') 'Application template is rendered.'
    Write-Utf8 $appDoc "Keep team documentation`n"
    Invoke-Logged 'git' @('-C',$app1,'checkout','-b','test-keep-branch') $fixture $gitLog
    $appInstructions = Join-Path $app1 '.github/copilot-instructions.md'
    Write-Utf8 $appInstructions "Keep application-specific guidance`n"
    $before = Get-RepositoryState $app1
    & $init -WorkspaceRoot $root -InstallDocumentation | Out-Null
    Assert-True (([IO.File]::ReadAllText($appDoc)) -eq "Keep team documentation`n") 'Existing documentation is preserved.'
    Assert-True (([IO.File]::ReadAllText($appInstructions)) -eq "Keep application-specific guidance`n") 'Existing instructions are preserved.'
    Assert-True ((Get-RepositoryState $app1).revision -eq $before.revision) 'Repeated init does not change HEAD.'
    $branch = & git -C $app1 branch --show-current
    Assert-True ($branch -eq 'test-keep-branch') 'Repeated init preserves branch.'
    $vscode = Read-JsonFile (Join-Path $root 'ai-workspace-kit.code-workspace')
    Assert-True ($vscode.folders.Count -eq 4) 'VS Code has workspace plus three fixture repos.'
    $codingTasks = @($vscode.tasks.tasks | Where-Object label -like 'Coding*')
    Assert-True ($codingTasks.Count -eq 2 -and @($codingTasks | Where-Object { $_.args[2] -notlike '*/tools/Find-*' }).Count -eq 0) 'Coding tasks are lookups only.'
    $apm = [IO.File]::ReadAllText((Join-Path $app1 'apm.yml'))
    $dependency = @($apm -split '\r?\n' | Where-Object { $_ -match '^    - ' })
    Assert-True ($dependency.Count -eq 1 -and $dependency[0] -ceq '    - git: https://github.com/TristanSoftware/ai-workspace-kit.git') 'Application manifests use one Git-hosted coding package.'
    $package = [IO.File]::ReadAllText((Join-Path $source 'apm.yml')) -split '\r?\n'
    $version = ($package | Where-Object { $_ -match '^version: ' }) -replace '^version: ', ''
    Assert-True ($version -match '^[0-9]+\.[0-9]+\.[0-9]+$' -and ($apm -split '\r?\n') -ccontains "      ref: coding-v$version") 'Application manifests pin the shared package release.'
    $skills = @($package | Where-Object { $_ -match '^    - ' })
    Assert-True (($skills -join ',') -ceq '    - ./.github/skills/code-context,    - ./.github/skills/cross-app-change') 'The shared package ships only the coding skills.'
    foreach ($skill in @('code-context','cross-app-change')) {
        $guide = [IO.File]::ReadAllText((Join-Path $source ".github/skills/$skill/SKILL.md"))
        Assert-True ($guide -notmatch '(Analyze-|Export-|Initialize-|Install-|Update-)[A-Za-z]+\.ps1' -and $guide -match 'Find-ApplicationContext.ps1') "Only query commands in $skill."
    }
    $missingCode = & (Join-Path $source 'tools/Find-ApplicationContext.ps1') -WorkspaceRoot $root -Application app1
    $missingMap = & (Join-Path $source 'tools/Find-SystemContext.ps1') -WorkspaceRoot $root -Application app1
    Assert-True ($missingCode -match 'source and tests' -and $missingMap -match 'consumer' -and $missingMap -notmatch 'Export-SystemMap') 'Missing indexes point to direct inspection.'
    Assert-True (-not (Test-Path (Join-Path $root '.artifacts/apps')) -and -not (Test-Path (Join-Path $root '.artifacts/system'))) 'Setup and coding leave generated data absent.'

    # Import from a local list without cloning unrelated entries or editing the real workspace.
    & {
        $batchRoot = Join-Path $fixture 'import workspace'
        [void][IO.Directory]::CreateDirectory($batchRoot)
        Copy-Item (Join-Path $root 'tools') $batchRoot -Recurse
        Copy-Item (Join-Path $root 'docs') $batchRoot -Recurse
        $config = Join-Path $batchRoot 'workspace.json'
        $editor = Join-Path $batchRoot 'ai-workspace-kit.code-workspace'
        Write-JsonFile $config @{
            version=2; openspec=@{enabled=$true; storeId='keep-this'}
            applications=@(
                @{id='catalog-api';path='apps/catalog-api';remote='https://example.invalid/team/catalog-api.git';enabled=$false;owner='team'},
                @{id='unrelated';path='apps/unrelated';remote=$remote;enabled=$true}
            )
        }
        $original = [IO.File]::ReadAllText($config)
        $list = Join-Path $fixture 'local apps/apps.local.json'
        $first = Join-Path $fixture 'local apps/renamed checkout'
        $second = Join-Path $fixture 'other checkout'
        $https = 'https://git.company.test/team/Catalog.API.git/'
        $ssh = 'git@git.company.test:team/Search_UI.git'
        Invoke-Logged 'git' @('clone','--',$remote,$first) $fixture $gitLog
        Invoke-Logged 'git' @('-C',$first,'remote','set-url','origin',$https) $fixture $gitLog
        Invoke-Logged 'git' @('-C',$first,'checkout','-b','local-branch') $fixture $gitLog
        Write-Utf8 (Join-Path $first 'untracked.txt') 'unsaved work'
        Invoke-Logged 'git' @('init',$second) $fixture $gitLog
        $catalog = Join-Path $batchRoot 'apps/catalog-api'
        $search = Join-Path $batchRoot 'apps/search-ui'
        $importArgs = @{WorkspaceRoot=$batchRoot;ImportFile=$list;NonInteractive=$true}
        Write-Utf8 $list '[]'
        Assert-Throws { & $init @importArgs } 'An empty list is rejected.' 'at least one'
        Assert-Throws { & $init @importArgs -PrepareOnly } 'An import cannot prepare only.' 'without'
        Assert-Throws { & $init @importArgs -Application unrelated } 'An import selects its own applications.' 'without'
        Assert-Throws { & $init @importArgs -ExistingPath $first } 'An import cannot take a second source.' 'without'
        $subfolder = Join-Path $first 'src'
        [void][IO.Directory]::CreateDirectory($subfolder)
        $toplevel = [regex]::Escape((& git -C $first rev-parse --show-toplevel))
        Write-Utf8 $list (ConvertTo-Json -InputObject @($subfolder))
        Assert-Throws { & $init @importArgs -WhatIf } 'A subfolder error identifies the checkout root.' "Git reports '$toplevel' as the root"
        $invalid = Join-Path $fixture 'checkout with missing Git directory'
        Write-Utf8 (Join-Path $invalid '.git') 'gitdir: ../missing-git-dir'
        Write-Utf8 $list (ConvertTo-Json -InputObject @($invalid))
        Assert-Throws { & $init @importArgs -WhatIf } 'A broken worktree pointer surfaces the native Git error.' 'not a git repository'
        Write-Utf8 $list '[{"path":"renamed checkout","id":"unrelated"}]'
        Assert-Throws { & $init @importArgs } 'An existing remote cannot be overwritten.' 'different remote'
        Write-Utf8 $list '[{"path":"renamed checkout","id":"../escape"}]'
        Assert-Throws { & $init @importArgs } 'Invalid IDs are rejected before resolving destinations.' 'valid application id'
        Write-Utf8 $list '["renamed checkout",{"path":"renamed checkout/","id":"duplicate"}]'
        Assert-Throws { & $init @importArgs } 'A folder cannot be moved twice.' 'distinct'
        Write-JsonFile $list @('renamed checkout', $second)
        Assert-Throws { & $init @importArgs } 'Every repository must have an origin.' 'one Git origin'
        Invoke-Logged 'git' @('-C',$second,'remote','add','origin','https://token@git.company.test/team/search.git') $fixture $gitLog
        Assert-Throws { & $init @importArgs } 'Origins containing credentials stay out of workspace.json.' 'credentials'
        Invoke-Logged 'git' @('-C',$second,'remote','set-url','origin','git@host:catalog_api.git') $fixture $gitLog
        Assert-Throws { & $init @importArgs } 'Normalized IDs cannot collide.' 'Duplicate import id'
        Invoke-Logged 'git' @('-C',$second,'remote','set-url','origin',$ssh) $fixture $gitLog
        Invoke-Logged 'git' @('-C',$second,'config','--add','remote.origin.url','git@host:other.git') $fixture $gitLog
        Assert-Throws { & $init @importArgs } 'Automatic import rejects ambiguous Git origins.' 'one Git origin'
        Invoke-Logged 'git' @('-C',$second,'config','--replace-all','remote.origin.url',$ssh) $fixture $gitLog
        $secondLock = Join-Path $second '.git/index.lock'
        Write-Utf8 $secondLock 'busy'
        Assert-Throws { & $init @importArgs } 'Locks in the last repository block the entire import.' 'Finish the Git operation'
        Remove-Item -LiteralPath $secondLock

        $worktreeMain = Join-Path $fixture 'main checkout'
        $linkedImport = Join-Path $fixture 'feature worktree'
        $feature = Join-Path $batchRoot 'apps/feature-api'
        Invoke-Logged 'git' @('clone','--',$remote,$worktreeMain) $fixture $gitLog
        Invoke-Logged 'git' @('-C',$worktreeMain,'worktree','add','-b','linked-branch',$linkedImport) $fixture $gitLog
        Write-Utf8 (Join-Path $linkedImport 'README.md') 'staged feature'
        Invoke-Logged 'git' @('-C',$linkedImport,'add','README.md') $fixture $gitLog
        Write-Utf8 (Join-Path $linkedImport 'README.md') 'unstaged feature'
        Write-Utf8 (Join-Path $linkedImport 'local.txt') 'untracked feature'
        Write-Utf8 (Join-Path $linkedImport 'bin/private.txt') 'ignored feature'
        $featureStatus = (& git -C $linkedImport status --porcelain --ignored) -join "`n"
        Write-JsonFile $list @('renamed checkout', @{path=$linkedImport;id='feature-api'}, $second)
        Invoke-Logged 'git' @('-C',$worktreeMain,'worktree','lock',$linkedImport) $fixture $gitLog
        Assert-Throws { & $init @importArgs -WhatIf } 'A locked linked worktree blocks the preview.' 'Linked worktree.*locked'
        Invoke-Logged 'git' @('-C',$worktreeMain,'worktree','unlock',$linkedImport) $fixture $gitLog
        $linkedGitDir = & git -C $linkedImport rev-parse --absolute-git-dir
        $linkedIndexLock = Join-Path $linkedGitDir 'index.lock'
        Write-Utf8 $linkedIndexLock 'busy'
        Assert-Throws { & $init @importArgs } 'The linked worktree index lock blocks the entire import.' 'Finish the Git operation'
        Remove-Item -LiteralPath $linkedIndexLock
        $preview = @(& $init @importArgs -WhatIf -InstallDocumentation)
        Assert-True ($preview.Count -eq 3 -and $preview[0] -match 'apps/catalog-api' -and $preview[1] -match 'apps/feature-api' -and $preview[2] -match 'apps/search-ui') 'Preview shows all mixed import destinations.'
        Assert-True ((Test-AppRepository $first) -and (Test-AppRepository $second) -and (Test-AppRepository $linkedImport) -and -not (Test-Path $catalog) -and -not (Test-Path $feature)) 'Preflight leaves all sources in place.'
        Assert-True ([IO.File]::ReadAllText($config) -ceq $original -and -not (Test-Path $editor)) 'Preview and validation failures leave configuration untouched.'

        # A destination can become occupied after validation but before the last move.
        . $lockHelper
        . (Join-Path (Split-Path -Parent $init) 'CheckoutMove.ps1')
        . (Join-Path (Split-Path -Parent $init) 'ImportCheckouts.ps1')
        Assert-True ((Get-RepositoryId 'https://team@dev.azure.com/team/project/_git/Shared%20Tools' $first) -ceq 'shared-tools') 'Standard Azure clone URLs support encoded names.'
        Assert-True ((Get-RepositoryId 'ssh://git@host:2222/team/123_api.git' $first) -ceq 'app-123-api') 'A numeric repository name gets a valid ID.'
        Assert-Throws { Get-RepositoryId 'https://host/project?token=private' $first } 'The preview cannot expose query parameters.' 'credentials'
        Assert-Throws { Get-RepositoryId '../local.git' $first } 'Moving would break relative origins.' 'absolute'
        $candidate = Read-JsonFile $config
        $plan = @(Get-CheckoutImportPlan $batchRoot $candidate $list)
        [void][IO.Directory]::CreateDirectory($catalog)
        [void][IO.Directory]::CreateDirectory($feature)
        $occupied = Join-Path $search 'keep.txt'
        Write-Utf8 $occupied 'work'
        Assert-Throws { Import-Checkouts $batchRoot $candidate $plan $original -NonInteractive } 'A late conflict rolls back earlier moves.' 'absent or empty'
        Assert-True ($plan[0].HadPlaceholder -and (Test-AppRepository $first) -and @(Get-ChildItem $catalog -Force).Count -eq 0) 'Rollback restores both the source and the empty placeholder.'
        Assert-True ($plan[1].HadPlaceholder -and @(Get-ChildItem $feature -Force).Count -eq 0 -and (Test-AppRepository $linkedImport)) 'Rollback restores the linked worktree and its empty placeholder.'
        Assert-True (((& git -C $linkedImport status --porcelain --ignored) -join "`n") -ceq $featureStatus -and
            (& git -C $linkedImport show ':README.md') -ceq 'staged feature') 'Rollback preserves the linked index and local changes.'
        $originalTop = & git -C $linkedImport rev-parse --show-toplevel
        Assert-True ((& git -C $worktreeMain worktree list --porcelain) -ccontains "worktree $originalTop") 'Git registers the restored worktree at the source.'
        Assert-True ([IO.File]::ReadAllText($config) -ceq $original -and (Test-Path $occupied)) 'Rollback preserves the original manifest and unrelated files.'
        Remove-Item -LiteralPath $occupied
        Assert-Throws { Import-Checkouts $batchRoot $candidate $plan 'previous version' -NonInteractive } 'Concurrent changes to workspace.json abort the import.' 'changed during import'
        Assert-True ((Test-AppRepository $first) -and (Test-AppRepository $second) -and (Test-AppRepository $linkedImport) -and [IO.File]::ReadAllText($config) -ceq $original) 'A manifest conflict restores every checkout.'

        & $init @importArgs -InstallDocumentation | Out-Null
        $updated = Read-JsonFile $config
        $apps = @(Get-Applications $batchRoot)
        Assert-True ($updated.openspec.storeId -eq 'keep-this' -and $apps.Count -eq 4) 'Import merges the manifest and preserves workspace settings.'
        Assert-True ($apps[0].enabled -and $apps[0].remote -ceq $https -and $apps[0].owner -eq 'team') 'A matching placeholder is enabled with its metadata intact.'
        Assert-True ($apps[3].id -ceq 'search-ui' -and $apps[3].enabled -and $apps[3].remote -ceq $ssh) 'An SSH origin supplies the new application ID and exact remote.'
        Assert-True ((Test-AppRepository $catalog) -and (Test-AppRepository $search) -and -not (Test-Path $first) -and -not (Test-Path $second)) 'Both listed checkouts move into the workspace.'
        Assert-True ((& git -C $catalog branch --show-current) -eq 'local-branch' -and (Test-Path (Join-Path $catalog 'untracked.txt'))) 'Import preserves the local branch and files.'
        Assert-True ((Test-AppRepository $feature) -and (Test-AppRepository $worktreeMain) -and -not (Test-Path $linkedImport)) 'Only the linked worktree moves.'
        Assert-True ((& git -C $feature branch --show-current) -ceq 'linked-branch' -and
            (& git -C $feature show ':README.md') -ceq 'staged feature' -and
            [IO.File]::ReadAllText((Join-Path $feature 'README.md')) -ceq 'unstaged feature' -and
            [IO.File]::ReadAllText((Join-Path $feature 'local.txt')) -ceq 'untracked feature' -and
            [IO.File]::ReadAllText((Join-Path $feature 'bin/private.txt')) -ceq 'ignored feature') 'Import preserves the linked branch, index and local files.'
        $featureTop = & git -C $feature rev-parse --show-toplevel
        Assert-True ((& git -C $worktreeMain worktree list --porcelain) -ccontains "worktree $featureTop") 'Git registers the imported worktree at the destination.'
        Assert-True (-not (Test-Path (Join-Path $batchRoot 'apps/unrelated')) -and (Test-Path (Join-Path $search 'docs/README.md'))) 'Only imported apps receive setup.'
        Assert-True ((Read-JsonFile $editor).folders.Count -eq 5) 'The generated workspace includes all registered applications.'
        Write-JsonFile $list @("$catalog/", @{path=$feature;id='feature-api'}, $search)
        & $init @importArgs | Out-Null
        Assert-True (@(Get-Applications $batchRoot).Count -eq 4) 'Already placed checkouts can be registered again without duplicates.'
        $extra = Join-Path $fixture 'local apps/extra'
        Invoke-Logged 'git' @('clone','--',$remote,$extra) $fixture $gitLog
        Write-Utf8 $list '[{"path":"extra","id":"custom-name"}]'
        & $init @importArgs | Out-Null
        Assert-True (Test-AppRepository (Join-Path $batchRoot 'apps/custom-name')) 'A single checkout can override the inferred ID.'

        Write-JsonFile $config @{version=2;applications=@()}
        Write-Utf8 $list '["../other folder"]'
        $single = Join-Path $fixture 'other folder'
        Invoke-Logged 'git' @('clone','--',$remote,$single) $fixture $gitLog
        Invoke-Logged 'git' @('-C',$single,'remote','set-url','origin','git@host:Orders.git') $fixture $gitLog
        Write-Utf8 (Join-Path $batchRoot 'tools/Install-AgentSkills.ps1') 'param($Application,$WorkspaceRoot) Write-Output "skills for $Application"'
        $result = @(& $init @importArgs -InstallDocumentation -InstallSkills)
        Assert-True ((Get-Applications $batchRoot).id -ceq 'orders' -and $result -contains 'skills for orders') 'One path initializes an empty manifest and forwards optional skills setup.'
    }

    # Stand-ins record the exact maintenance sequence without external tools.
    $maintain = Join-Path $source 'tools/Update-Knowledge.ps1'
    Write-Utf8 (Join-Path $root '.github/skills/analyze-application/scripts/Analyze-Application.ps1') @'
param($WorkspaceRoot,$Application)
Write-Output "analyze $Application"
'@
    Write-Utf8 (Join-Path $root 'tools/Export-SystemMap.ps1') 'param($WorkspaceRoot) Write-Output "export"'
    $batch = @(& $maintain -WorkspaceRoot $root -AllEnabled)
    Assert-True (($batch -join ',') -eq 'analyze app1,analyze app2,export') 'Batch maintenance skips disabled apps and builds the map once.'
    $batch = @(& $maintain -WorkspaceRoot $root -Application app2)
    Assert-True (($batch -join ',') -eq 'analyze app2,export') 'Single-app maintenance scopes extraction.'
    Assert-Throws { & $maintain -WorkspaceRoot $root -Application app3 } 'Maintenance cannot activate disabled repositories.'
    Write-Utf8 (Join-Path $root 'tools/Export-SystemMap.ps1') 'param($WorkspaceRoot) Write-Utf8 (Join-Path $WorkspaceRoot "map-called") "unexpected"'
    Write-Utf8 (Join-Path $root '.github/skills/analyze-application/scripts/Analyze-Application.ps1') 'param($WorkspaceRoot,$Application) throw "Failed extraction"'
    Assert-Throws { & $maintain -WorkspaceRoot $root -AllEnabled } 'A partial maintenance batch returns failure.'
    Assert-True (-not (Test-Path (Join-Path $root 'map-called'))) 'A failed maintenance batch never replaces the map.'
    Assert-Throws { Resolve-LocalPath $root '../escape' } 'Path traversal rejected.'
    Assert-Throws { Get-Applications $root @('unknown') } 'Unknown application rejected.'

    $manifest.applications[2].enabled = $true
    Write-JsonFile (Join-Path $root 'workspace.json') $manifest
    Assert-Throws { & $init -WorkspaceRoot $root } 'Enabled placeholder rejected.'
    $manifest.applications[2].remote = $remote
    Write-JsonFile (Join-Path $root 'workspace.json') $manifest
    Write-Utf8 (Join-Path $root 'apps/app3/keep.txt') 'Do not replace'
    Assert-Throws { & $init -WorkspaceRoot $root } 'Nonempty non-repository directory rejected.'
    Assert-True (([IO.File]::ReadAllText((Join-Path $root 'apps/app3/keep.txt'))) -eq 'Do not replace') 'Nonempty directory survives.'
    $manifest.applications[2].enabled = $false
    Write-JsonFile (Join-Path $root 'workspace.json') $manifest

    Write-Utf8 (Join-Path $app1 'src/Client.cs') 'class Client { public void Send() { } }'
    Write-Utf8 (Join-Path $app2 'contracts/openapi.yaml') "openapi: 3.1.0"
    Write-Utf8 (Join-Path $app1 'docs/architecture/model.c4') @'
model {
  extend app1 {
    metadata { reviewStatus "reviewed" }
    orders = component "Orders"
  }
  app1.orders -[http]-> app2 "Client API" {
    metadata { ownerApp "app1" evidence "src/Client.cs:Send" contract "app2:contracts/openapi.yaml#/paths" }
  }
}
'@
    $bridge = 'docs/ai/vs2022-bridge.md'
    Assert-True (([IO.File]::ReadAllText((Join-Path $app1 $bridge))) -ceq ([IO.File]::ReadAllText((Join-Path $root $bridge)))) 'The application receives the shared VS 2022 guide.'
    Assert-True (-not (Test-Path (Join-Path $app2 '.github/copilot-instructions.md')) -and -not (Test-Path (Join-Path $app2 'AGENTS.md'))) 'Documentation setup leaves shared instructions to APM.'
    $instructions = [IO.File]::ReadAllText((Join-Path $source '.apm/instructions/workspace-coding.instructions.md'))
    Assert-True ($instructions.Contains($bridge) -and $instructions.Contains('docs/architecture/model.c4')) 'Shared instructions reference the compatibility guide and consumer model.'
    Assert-True (Test-Path (Join-Path $app1 'apm.yml')) 'APM manifest is installed without invoking APM.'
    $run = Join-Path $root '.artifacts/apps/app1/dotnet/fixture'
    Write-JsonFile (Join-Path $run 'report.json') @{status='partial';revision=$before.revision;dirty=$true;createdUtc='2026-01-01T00:00:00Z';coverage=@();errors=@('Fixture partial')}
    Write-JsonFile (Join-Path $root '.artifacts/apps/app1/dotnet/latest.json') @{run='fixture';status='partial'}
    $referenceRows = @([pscustomobject]@{project='Consumer.csproj';framework='net8.0';target='../app2/Contract.csproj';absoluteTarget=(Join-Path $app2 'Contract.csproj')})
    Write-Utf8 (Join-Path $run 'project-references.csv') (($referenceRows | ConvertTo-Csv -NoTypeInformation) -join "`n")
    $typeRows = @(1..5 | ForEach-Object { [pscustomobject]@{uid="Orders.Order$_";kind='Class';source='Order.cs'} })
    Write-Utf8 (Join-Path $run 'classes.csv') (($typeRows | ConvertTo-Csv -NoTypeInformation) -join "`n")
    & (Join-Path $source 'tools/Export-SystemMap.ps1') -WorkspaceRoot $root -PrepareOnly | Out-Null
    $mapLatest = Read-JsonFile (Join-Path $root '.artifacts/system/latest.json')
    $mapRun = Join-Path $root ".artifacts/system/$($mapLatest.run)"
    $mapReport = Read-JsonFile (Join-Path $mapRun 'report.json')
    Assert-True ($mapLatest.status -eq 'prepared') 'PrepareOnly never claims the model is validated.'
    Assert-True (@($mapReport.applications | Where-Object { $_.application -eq 'app3' -and -not $_.modelPresent }).Count -eq 1) 'Absent model remains explicit.'
    $appReport = @($mapReport.applications | Where-Object application -eq 'app1')[0]
    $dotnetReport = @($appReport.analyses | Where-Object engine -eq 'dotnet')[0]
    Assert-True ($dotnetReport.status -eq 'partial' -and $dotnetReport.freshness -eq 'unverified-working-tree') 'Partial and dirty code provenance survives consolidation.'
    Assert-True (([IO.File]::ReadAllText((Join-Path $mapRun 'model/extracted.c4'))) -match 'app1 -\[build\]-> app2') 'Cross-repo project reference is generated separately.'
    Assert-Throws { & (Join-Path $source 'tools/Find-SystemContext.ps1') -WorkspaceRoot $root -Application app1 } 'Unvalidated model cannot be queried as a success.'
    Write-JsonFile (Join-Path $app1 'docs/dependencies.json') @{application='app1';dependencies=@()}
    Assert-Throws { & (Join-Path $source 'tools/Export-SystemMap.ps1') -WorkspaceRoot $root -PrepareOnly } 'Legacy dependency source requires migration.'
    Remove-Item -LiteralPath (Join-Path $app1 'docs/dependencies.json')
    $query = @(& (Join-Path $source 'tools/Find-ApplicationContext.ps1') -WorkspaceRoot $root -Application app1 -Pattern '*Order*' -Limit 2)
    Assert-True (@($query | Where-Object { $_ -match '^"Orders\.Order[0-9]"' }).Count -eq 2) 'Query returns only requested rows.'
    Assert-True (@($query | Where-Object { $_ -like 'Shown: 2 / 5.*' }).Count -eq 1) 'Query reports truncation.'
    Assert-True (@($query | Where-Object { $_ -like 'Extraction: partial*' }).Count -eq 1) 'Query exposes incomplete extraction.'
    Assert-True ((Get-AnalysisFreshness $app1 ([pscustomobject]@{revision='old-commit';dirty=$false})) -eq 'stale-revision') 'Changed revision is detected.'
    $dotnetBase = Split-Path -Parent $run
    $dotnetScript = Join-Path $source '.github/skills/analyze-application/scripts/Analyze-Application.ps1'
    $findApp = Join-Path $source 'tools/Find-ApplicationContext.ps1'
    $findSystem = Join-Path $source 'tools/Find-SystemContext.ps1'
    Assert-Throws { & $dotnetScript -WorkspaceRoot $root -Application app1 -Engine dotnet -Project 'Missing.csproj' -NoRestore } 'A missing project is recorded as a failed attempt.'
    $failed = Read-JsonFile (Join-Path $dotnetBase 'latest.json')
    Assert-True ($failed.status -eq 'partial' -and $failed.selection -eq 'targeted') 'Validation failures cannot leave the last success as the latest attempt.'
    Assert-True (-not (Test-Path (Join-Path $dotnetBase 'latest-full.json'))) 'A partial run does not publish a full index.'
    Write-JsonFile (Join-Path $dotnetBase 'latest.json') @{run='fixture';status='partial'}
    $ids = @(Get-DocfxIds @('Base',[pscustomobject]@{uid='IContract'}))
    Assert-True (($ids -join ',') -eq 'Base,IContract') 'DocFX string and object references normalize to IDs.'

    if ($Integration) {
        [void][IO.Directory]::CreateDirectory((Join-Path $root '.config'))
        Copy-Item (Join-Path $source '.config/dotnet-tools.json') (Join-Path $root '.config/dotnet-tools.json')
        Write-Utf8 (Join-Path $app2 'Contracts/Contracts.csproj') "<Project Sdk=`"Microsoft.NET.Sdk`"><PropertyGroup><TargetFramework>$Framework</TargetFramework></PropertyGroup></Project>"
        Write-Utf8 (Join-Path $app2 'Contracts/IOrderService.cs') 'namespace Contracts { public interface IOrderService { void Execute(); } }'
        Write-Utf8 (Join-Path $app1 'Consumer/Consumer.csproj') "<Project Sdk=`"Microsoft.NET.Sdk`"><PropertyGroup><TargetFramework>$Framework</TargetFramework></PropertyGroup><ItemGroup><ProjectReference Include=`"../../app2/Contracts/Contracts.csproj`" /></ItemGroup></Project>"
        Write-Utf8 (Join-Path $app1 'Consumer/OrderService.cs') @'
namespace Orders {
    public class BaseService { }
    public class OrderService : BaseService, Contracts.IOrderService {
        public void Execute() { }
        private sealed class Cache { }
    }
    internal class InternalOrder { }
}
'@
        Write-Utf8 (Join-Path $app1 'Local/Local.csproj') "<Project Sdk=`"Microsoft.NET.Sdk`"><PropertyGroup><TargetFramework>$Framework</TargetFramework></PropertyGroup></Project>"
        Write-Utf8 (Join-Path $app1 'Local/Local.cs') 'namespace Local { public class Example { } }'
        & $dotnetScript -WorkspaceRoot $root -Application app1 -Engine dotnet | Out-Null
        $latest = Read-JsonFile (Join-Path $root '.artifacts/apps/app1/dotnet/latest.json')
        $extracted = Join-Path $root ".artifacts/apps/app1/dotnet/$($latest.run)"
        $types = @(Import-Csv (Join-Path $extracted 'classes.csv'))
        Assert-True ($latest.status -eq 'complete') 'Real extraction completes.'
        Assert-True ($latest.selection -eq 'full' -and 'Local.Example' -in $types.uid) 'Full scan covers both configured projects.'
        Assert-True (@($types | Where-Object { $_.uid -eq 'Orders.OrderService' -and $_.namespace -eq 'Orders' -and $_.source -eq 'Consumer/OrderService.cs' }).Count -eq 1) 'Namespace and source path are repository-relative and searchable.'
        Assert-True ('Orders.InternalOrder' -in $types.uid) 'Roslyn extraction includes internal types.'
        Assert-True (@($types | Where-Object uid -like '*OrderService.Cache*').Count -gt 0) 'Roslyn extraction includes nested private types.'
        Assert-True (@($types | Where-Object { $_.uid -eq 'Orders.OrderService' -and $_.inherits -like '*Orders.BaseService*' -and $_.implements -like '*Contracts.IOrderService*' }).Count -gt 0) 'Inheritance and interfaces extracted.'
        $realReferences = @(Import-Csv (Join-Path $extracted 'project-references.csv'))
        Assert-True (@($realReferences | Where-Object { $_.target -like '*app2*Contracts.csproj' }).Count -gt 0) 'Real project reference resolves across repositories.'
        & $dotnetScript -WorkspaceRoot $root -Application app1 -Engine dotnet -Project 'Local/Local.csproj' -NoRestore | Out-Null
        $defaultQuery = (& $findApp -WorkspaceRoot $root -Application app1 -Kind References) -join " "
        $targetedQuery = (& $findApp -WorkspaceRoot $root -Application app1 -Kind References -LatestAttempt) -join " "
        Assert-True ($defaultQuery -match 'Contracts.csproj' -and $defaultQuery -match 'Latest attempt: targeted complete') 'Full index survives the targeted scan.'
        Assert-True ($targetedQuery -match 'Project selection: targeted' -and $targetedQuery -match 'Shown: 0 / 0') 'Targeted results can be queried explicitly.'
        Write-Utf8 (Join-Path $app1 'Broken.csproj') '<invalid'
        Assert-Throws { & $dotnetScript -WorkspaceRoot $root -Application app1 -Engine dotnet -Project 'Broken.csproj' -NoRestore } 'Broken project fails extraction.'
        $failedLatest = Read-JsonFile (Join-Path $root '.artifacts/apps/app1/dotnet/latest.json')
        Assert-True ($failedLatest.status -eq 'partial' -and $failedLatest.run -ne $latest.run) 'Failed extraction has its own partial report, not old success.'
        Assert-True ((Read-JsonFile (Join-Path $dotnetBase 'latest-full.json')).run -eq $latest.run) 'A failed attempt cannot replace the last complete full scan.'
    }
    # Test native-format normalization without requiring the extractors.
    $compodoc = Join-Path $fixture 'documentation.json'
    Write-JsonFile $compodoc @{components=@(@{name='OrderComponent';file='src/order.ts';imports=@(@{name='CustomerComponent'})});classes=@()}
    $angularModel = Convert-Compodoc $compodoc 'web'
    Assert-True (@($angularModel.symbols).Count -eq 1 -and $angularModel.symbols[0].name -eq 'OrderComponent') 'Compodoc symbol normalized.'
    Assert-True ($angularModel.references[0].target -eq 'CustomerComponent') 'Compodoc imports retain target names.'
    $xml = Join-Path $fixture 'xml'
    Write-Utf8 (Join-Path $xml 'index.xml') '<doxygenindex><compound refid="classOrder" kind="class"><name>Order</name></compound></doxygenindex>'
    Write-Utf8 (Join-Path $xml 'classOrder.xml') '<doxygen><compounddef id="classOrder" kind="class"><compoundname>Order</compoundname><basecompoundref refid="classBase">Base</basecompoundref><location file="order.h" line="3"/><sectiondef><memberdef id="order_send" kind="function"><name>send</name><location file="order.cpp" line="8"/><references refid="client_send">Client::send</references></memberdef></sectiondef></compounddef></doxygen>'
    $cppModel = Convert-Doxygen $xml 'native'
    Assert-True (@($cppModel.symbols).Count -eq 2) 'Doxygen types and members normalized.'
    Assert-True (@($cppModel.references | Where-Object kind -eq 'inherits').Count -eq 1) 'Doxygen inheritance preserved.'
    Write-Utf8 (Join-Path $xml 'unsafe.xml') '<!DOCTYPE x [<!ENTITY file SYSTEM "file:///nonexistent">]><x>&file;</x>'
    Assert-Throws { Read-SafeXml (Join-Path $xml 'unsafe.xml') } 'XML external entity declarations rejected.'

    if ($Architecture) {
        & (Join-Path $source 'tools/Export-SystemMap.ps1') -WorkspaceRoot $root -ToolingRoot $source | Out-Null
        $mapLatest = Read-JsonFile (Join-Path $root '.artifacts/system/latest.json')
        $mapRun = Join-Path $root ".artifacts/system/$($mapLatest.run)"
        $map = Read-JsonFile (Join-Path $mapRun 'dependencies.json')
        Assert-True ($mapLatest.status -eq 'complete') 'Actual LikeC4 CLI validates and exports the assembled model.'
        $http = @($map.edges | Where-Object { $_.source -eq 'app1.orders' -and $_.target -eq 'app2' -and $_.transport -eq 'http' })
        Assert-True ($http.Count -eq 1) 'Nested endpoints survive LikeC4 export.'
        Assert-True ($http[0].evidenceStatus[0] -eq 'file-present' -and $http[0].contractStatus -eq 'file-present') 'Source and producer contract files resolve with locators.'
        Assert-True (@($map.edges | Where-Object transport -eq 'build').Count -eq 1) 'Build references survive a later failed or targeted analysis.'
        $systemQuery = @(& $findSystem -WorkspaceRoot $root -Application app2 -Direction incoming)
        Assert-True (($systemQuery -join " ") -match 'Client API') 'Incoming system query finds its consumer.'
        if ($Integration) {
            Assert-True (($systemQuery -join " ") -match 'Latest attempt at export: targeted partial') 'System query exposes latest failure alongside the full scan.'
        } else {
            Assert-True (($systemQuery -join " ") -match 'dotnet: partial; source=unverified-working-tree') 'System query exposes partial code extraction even when the architecture validates.'
        }
        $empty = (& $findSystem -WorkspaceRoot $root -Application app1 -Direction incoming) -join " "
        Assert-True ($empty -match 'Shown: 0 / 0' -and $empty -match 'Incomplete coverage' -and $empty -match 'app2 \(unreviewed' -and $empty -match 'app3 \(missing') 'An empty result names missing and unreviewed consumers.'
        Assert-True ($empty -match 'Build coverage: 0 / 2') 'Missing build scans are reported independently of declarations.'
        $outgoing = (& $findSystem -WorkspaceRoot $root -Application app1 -Direction outgoing -Limit 1) -join " "
        Assert-True ($outgoing -notmatch 'Unknown consumers' -and $outgoing -match 'Client API' -and $outgoing -match 'Extracted build references: 1') 'Truncation prioritizes declarations and keeps separate totals.'

        # A reviewed non-neighbor counts only for the revision in the export.
        Write-Utf8 (Join-Path $app2 'docs/architecture/model.c4') 'model { extend app2 { metadata { reviewStatus "reviewed" } } }'
        Invoke-Logged 'git' @('-C',$app2,'add','.') $fixture $gitLog
        Invoke-Logged 'git' @('-C',$app2,'-c','user.name=Workspace Test','-c','user.email=test@example.invalid','commit','-m','Review app2') $fixture $gitLog
        $modelPath = Join-Path $app1 'docs/architecture/model.c4'
        $updated = [IO.File]::ReadAllText($modelPath).Replace('src/Client.cs:Send','src/Missing.cs:Send').Replace('app2 "Client API"', 'app3 "Client API"').Replace('app2:contracts/', 'app3:contracts/')
        Write-Utf8 $modelPath $updated
        & (Join-Path $source 'tools/Export-SystemMap.ps1') -WorkspaceRoot $root -ToolingRoot $source -WarningAction SilentlyContinue | Out-Null
        $next = Read-JsonFile (Join-Path $root '.artifacts/system/latest.json')
        $warnings = (Read-JsonFile (Join-Path $root ".artifacts/system/$($next.run)/report.json")).warnings
        Assert-True ($warnings.Count -eq 2 -and $warnings -match 'file-missing' -and $warnings -match 'repository-unavailable') 'Broken evidence and an unavailable producer have distinct warnings.'
        $coverage = (& $findSystem -WorkspaceRoot $root -Application app1 -Direction incoming) -join " "
        Assert-True ($coverage -match '1 / 2 potential consumers' -and $coverage -notmatch 'app2 \(') 'A reviewed consumer at the same clean revision counts toward coverage.'
        Invoke-Logged 'git' @('-C',$app2,'-c','user.name=Workspace Test','-c','user.email=test@example.invalid','commit','--allow-empty','-m','New revision') $fixture $gitLog
        $stale = (& $findSystem -WorkspaceRoot $root -Application app1 -Direction incoming) -join " "
        Assert-True ($stale -match '0 / 2 potential consumers' -and $stale -match 'app2 \(reviewed, stale-revision\)') 'A stale consumer with no known edge is visible.'
        $manifest.applications = @($manifest.applications[0],$manifest.applications[1])
        Write-JsonFile (Join-Path $root 'workspace.json') $manifest
        Assert-Throws { & $findSystem -WorkspaceRoot $root -Application app1 } 'Changed application list invalidates system queries.'
    }
    if ($Cpp) {
        Write-Utf8 (Join-Path $app1 'native/order.h') 'class Order { public: int id; };'
        Write-Utf8 (Join-Path $app1 'docs/analysis/Doxyfile') "INPUT = native`nFILE_PATTERNS = *.h`nRECURSIVE = YES`n"
        Write-JsonFile (Join-Path $app1 'docs/analysis.json') @{dotnet=@{enabled=$false};angular=@();cpp=@(@{id='native';doxyfile='docs/analysis/Doxyfile'})}
        & (Join-Path $source '.github/skills/analyze-application/scripts/Analyze-Application.ps1') -WorkspaceRoot $root -Application app1 -Engine cpp | Out-Null
        $cppLatest = Read-JsonFile (Join-Path $root '.artifacts/apps/app1/cpp/latest.json')
        $cppTypes = @(Import-Csv (Join-Path $root ".artifacts/apps/app1/cpp/$($cppLatest.run)/classes.csv"))
        Assert-True (@($cppTypes | Where-Object name -eq 'Order').Count -gt 0) 'Actual Doxygen extracts a C++ class.'
    }
    if ($Angular) {
        Write-Utf8 (Join-Path $app1 'web/order.ts') 'export class OrderView { id: number = 0; }'
        Write-JsonFile (Join-Path $app1 'web/tsconfig.json') @{compilerOptions=@{target='ES2020';experimentalDecorators=$true};files=@('order.ts')}
        Write-JsonFile (Join-Path $app1 'docs/analysis.json') @{dotnet=@{enabled=$false};angular=@(@{id='web';tsconfig='web/tsconfig.json'});cpp=@()}
        & (Join-Path $source '.github/skills/analyze-application/scripts/Analyze-Angular.ps1') -WorkspaceRoot $root -ToolingRoot $source -Application app1 | Out-Null
        $webLatest = Read-JsonFile (Join-Path $root '.artifacts/apps/app1/angular/latest.json')
        $webTypes = @(Import-Csv (Join-Path $root ".artifacts/apps/app1/angular/$($webLatest.run)/classes.csv"))
        Assert-True (@($webTypes | Where-Object name -eq 'OrderView').Count -gt 0) 'Actual Compodoc extracts a TypeScript class.'
    }
    Write-Output "PASS: $checks checks. Optional tools: dotnet=$Integration, likec4=$Architecture, cpp=$Cpp, angular=$Angular. APM and database live integrations require separate validation."
} catch {
    # Keep useful diagnostics in CI even though the fixture is removed below.
    Get-ChildItem (Join-Path $root '.artifacts') -Filter report.json -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object {
        $report = Read-JsonFile $_.FullName
        if ($report.status -in @('partial','failed')) {
            $details = @(Get-Field $report 'errors' @()) + @(Get-Field $report 'error' '')
            Write-Warning "$($_.FullName) $($details -join ' ')"
            Get-ChildItem $_.DirectoryName -File -Recurse -Filter '*.log*' |
                Where-Object { $_.Length -gt 0 -and $_.Name -match 'docfx-|\.stderr$' } |
                ForEach-Object { Get-Content -LiteralPath $_.FullName -TotalCount 10 | ForEach-Object { $_.Substring(0,[Math]::Min(300,$_.Length)) } }
        }
    }
    throw
} finally {
    # Delete only the uniquely named fixture created by this test run.
    Remove-Item -LiteralPath $fixture -Recurse -Force
}
