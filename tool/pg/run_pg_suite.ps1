# Disposable PostgreSQL 18 QA runner. Never uses the owner's instances.
[CmdletBinding()]
param(
    [string]$LogDirectory = 'D:\qa\logs',
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin',
    [string]$Flutter = 'flutter',
    [switch]$SkipExisting,
    [switch]$ExistingOnly
)
$ErrorActionPreference = 'Stop'
if ($SkipExisting -and $ExistingOnly) { throw 'SkipExisting and ExistingOnly are mutually exclusive' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
$db = "picpos_qa_run_$stamp"
$cloudDb = "picpos_qa_cloud_$stamp"
$psql = Join-Path $PgBin 'psql.exe'
New-Item -ItemType Directory -Force $LogDirectory | Out-Null
$log = Join-Path $LogDirectory "pg_suite_$stamp.log"
$oldEnv = @{}
foreach ($key in @('PGPASSWORD','PG_TEST_DSN','TEST_DB_HOST','TEST_DB_PORT',
        'TEST_DB_USER','TEST_DB_PASSWORD','TEST_DB_NAME','APPDATA')) {
    $oldEnv[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
}
function Invoke-QaSql([string]$Database, [string]$Sql) {
    if ($Database -ne 'picpos_qa' -and $Database -notin @($db,$cloudDb)) {
        throw "Refusing unexpected database: $Database"
    }
    & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d $Database -v ON_ERROR_STOP=1 -c $Sql 2>&1 |
        Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $LASTEXITCODE" }
}
function Invoke-FlutterCheck([string[]]$Arguments, [string]$Name) {
    $suiteLog = Join-Path $LogDirectory "pg_${Name}_$stamp.log"
    "COMMAND: $Flutter $($Arguments -join ' ')" | Tee-Object -FilePath $log -Append
    $watch = [Diagnostics.Stopwatch]::StartNew()
    # Windows PowerShell 5 turns redirected native stderr into ErrorRecord.
    # Preserve that evidence without terminating before recording the exit code.
    $ErrorActionPreference = 'Continue'
    # Commands are serial. Retry errno 183 only after the prior command exits.
    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        # Isolate Flutter's build-dir config through a process-local APPDATA.
        # Never delete a loaded native DLL or change the owner's Flutter config.
        $relativeBuild = "tool/pg/.runtime/$stamp/$Name-$attempt/build"
        $settingsDirectory = Join-Path $root "tool/pg/.runtime/$stamp/$Name-$attempt/settings"
        New-Item -ItemType Directory -Force $settingsDirectory | Out-Null
        $settingsFile = Join-Path $settingsDirectory '.flutter_settings'
        if (Test-Path -LiteralPath $settingsFile) { throw "Refusing existing settings: $settingsFile" }
        $json = @{ 'build-dir' = $relativeBuild } | ConvertTo-Json
        [IO.File]::WriteAllText($settingsFile, $json, [Text.UTF8Encoding]::new($false))
        $env:APPDATA = $settingsDirectory
        "BUILD_DIR: $relativeBuild" | Add-Content $log
        & $Flutter @Arguments 2>&1 | ForEach-Object { $_.ToString() } | Tee-Object -FilePath $suiteLog
        $code = $LASTEXITCODE
        if ($code -eq 0 -or -not (Select-String -LiteralPath $suiteLog -Pattern 'errno = 183|errno 183' -Quiet)) { break }
        if ($attempt -lt 2) {
            # Re-inspect the destination before retrying in a NEW build directory.
            Get-Item -LiteralPath (Join-Path $root "$relativeBuild/native_assets/windows/sqlite3.dll") -ErrorAction SilentlyContinue |
                Select-Object FullName,Length,LastWriteTime | Out-String | Add-Content $log
            "errno 183: prior command exited; retry $($attempt+1) in fresh build directory" | Add-Content $log
            Start-Sleep -Seconds 5
        }
    }
    "RESULT: $Name EXIT=$code ELAPSED_MS=$($watch.ElapsedMilliseconds) LOG=$suiteLog" |
        Tee-Object -FilePath $log -Append
    return [int]$code
}
$created = @()
$failed = $false
Push-Location $root
try {
    $env:PGPASSWORD = 'picpos_test_only'
    $listener = Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue
    if (-not $listener) {
        # Exact documented start command; never stop/restart a listening cluster.
        & (Join-Path $PgBin 'pg_ctl.exe') -D D:\qa\pg-test\data -o '-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=off' -l D:\qa\pg-test\pg.log start
        if ($LASTEXITCODE -ne 0) { throw 'Could not start disposable cluster' }
        if (-not (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue)) {
            throw 'Disposable cluster is not listening on 55432'
        }
    }
    Invoke-QaSql 'picpos_qa' 'SELECT version();'
    foreach ($name in @($db,$cloudDb)) {
        if ($name -notmatch '^picpos_qa_(run|cloud)_[0-9_]+$') { throw "Unsafe name: $name" }
        Invoke-QaSql 'picpos_qa' "CREATE DATABASE $name"
        $created += $name
    }
    $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$db"
    $env:TEST_DB_HOST = '127.0.0.1'
    $env:TEST_DB_PORT = '55432'
    $env:TEST_DB_USER = 'picpos_test'
    $env:TEST_DB_PASSWORD = 'picpos_test_only'
    $env:TEST_DB_NAME = $cloudDb
    if (-not $SkipExisting) {
        $result = Invoke-FlutterCheck @('test','test/integration_pg/','--no-pub','--tags','pg','--run-skipped','--concurrency=1','-r','expanded') 'existing'
        if ($result[-1] -ne 0) { $failed = $true }
    }
    if (-not $ExistingOnly) {
        $result = Invoke-FlutterCheck @('test','test/e2e/','test/pg_e2e/','--no-pub','--tags','needs_postgres','--run-skipped','--concurrency=1','-r','expanded') 'needs_postgres'
        if ($result[-1] -ne 0) { $failed = $true }
    }
} finally {
    foreach ($name in $created) {
        # Only databases created by this invocation, with fixed host and port.
        Invoke-QaSql 'picpos_qa' "DROP DATABASE $name WITH (FORCE)"
    }
    foreach ($key in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($key, $oldEnv[$key], 'Process') }
    Pop-Location
}
if ($failed) { exit 1 }
exit 0
