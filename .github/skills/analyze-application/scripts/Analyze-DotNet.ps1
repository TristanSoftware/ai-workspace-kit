#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Application,
    [string[]]$Project = @(),
    [switch]$NoRestore,
    [string]$WorkspaceRoot = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..')))
)
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
. (Join-Path $WorkspaceRoot 'tools/Convert-Extraction.ps1')
$app = @(Get-Applications $WorkspaceRoot @($Application))[0]
$repo = Resolve-LocalPath $WorkspaceRoot $app.path
if (-not (Test-AppRepository $repo)) { throw "Clone $Application first." }
$selection = if ($Project.Count) { 'targeted' } else { 'full' }
$configuration = 'Debug'
$projects = @()
$initialState = Get-RepositoryState $repo
$runId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$output = Join-Path $WorkspaceRoot ".artifacts/apps/$Application/dotnet/$runId"
[void][IO.Directory]::CreateDirectory($output)
$errors = [Collections.Generic.List[string]]::new()
$coverage = [Collections.Generic.List[object]]::new()
$classes = [Collections.Generic.List[object]]::new()
$structure = [Collections.Generic.List[object]]::new()
$references = [Collections.Generic.List[object]]::new()
$packages = [Collections.Generic.List[object]]::new()
$oldRollForward = $env:DOTNET_ROLL_FORWARD
try {
    $configPath = Join-Path $repo 'docs/analysis.json'
    $config = if (Test-Path $configPath) { Read-JsonFile $configPath } else { [pscustomobject]@{} }
    $config = Get-Field $config 'dotnet' $config
    $configuration = Get-Field $config 'configuration' 'Debug'
    if (-not $Project.Count) { $Project = @(Get-Field $config 'projects' @()) }
    $projects = @(if ($Project.Count) { $Project | ForEach-Object { Resolve-LocalPath $repo $_ } } else { Get-RepositoryFiles $repo | Where-Object Extension -eq '.csproj' | ForEach-Object FullName })
    if (-not $projects.Count) { throw 'No C# projects selected. Configure docs/analysis.json.' }
    foreach ($p in $projects) { if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or [IO.Path]::GetExtension($p) -ne '.csproj') { throw "Missing/invalid C# project: $p" } }
    $msbuild = 'dotnet'; $prefix = @('msbuild')
    if ((Get-Field $config 'msbuild' 'dotnet') -eq 'visualstudio') {
        $found = Get-Command MSBuild.exe -ErrorAction SilentlyContinue
        if ($found) { $msbuild = $found.Source }
        else {
            if (-not ${env:ProgramFiles(x86)}) { throw 'MSBuild.exe requires Windows and Visual Studio build tools.' }
            $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
            if (-not (Test-Path $vswhere)) { throw 'Use Developer PowerShell for VS with MSBuild 17.8+.' }
            $msbuild = @(& $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -find 'MSBuild/**/Bin/MSBuild.exe' | Select-Object -First 1)[0]
            if (-not $msbuild) { throw 'MSBuild not found.' }
        }
        $prefix = @()
    }
    # Applies to the documentation tool runtime, not to application target frameworks.
    $env:DOTNET_ROLL_FORWARD = 'Major'
    if (-not $NoRestore) { Invoke-Logged 'dotnet' @('tool','restore') $WorkspaceRoot (Join-Path $output 'tool-restore.log') }
    Invoke-Logged 'dotnet' @('tool','run','docfx','--','--version') $WorkspaceRoot (Join-Path $output 'docfx-version.log')
    Invoke-Logged 'dotnet' @('--version') $repo (Join-Path $output 'sdk-version.log')
    $sdkMajor = [int]((Get-Content (Join-Path $output 'sdk-version.log') -Raw).Trim().Split('.')[0])
    $index = 0
    foreach ($projectPath in $projects) {
        $index++
        $relativeProject = Get-RelativeName $repo $projectPath
        $projectOutput = Join-Path $output ('raw/p{0:d4}' -f $index)
        [void][IO.Directory]::CreateDirectory($projectOutput)
        $evaluate = @($projectPath,'-nologo',"-p:Configuration=$configuration",'-getProperty:TargetFramework,TargetFrameworks,TargetFrameworkVersion,AssemblyName','-getItem:Compile,ProjectReference,PackageReference')
        try {
            if (-not $NoRestore) {
                Invoke-Logged $msbuild ($prefix + @($projectPath,'-nologo','-t:Restore','-p:RestorePackagesConfig=true',"-p:Configuration=$configuration")) $repo (Join-Path $projectOutput 'restore.log')
            }
            Invoke-Logged $msbuild ($prefix + $evaluate) $repo (Join-Path $projectOutput 'evaluation.json')
            $base = Read-JsonFile (Join-Path $projectOutput 'evaluation.json')
            $tfms = @(if ($base.Properties.TargetFrameworks) { $base.Properties.TargetFrameworks.Split(';') } elseif ($base.Properties.TargetFramework) { $base.Properties.TargetFramework } else { '' })
            $filter = @(Get-Field $config 'frameworks' @())
            if ($filter.Count) { $tfms = @($tfms | Where-Object { $_ -in $filter }) }
            if (-not $tfms.Count) { throw 'No framework matches the configured filter.' }
            try {
                $packageArgs = @('list',$projectPath,'package','--include-transitive','--format','json','--output-version','1')
                if ($sdkMajor -ge 10) { $packageArgs += '--no-restore' }
                Invoke-Logged 'dotnet' $packageArgs $repo (Join-Path $projectOutput 'packages.json')
                $packageModel = Read-JsonFile (Join-Path $projectOutput 'packages.json')
                foreach ($entry in @(Get-Field $packageModel 'projects' @())) {
                    foreach ($framework in @(Get-Field $entry 'frameworks' @())) {
                        if ($filter.Count -and $framework.framework -notin $filter) { continue }
                        foreach ($kind in @('topLevelPackages','transitivePackages')) {
                            foreach ($package in @(Get-Field $framework $kind @())) {
                                $packages.Add([pscustomobject]@{project=$relativeProject;framework=$framework.framework;kind=$kind;id=$package.id;version=(Get-Field $package 'resolvedVersion' '')})
                            }
                        }
                    }
                }
            } catch { $errors.Add("${relativeProject}: NuGet: $($_.Exception.Message)") }
            foreach ($tfm in $tfms) {
                $label = if ($tfm) { $tfm } else { 'default' }
                if ($label -notmatch '^[a-zA-Z0-9._-]+$') { throw "Unexpected framework: $label" }
                $targetOutput = Join-Path $projectOutput $label
                [void][IO.Directory]::CreateDirectory($targetOutput)
                try {
                    $evaluateArgs = $prefix + $evaluate
                    if ($tfm) { $evaluateArgs += "-p:TargetFramework=$tfm" }
                    Invoke-Logged $msbuild $evaluateArgs $repo (Join-Path $targetOutput 'msbuild.json')
                    $model = Read-JsonFile (Join-Path $targetOutput 'msbuild.json')
                    foreach ($item in @(Get-Field $model.Items 'Compile' @())) {
                        $structure.Add([pscustomobject]@{project=$relativeProject;framework=$label;path=(Get-RelativeName $repo $item.FullPath)})
                    }
                    foreach ($item in @(Get-Field $model.Items 'ProjectReference' @())) {
                        $references.Add([pscustomobject]@{project=$relativeProject;framework=$label;target=(Get-RelativeName $repo $item.FullPath);absoluteTarget=$item.FullPath})
                    }
                    $properties = @{Configuration=$configuration}
                    if ($tfm) { $properties.TargetFramework=$tfm }
                    $docfx = @{
                        metadata=@(@{src=@(@{src=(Split-Path -Parent $projectPath);files=@((Split-Path -Leaf $projectPath))});dest='api';properties=$properties;includePrivateMembers=$true;includeExplicitInterfaceImplementations=$true;disableDefaultFilter=$true;allowCompilationErrors=$false;noRestore=$true})
                        build=@{content=@(@{files=@('api/**/*.yml')});dest='model';exportRawModel=$true;dryRun=$true}
                    }
                    $docfxPath = Join-Path $targetOutput 'docfx.json'
                    Write-JsonFile $docfxPath $docfx
                    Invoke-Logged 'dotnet' @('tool','run','docfx','--','metadata',$docfxPath) $WorkspaceRoot (Join-Path $targetOutput 'docfx-metadata.log')
                    Invoke-Logged 'dotnet' @('tool','run','docfx','--','build',$docfxPath) $WorkspaceRoot (Join-Path $targetOutput 'docfx-model.log')
                    $models = @(Get-ChildItem -LiteralPath $targetOutput -Recurse -Filter '*.raw.json' -File)
                    if (-not $models.Count) { throw 'DocFX generated no JSON models; inspect metadata diagnostics.' }
                    foreach ($raw in $models) {
                        $document = Read-JsonFile $raw.FullName
                        foreach ($item in @(Get-Field $document 'items' @($document))) {
                            $kind = Get-Field $item 'type' ''
                            if ($kind -notin @('Class','Interface','Struct','Enum','Delegate')) { continue }
                            $source = Get-Field $item 'source'
                            $sourcePath = Get-Field (Get-Field $source 'remote') 'path' ''
                            if (-not $sourcePath) {
                                $sourcePath = Get-Field $source 'path' ''
                                if ($sourcePath -and $sourcePath -match '^\.\.[/\\]') {
                                    $sourcePath = Get-RelativeName $repo (Join-Path $targetOutput $sourcePath)
                                }
                            }
                            $classes.Add([pscustomobject]@{
                                project=$relativeProject; framework=$label; uid=$item.uid; kind=$kind
                                namespace=(Get-DocfxIds (Get-Field $item 'namespace' ''))
                                source=$sourcePath; startLine=(Get-Field $source 'startLine' '')
                                inherits=(@(Get-DocfxIds (Get-Field $item 'inheritance' @())) -join ';')
                                implements=(@(Get-DocfxIds (Get-Field $item 'implements' @())) -join ';')
                            })
                        }
                    }
                    $coverage.Add([pscustomobject]@{project=$relativeProject;framework=$label;status='extracted'})
                } catch {
                    $errors.Add("${relativeProject} [$label]: $($_.Exception.Message)")
                    $coverage.Add([pscustomobject]@{project=$relativeProject;framework=$label;status='failed'})
                }
            }
        } catch { $errors.Add("${relativeProject}: $($_.Exception.Message)"); $coverage.Add([pscustomobject]@{project=$relativeProject;framework='unknown';status='failed'}) }
    }
} catch { $errors.Add($_.Exception.Message) }
finally { $env:DOTNET_ROLL_FORWARD = $oldRollForward }

foreach ($dataset in @(@{name='classes';rows=$classes},@{name='structure';rows=$structure},@{name='project-references';rows=$references},@{name='packages';rows=$packages})) {
    $csv = @($dataset.rows | ConvertTo-Csv -NoTypeInformation)
    Write-Utf8 (Join-Path $output ($dataset.name + '.csv')) (($csv -join "`n") + "`n")
}
$finalState = Get-RepositoryState $repo
if ($initialState.revision -ne $finalState.revision) { $errors.Add('Git revision changed during extraction; rerun on a stable checkout.') }
$state = if ($errors.Count) { 'partial' } else { 'complete' }
$report = @{application=$Application;engine='dotnet';selection=$selection;revision=$initialState.revision;dirty=($initialState.dirty -or $finalState.dirty);createdUtc=[DateTime]::UtcNow.ToString('o');configuration=$configuration;status=$state;projects=$projects.Count;types=$classes.Count;coverage=@($coverage.ToArray());errors=@($errors.ToArray());scope='MSBuild evaluation and DocFX types for selected projects/configuration/frameworks. Not a complete runtime call graph. startLine uses the native DocFX value.'}
Write-JsonFile (Join-Path $output 'report.json') $report
$basePath = Split-Path -Parent $output
$pointer = @{run=$runId;status=$state;selection=$selection}
Write-JsonFile (Join-Path $basePath 'latest.json') $pointer
if ($selection -eq 'full' -and $state -eq 'complete') {
    Write-JsonFile (Join-Path $basePath 'latest-full.json') $pointer
}
Write-Output "$Application | $state | $($projects.Count) projects | $($classes.Count) types | $($errors.Count) errors"
Write-Output "Outputs: $output"
if ($errors.Count) { throw "Extraction incomplete. Read report.json; logs remain on disk." }
