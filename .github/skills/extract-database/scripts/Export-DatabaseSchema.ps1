#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Application,
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]*$')][string]$Name,
    [Parameter(Mandatory)][ValidateSet('SqlServer','PostgreSQL')][string]$Engine,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Server,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Database,
    [ValidateRange(1,65535)][int]$Port = 5432,
    [string]$WorkspaceRoot = ''
)
if (-not $WorkspaceRoot) {
    $candidate = $PSScriptRoot
    while ($candidate -and -not ((Test-Path (Join-Path $candidate 'workspace.json')) -and (Test-Path (Join-Path $candidate 'tools/Common.ps1')))) { $candidate = Split-Path -Parent $candidate }
    if (-not $candidate) { throw 'Run within the team workspace or pass -WorkspaceRoot.' }
    $WorkspaceRoot = $candidate
}
. (Join-Path $WorkspaceRoot 'tools/Common.ps1')
[void](Get-Applications $WorkspaceRoot @($Application))
# Keep Database a database name: libpq also accepts connection strings in --dbname.
if ($Database -match '[=\r\n]' -or $Database -match '^postgres(ql)?://') { throw 'Database must be a name, not a connection string.' }
if ($Server -match '[\r\n]') { throw 'Invalid server name.' }
$runId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$root = Join-Path $WorkspaceRoot ".artifacts/apps/$Application/database/$Name"
$output = Join-Path $root $runId
[void][IO.Directory]::CreateDirectory($output)
$state = 'complete'
$failure = ''
try {
    if ($Engine -eq 'SqlServer') {
        Invoke-Logged 'SqlPackage' @('/Version') $WorkspaceRoot (Join-Path $output 'tool-version.log')
        $arguments = @('/Action:Extract',"/SourceServerName:$Server","/SourceDatabaseName:$Database",
            "/TargetFile:$(Join-Path $output 'schema')",'/p:ExtractTarget=SchemaObjectType',
            '/p:ExtractAllTableData=false','/p:ExtractReferencedServerScopedElements=false','/p:VerifyExtraction=true')
        Invoke-Logged 'SqlPackage' $arguments $WorkspaceRoot (Join-Path $output 'extract.log')
        $objects = @(Get-ChildItem -LiteralPath (Join-Path $output 'schema') -Recurse -Filter '*.sql' -File | ForEach-Object {
            [pscustomobject]@{path=(Get-RelativeName $output $_.FullName);bytes=$_.Length}
        })
        Write-Utf8 (Join-Path $output 'objects.csv') ((@($objects | ConvertTo-Csv -NoTypeInformation) -join "`n") + "`n")
    } else {
        Invoke-Logged 'pg_dump' @('--version') $WorkspaceRoot (Join-Path $output 'tool-version.log')
        $archive = Join-Path $output 'schema.dump'
        Invoke-Logged 'pg_dump' @('--schema-only','--format=custom','--no-owner','--no-privileges','--no-password',
            "--host=$Server","--port=$Port","--dbname=$Database","--file=$archive") $WorkspaceRoot (Join-Path $output 'extract.log')
        Invoke-Logged 'pg_restore' @('--list',$archive) $WorkspaceRoot (Join-Path $output 'objects.list')
        # No --dbname: pg_restore writes a file and never connects to a target database.
        Invoke-Logged 'pg_restore' @('--schema-only','--no-owner','--no-privileges',
            "--file=$(Join-Path $output 'schema.sql')",$archive) $WorkspaceRoot (Join-Path $output 'render.log')
    }
} catch { $state = 'failed'; $failure = $_.Exception.Message }
Write-JsonFile (Join-Path $output 'report.json') @{
    application=$Application;name=$Name;engine=$Engine;server=$Server;database=$Database
    port=$(if ($Engine -eq 'PostgreSQL') { $Port } else { $null })
    createdUtc=[DateTime]::UtcNow.ToString('o');status=$state;schemaOnly=$true;error=$failure
}
Write-JsonFile (Join-Path $root 'latest.json') @{run=$runId;status=$state}
Write-Output "$Application / $Name | $Engine | $state | schema only"
Write-Output "Outputs: $output"
if ($state -ne 'complete') { throw 'Schema extraction failed. Read report.json and the local logs.' }
