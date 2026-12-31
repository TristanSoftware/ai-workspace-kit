#requires -Version 5.1

function Resolve-CheckoutPath([string]$Path) {
    $folder = Get-Item -LiteralPath $Path -Force
    if (-not $folder.PSIsContainer -or -not $folder.Parent) {
        throw "Expected a checkout folder below the filesystem root: $Path"
    }
    return $folder.FullName.TrimEnd([IO.Path]::DirectorySeparatorChar)
}

function Get-CheckoutOrigin([string]$Source, [switch]$ForImport) {
    $gitDir = Resolve-LocalPath $Source '.git'
    if (-not (Test-AppRepository $Source) -or -not (Test-Path -LiteralPath $gitDir -PathType Container) -or
        ((Get-Item -LiteralPath $Source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Expected an independent checkout with a local .git directory at '$Source'. Linked worktrees are unsupported."
    }
    $PSNativeCommandUseErrorActionPreference = $false
    if ($ForImport) {
        # Discovery needs an unambiguous URL from this checkout's own config.
        $origins = @(& git -C $Source config --local --get-all remote.origin.url)
    } else {
        $origins = @(& git -C $Source config --get remote.origin.url)
    }
    if ($LASTEXITCODE -ne 0 -or $origins.Count -ne 1 -or [string]::IsNullOrWhiteSpace($origins[0])) {
        throw "Expected one Git origin URL at '$Source'."
    }
    return $origins[0]
}

function Move-Checkout(
    [string]$WorkspaceRoot, $App, [string]$Source, [switch]$NonInteractive, [switch]$CheckOnly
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
        if ((Get-CheckoutOrigin $Source) -cne $App.remote) {
            throw "The checkout origin at '$Source' must match the configured remote exactly."
        }
        $gitDir = Resolve-LocalPath $Source '.git'
        $worktrees = @(& git -C $Source worktree list --porcelain | Where-Object { $_ -like 'worktree *' })
        if ($LASTEXITCODE -ne 0 -or $worktrees.Count -ne 1) { throw 'Cannot move a repository with linked worktrees.' }
        & git -C $Source config --get core.worktree | Out-Null
        if ($LASTEXITCODE -ne 1) { throw 'Cannot move a repository with a separate working tree.' }
        $locks = @(Get-ChildItem -LiteralPath $gitDir -File -Filter '*.lock' -Force)
        $refs = Join-Path $gitDir 'refs'
        if (Test-Path -LiteralPath $refs) { $locks += @(Get-ChildItem -LiteralPath $refs -File -Filter '*.lock' -Recurse -Force) }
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
        try { [IO.Directory]::Move($Source, $destination) }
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
