#requires -Version 5.1

function Resolve-CheckoutPath([string]$Path) {
    $folder = Get-Item -LiteralPath $Path -Force
    if (-not $folder.PSIsContainer -or -not $folder.Parent) {
        throw "Expected a checkout folder below the filesystem root: $Path"
    }
    return $folder.FullName.TrimEnd([IO.Path]::DirectorySeparatorChar)
}

function Get-CheckoutGitLayout([string]$Source, [switch]$AllowLinkedWorktree) {
    if ((Get-Item -LiteralPath $Source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "The checkout path '$Source' is a filesystem reparse point. For a symbolic link or junction, use its target directory."
    }

    $gitDir = Resolve-LocalPath $Source '.git'
    $PSNativeCommandUseErrorActionPreference = $false
    if (-not (Test-AppRepository $Source)) {
        $ErrorActionPreference = 'Continue'
        $details = @(& git -C $Source rev-parse --show-toplevel 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not read the Git working tree at '$Source'. $($details -join ' ')"
        }
        throw "Expected a Git checkout root with a .git entry at '$Source'. Git reports '$($details -join ' ')' as the root."
    }
    if (Test-Path -LiteralPath $gitDir -PathType Container) {
        return [pscustomobject]@{ GitDirectory=$gitDir; WorktreeCommonDirectory='' }
    }
    if (-not $AllowLinkedWorktree) {
        throw "Expected an independent checkout at '$Source'. Use -ImportFile for linked worktrees."
    }

    $paths = @(& git -C $Source rev-parse --absolute-git-dir --git-common-dir)
    if ($LASTEXITCODE -ne 0 -or $paths.Count -ne 2) {
        throw "Could not resolve Git directories for '$Source'."
    }
    $gitDir = [IO.Path]::GetFullPath($paths[0])
    $common = [IO.Path]::GetFullPath([IO.Path]::Combine($Source, $paths[1]))
    if ((Split-Path -Parent $gitDir) -ne (Join-Path $common 'worktrees')) {
        throw "Expected a standalone checkout or a linked Git worktree at '$Source'."
    }
    return [pscustomobject]@{ GitDirectory=$gitDir; WorktreeCommonDirectory=$common }
}

function Get-CheckoutOrigin([string]$Source, [switch]$ForImport) {
    $PSNativeCommandUseErrorActionPreference = $false
    if ($ForImport) {
        # Discovery needs an unambiguous URL from the repository's local config.
        $origins = @(& git -C $Source config --local --get-all remote.origin.url)
    } else {
        $origins = @(& git -C $Source config --get remote.origin.url)
    }
    if ($LASTEXITCODE -ne 0 -or $origins.Count -ne 1 -or [string]::IsNullOrWhiteSpace($origins[0])) {
        throw "Expected one Git origin URL at '$Source'."
    }
    return $origins[0]
}

function Invoke-GitWorktreeMove([string]$Source, [string]$Destination, [string]$CommonDirectory) {
    if (Test-Path -LiteralPath $Destination) { throw "Destination must be absent: $Destination" }
    $PSNativeCommandUseErrorActionPreference = $false
    $ErrorActionPreference = 'Continue'
    # Run outside the checkout being moved so Git does not hold its directory open.
    $details = @(& git -C $CommonDirectory worktree move -- $Source $Destination 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "Git could not move the linked worktree from '$Source' to '$Destination'. $($details -join ' ')"
    }
}

function Move-CheckoutDirectory([string]$Source, [string]$Destination, $GitLayout) {
    if (-not $GitLayout.WorktreeCommonDirectory) {
        [IO.Directory]::Move($Source, $Destination)
        return
    }

    $common = $GitLayout.WorktreeCommonDirectory
    Invoke-GitWorktreeMove $Source $Destination $common
    if (Test-AppRepository $Destination) {
        $destinationGitDir = & git -C $Destination rev-parse --absolute-git-dir
        if ($LASTEXITCODE -eq 0 -and [IO.Path]::GetFullPath($destinationGitDir) -eq $GitLayout.GitDirectory) { return }
    }

    # Git can move into a directory that appeared after the absence check.
    $marker = [IO.File]::ReadAllText((Join-Path $GitLayout.GitDirectory 'gitdir')).TrimEnd("`r", "`n")
    $actual = Split-Path -Parent ([IO.Path]::GetFullPath([IO.Path]::Combine($GitLayout.GitDirectory, $marker)))
    try { Invoke-GitWorktreeMove $actual $Source $common }
    catch { throw "Git placed the worktree at '$actual' and could not restore '$Source'. $($_.Exception.Message)" }
    throw "Destination became occupied: $Destination. Git restored the linked worktree to '$Source'."
}

function Move-Checkout(
    [string]$WorkspaceRoot, $App, [string]$Source, [switch]$NonInteractive, [switch]$CheckOnly, $ExpectedGitLayout
) {
    $PSNativeCommandUseErrorActionPreference = $false
    :checkoutMove while ($true) {
        $destination = Resolve-LocalPath $WorkspaceRoot $App.path
        $separator = [IO.Path]::DirectorySeparatorChar
        $appsRoot = (Resolve-LocalPath $WorkspaceRoot 'apps') + $separator
        if ($destination.StartsWith($Source + $separator, [StringComparison]::OrdinalIgnoreCase) -or
            $Source.StartsWith($appsRoot, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Choose a separate checkout outside the workspace applications.'
        }
        if ((Test-Path -LiteralPath $destination) -and
            (-not (Test-Path -LiteralPath $destination -PathType Container) -or
             @(Get-ChildItem -LiteralPath $destination -Force).Count)) {
            throw "Destination must be absent or empty: $destination"
        }
        $gitLayout = Get-CheckoutGitLayout $Source -AllowLinkedWorktree:($null -ne $ExpectedGitLayout)
        if ($ExpectedGitLayout -and ($gitLayout.GitDirectory -ne $ExpectedGitLayout.GitDirectory -or
            $gitLayout.WorktreeCommonDirectory -ne $ExpectedGitLayout.WorktreeCommonDirectory)) {
            throw "Git checkout registration changed at '$Source'. Preview the import again."
        }
        if ((Get-CheckoutOrigin $Source) -cne $App.remote) {
            throw "The checkout origin at '$Source' must match the configured remote exactly."
        }
        $gitDir = $gitLayout.GitDirectory
        $common = $gitLayout.WorktreeCommonDirectory
        if ($common) {
            if (Test-Path -LiteralPath (Join-Path $gitDir 'locked')) {
                throw "Linked worktree at '$Source' is locked. Unlock it in Git before retrying."
            }
        } else {
            $worktrees = @(& git -C $Source worktree list --porcelain | Where-Object { $_ -like 'worktree *' })
            if ($LASTEXITCODE -ne 0 -or $worktrees.Count -ne 1) { throw 'Cannot move a repository with linked worktrees.' }
        }
        & git -C $Source config --get core.worktree | Out-Null
        if ($LASTEXITCODE -ne 1) { throw 'Cannot move a repository with a separate working tree.' }
        $locks = @(foreach ($directory in @($gitDir, $common) -ne '') {
            Get-ChildItem -LiteralPath $directory -File -Filter '*.lock' -Force
            $refs = Join-Path $directory 'refs'
            if (Test-Path -LiteralPath $refs) { Get-ChildItem -LiteralPath $refs -File -Filter '*.lock' -Recurse -Force }
        })
        if ($locks.Count) {
            Request-CheckoutLockRetry -Problem "Files are locked by Git at '$($locks[0].FullName)'. Finish the Git operation before retrying." -NonInteractive:$NonInteractive
            continue checkoutMove
        }
        $vs = Resolve-LocalPath $Source '.vs'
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
        if ($CheckOnly) { return }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $destination))
        $placeholder = Test-Path -LiteralPath $destination -PathType Container
        # Rename on the same filesystem only. Never copy/delete or reset source files.
        if ($placeholder) { [IO.Directory]::Delete($destination, $false) }
        try { Move-CheckoutDirectory $Source $destination $gitLayout }
        catch {
            if ($placeholder -and -not (Test-Path -LiteralPath $destination)) {
                [void][IO.Directory]::CreateDirectory($destination)
            }
            $cause = $_.Exception.GetBaseException()
            # Windows access denied, sharing violations and lock violations can indicate a busy checkout.
            if ($cause.HResult -in @(0x80070005, 0x80070020, 0x80070021)) {
                $problem = "The checkout at '$Source' may be locked or inaccessible. $($cause.Message)"
                Request-CheckoutLockRetry -Problem $problem -NonInteractive:$NonInteractive
                continue checkoutMove
            }
            throw "Move failed. Close tools using the checkout and verify that the source and destination are on the same volume. $($cause.Message)"
        }
        return $placeholder
    }
}
