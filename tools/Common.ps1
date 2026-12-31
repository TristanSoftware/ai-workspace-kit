#requires -Version 5.1
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

function Write-Utf8([string]$Path, [string]$Text) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}
function Write-JsonFile([string]$Path, $Value) {
    Write-Utf8 $Path (($Value | ConvertTo-Json -Depth 50) + "`n")
}
function Read-JsonFile([string]$Path) { [IO.File]::ReadAllText($Path) | ConvertFrom-Json }
function Get-Field($Object, [string]$Name, $Default = $null) {
    if ($null -ne $Object -and $null -ne $Object.PSObject.Properties[$Name]) { return $Object.$Name }
    return $Default
}
function Resolve-LocalPath([string]$Base, [string]$Relative) {
    if ([string]::IsNullOrWhiteSpace($Relative) -or [IO.Path]::IsPathRooted($Relative) -or $Relative -match '(^|[/\\])\.\.([/\\]|$)') { throw "Invalid relative path: $Relative" }
    $basePath = [IO.Path]::GetFullPath($Base).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $full = [IO.Path]::GetFullPath((Join-Path $basePath $Relative))
    if (-not $full.StartsWith($basePath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw "Path outside root: $Relative" }
    $current = $full
    while ($current -ne $basePath) {
        if (Test-Path -LiteralPath $current) {
            if ((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Linked paths are not supported: $current" }
        }
        $current = Split-Path -Parent $current
    }
    return $full
}
function Get-Applications(
    [string]$Root, [string[]]$Names = @(), $Manifest = (Read-JsonFile (Join-Path $Root 'workspace.json'))
) {
    if ($manifest.version -ne 2) { throw 'workspace.json version 2 required.' }
    $ids = @{}
    foreach ($app in $manifest.applications) {
        if ($app.id -notmatch '^[a-z][a-z0-9-]*$' -or $ids.ContainsKey($app.id)) { throw "Invalid/duplicate id: $($app.id)" }
        $ids[$app.id] = $true
        if ($app.path -ne "apps/$($app.id)") { throw "Expected apps/$($app.id)" }
        [void](Resolve-LocalPath $Root $app.path)
        if ($app.enabled -isnot [bool]) { throw "Invalid enabled: $($app.id)" }
        if ([string]::IsNullOrWhiteSpace($app.remote) -or $app.remote.StartsWith('-')) { throw "Invalid remote: $($app.id)" }
        if ($app.enabled -and $app.remote -match 'example\.(com|invalid)') { throw "Replace placeholder remote: $($app.id)" }
    }
    foreach ($name in $Names) { if (-not $ids.ContainsKey($name)) { throw "Unknown application: $name" } }
    return @($manifest.applications | Where-Object { $Names.Count -eq 0 -or $_.id -in $Names })
}
function Test-AppRepository([string]$Path) {
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.git'))) { return $false }
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        # Git resolves aliases such as /var -> /private/var on macOS. A worktree
        # root has an empty prefix regardless of the path used to reach it.
        $location = @(& git -C $Path rev-parse --is-inside-work-tree --show-prefix 2>$null)
        return ($LASTEXITCODE -eq 0 -and ($location -join '') -eq 'true')
    } finally { $ErrorActionPreference = $previous }
}
function Get-RepositoryState([string]$Path) {
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        $revision = & git -C $Path rev-parse --verify --quiet HEAD 2>$null
        $status = @(& git --no-optional-locks -C $Path status --porcelain --untracked-files=normal 2>$null)
        if ($LASTEXITCODE -ne 0) { throw "Cannot read repository state: $Path" }
        return [pscustomobject]@{revision=([string]$revision);dirty=($status.Count -gt 0)}
    } finally { $ErrorActionPreference = $previous }
}
function Get-AnalysisFreshness([string]$Repository, $Report) {
    if (-not (Test-AppRepository $Repository)) { return 'repository-unavailable' }
    $current = Get-RepositoryState $Repository
    return Compare-RepositoryState $current $Report
}
function Compare-RepositoryState($current, $Report) {
    if ($null -eq $current) { return 'repository-unavailable' }
    if ($current.revision -ne $Report.revision) { return 'stale-revision' }
    if ($current.dirty -or $Report.dirty -or -not $current.revision) { return 'unverified-working-tree' }
    return 'same-clean-revision'
}
function Get-AnalysisRun([string]$Base, [switch]$LatestAttempt) {
    $latestPath = Join-Path $Base 'latest.json'
    if (-not (Test-Path -LiteralPath $latestPath)) { return }
    $latest = Read-JsonFile $latestPath
    $fullPath = Join-Path $Base 'latest-full.json'
    $useFull = -not $LatestAttempt -and (Test-Path -LiteralPath $fullPath)
    $selected = if ($useFull) { Read-JsonFile $fullPath } else { $latest }
    $path = Resolve-LocalPath $Base $selected.run
    $report = Read-JsonFile (Join-Path $path 'report.json')
    $selection = Get-Field $report 'selection' 'unspecified'
    if ($useFull -and ($selection -ne 'full' -or $report.status -ne 'complete')) {
        throw "Invalid full analysis pointer: $fullPath"
    }
    [pscustomobject]@{
        path=$path; report=$report; selection=$selection
        latestAttempt=$(if ($selected.run -ne $latest.run) { $latest })
    }
}
function Invoke-Logged([string]$Command, [string[]]$Arguments, [string]$Directory, [string]$Log) {
    [void](Get-Command $Command -ErrorAction Stop)
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Log))
    Push-Location $Directory
    $previous = $ErrorActionPreference
    try {
        # Native stderr is a stream, not a PowerShell exception (Windows PS 5.1).
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        & $Command @Arguments 1> $Log 2> "$Log.stderr"
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous; Pop-Location }
    if ($code -ne 0) { throw "$Command failed ($code). See $Log and $Log.stderr" }
}
function Get-RelativeName([string]$Base, [string]$Path) {
    # PowerShell can interpret absolute Unix paths as relative URIs.
    $directory = [IO.Path]::GetFullPath($Base).TrimEnd('/','\') + [IO.Path]::DirectorySeparatorChar
    $baseUri = [Uri]::new($directory, [UriKind]::Absolute)
    $fileUri = [Uri]::new([IO.Path]::GetFullPath($Path), [UriKind]::Absolute)
    return [Uri]::UnescapeDataString($baseUri.MakeRelativeUri($fileUri).ToString())
}
function Get-RepositoryFiles([string]$Root) {
    $skip = @('.git','.vs','.artifacts','bin','obj','node_modules','apm_modules','packages','TestResults')
    foreach ($item in Get-ChildItem -LiteralPath $Root -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($item.PSIsContainer) {
            if ($item.Name -notin $skip -and -not (Test-Path (Join-Path $item.FullName '.git'))) { Get-RepositoryFiles $item.FullName }
        } else { $item }
    }
}

function Get-NodeTool([string]$Root, [string]$Package, [string]$Command) {
    $folder = Join-Path $Root "node_modules/$Package"
    $manifest = Join-Path $folder 'package.json'
    if (-not (Test-Path $manifest)) { throw "Missing $Package. Run tools/Install-Tooling.ps1 -Node first." }
    $bin = (Read-JsonFile $manifest).bin
    $relative = if ($bin -is [string]) { $bin } else { $bin.$Command }
    return [IO.Path]::GetFullPath((Join-Path $folder $relative))
}
function Write-CsvFile([string]$Path, $Rows) {
    Write-Utf8 $Path ((@($Rows | ConvertTo-Csv -NoTypeInformation) -join "`n") + "`n")
}
function Read-SafeXml([string]$Path) {
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [Xml.XmlReader]::Create($Path, $settings)
    try { $document = [Xml.XmlDocument]::new(); $document.Load($reader); return ,$document }
    finally { $reader.Dispose() }
}
