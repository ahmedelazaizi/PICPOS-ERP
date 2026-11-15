# HTTP round-trip e2e on REAL PostgreSQL (throwaway cluster 127.0.0.1:55432 ONLY).
# Starts/checks the cluster, creates picpos_qa_http, runs test/http_e2e through the
# GLOBAL serial lock (D:\qa\tools\flutter_serial.ps1), collects results, drops the DB.
# Never touches 5432/5433. Usage: pwsh -File tool\pg\run_http_e2e.ps1 [-Only j06_returns_http_test.dart]
[CmdletBinding()]
param(
    [string]$LogDirectory = 'D:\qa\logs',
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin',
    [string]$Only = '',
    [string]$MaintenanceDatabase = 'picpos_qa',
    [switch]$KeepDatabase
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$db = 'picpos_qa_http'
$psql = Join-Path $PgBin 'psql.exe'
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
New-Item -ItemType Directory -Force $LogDirectory | Out-Null
$log = Join-Path $LogDirectory "http_e2e_$stamp.log"
$env:PGPASSWORD = 'picpos_test_only'
function Invoke-Admin([string]$Sql) {
    & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d $MaintenanceDatabase -v ON_ERROR_STOP=1 -At -c $Sql 2>&1
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $Sql" }
}
$created = $false
$code = 1
Push-Location $root
try {
    if (-not (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue)) {
        & (Join-Path $PgBin 'pg_ctl.exe') -D D:\qa\pg-test\data -o '-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=off' -l D:\qa\pg-test\pg.log start
        Start-Sleep -Seconds 3
        if (-not (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue)) { throw 'cluster not listening on 55432' }
    }
    Invoke-Admin 'SELECT version()' | Select-Object -First 1 | Tee-Object -FilePath $log -Append
    if ((Invoke-Admin "SELECT 1 FROM pg_database WHERE datname='$db'") -ne '1') {
        Invoke-Admin "CREATE DATABASE $db" | Out-Null
        $created = $true
    }
    $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$db"
    $target = if ($Only) { "test/http_e2e/$Only" } else { 'test/http_e2e/' }
    $args = @('flutter', 'test', $target, '--no-pub', '--tags', 'needs_postgres', '--run-skipped', '--concurrency=1', '-r', 'expanded')
    "COMMAND: & D:\qa\tools\flutter_serial.ps1 $($args -join ' ')" | Tee-Object -FilePath $log -Append
    $watch = [Diagnostics.Stopwatch]::StartNew()
    & D:\qa\tools\flutter_serial.ps1 @args *>> $log
    $code = $LASTEXITCODE
    "RESULT EXIT=$code ELAPSED_MS=$($watch.ElapsedMilliseconds) LOG=$log" | Tee-Object -FilePath $log -Append
    # per-file counts: last "+P -F" progress line of every file section
    Select-String -Path $log -Pattern '^\d\d:\d\d \+\d+( -\d+)?: (All tests passed|Some tests failed)' |
        Select-Object -Last 1 | ForEach-Object Line | Tee-Object -FilePath $log -Append
} finally {
    if ($created -and -not $KeepDatabase) {
        Invoke-Admin "DROP DATABASE $db WITH (FORCE)" | Out-Null
        "dropped $db" | Add-Content $log
    }
    Pop-Location
}
exit $code
