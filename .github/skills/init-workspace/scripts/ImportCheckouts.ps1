#requires -Version 5.1

function Get-RepositoryId([string]$Origin, [string]$Source) {
    # Do not publish tokens in workspace.json or the preview. Azure's standard
    # HTTPS clone URL repeats the organization name before the host.
    $hasUserInfo = $Origin -match '^https?://[^/]*@' -and
        $Origin -notmatch '^https://([a-z0-9-]+)@dev\.azure\.com/\1/'
    if ($hasUserInfo -or $Origin -match '^[a-z][a-z0-9+.-]*://[^/]*:[^/]*@|[?#\r\n]') {
        throw "Use an origin without embedded credentials, query or fragment at '$Source'."
    }

    # Accept URLs, SSH shorthand (including host:repo.git) and absolute paths.
    # Relative origins would refer to a different directory after a move.
    $location = $Origin.TrimEnd('/','\')
    if (-not [IO.Path]::IsPathRooted($location) -and
        $location -notmatch '^[a-z][a-z0-9+.-]*://[^/]*/.+|^[^/\\:]+:(?!//).+') {
        throw "Expected a repository URL or absolute Git path at '$Source'."
    }
    $segment = ($location -split '[/\\:]')[-1] -replace '\.git$', ''
    $id = ([Uri]::UnescapeDataString($segment).ToLowerInvariant() -creplace '[^a-z0-9]+','-').Trim('-')
    if ($id -match '^[0-9]') { return "app-$id" }
    return $id
}

function Get-CheckoutImportPlan([string]$WorkspaceRoot, $Manifest, [string]$ImportFile) {
    $file = Get-Item -LiteralPath $ImportFile
    $json = [IO.File]::ReadAllText($file.FullName)
    if (-not $json.TrimStart().StartsWith('[')) { throw 'Expected a JSON array of checkout paths.' }
    $entries = $json | ConvertFrom-Json
    if ($null -eq $entries -or @($entries).Count -eq 0) { throw 'Provide at least one checkout path.' }

    $registered = @{}
    foreach ($app in $Manifest.applications) { $registered[$app.id] = $app }
    $sources = @{}
    $separator = [IO.Path]::DirectorySeparatorChar
    foreach ($entry in $entries) {
        $path = if ($entry -is [string]) { $entry } else { Get-Field $entry 'path' }
        if ($path -isnot [string] -or [string]::IsNullOrWhiteSpace($path)) {
            throw 'Each entry must be a checkout path or an object with a path and optional id.'
        }
        $source = Resolve-CheckoutPath ([IO.Path]::Combine($file.DirectoryName, $path))
        $gitLayout = Get-CheckoutGitLayout $source -AllowLinkedWorktree
        $origin = Get-CheckoutOrigin $source -ForImport
        $id = Get-Field $entry 'id' (Get-RepositoryId $origin $source)
        if ($id -isnot [string] -or $id -cnotmatch '^[a-z][a-z0-9-]*\z') {
            throw "Supply a valid application id for '$source' using lowercase letters, digits and hyphens, starting with a letter."
        }
        if ($sources.ContainsKey($id)) { throw "Duplicate import id '$id'. Supply a distinct id for each checkout." }
        foreach ($other in $sources.Values) {
            if ($source -eq $other -or $source.StartsWith($other + $separator, [StringComparison]::OrdinalIgnoreCase) -or
                $other.StartsWith($source + $separator, [StringComparison]::OrdinalIgnoreCase)) {
                throw "Checkout paths must be distinct and cannot be nested: '$source' and '$other'."
            }
        }
        $sources[$id] = $source

        $app = $registered[$id]
        if ($app) {
            $placeholder = -not $app.enabled -and $app.remote -match '^https?://example\.(invalid|com)/'
            if ($app.remote -cne $origin -and -not $placeholder) {
                throw "Application '$id' already has a different remote. Supply a distinct id for '$source'."
            }
            $app.remote = $origin
            $app.enabled = $true
        } else {
            $app = [pscustomobject]@{ id=$id; path="apps/$id"; remote=$origin; enabled=$true }
            $Manifest.applications += $app
        }
        $destination = Resolve-LocalPath $WorkspaceRoot $app.path
        [pscustomobject]@{
            App=$app; Source=$source; Destination=$destination; GitLayout=$gitLayout
            InPlace=($source -ceq $destination); HadPlaceholder=$false
        }
    }
}

function Import-Checkouts([string]$WorkspaceRoot, $Manifest, $Plan, [string]$OriginalJson, [switch]$NonInteractive) {
    $target = Join-Path $WorkspaceRoot 'workspace.json'
    $temp = Join-Path $WorkspaceRoot ([IO.Path]::GetRandomFileName())
    $moved = [Collections.Generic.Stack[object]]::new()
    try {
        Write-JsonFile $temp $Manifest
        foreach ($entry in $Plan) {
            if ($entry.InPlace) { continue }
            $entry.HadPlaceholder = Move-Checkout $WorkspaceRoot $entry.App $entry.Source -NonInteractive:$NonInteractive -ExpectedGitLayout $entry.GitLayout
            $moved.Push($entry)
        }
        if ([IO.File]::ReadAllText($target) -cne $OriginalJson) {
            throw 'workspace.json changed during import. Review the changes and retry.'
        }
        [IO.File]::Replace($temp, $target, [NullString]::Value)
    } catch {
        # Reverse completed moves if a later move or the manifest replacement fails.
        foreach ($entry in $moved) {
            try {
                Move-CheckoutDirectory $entry.Destination $entry.Source $entry.GitLayout
                if ($entry.HadPlaceholder) { [void][IO.Directory]::CreateDirectory($entry.Destination) }
            } catch {
                Write-Warning "Could not restore '$($entry.Source)' from '$($entry.Destination)'. $($_.Exception.Message)"
            }
        }
        throw
    } finally {
        if (Test-Path -LiteralPath $temp) { [IO.File]::Delete($temp) }
    }
}
