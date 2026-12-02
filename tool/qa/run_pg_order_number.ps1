# Runs one PG test file on a disposable DB (127.0.0.1:55432, picpos_qa_<suite>) and drops it.
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_order_number.ps1
[CmdletBinding()]
param(
    [string]$TestFile = 'test/pg_e2e/order_number_lock_pg_test.dart',
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin',
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
)
$ErrorActionPreference = 'Stop'
$db = "picpos_qa_ordno_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
if ($db -notmatch '^picpos_qa_ordno_[0-9_]+$') { throw "Unsafe name: $db" }
$psql = Join-Path $PgBin 'psql.exe'
$env:PGPASSWORD = 'picpos_test_only'
function Invoke-QaSql([string]$Sql) {
    & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d picpos_qa -v ON_ERROR_STOP=1 -c $Sql 2>&1
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $LASTEXITCODE" }
}
$created = $false
Push-Location $ProjectRoot
try {
    Invoke-QaSql "CREATE DATABASE $db"; $created = $true
    $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$db"
    "db=$db"
    flutter test $TestFile --no-pub --concurrency=1 -r expanded
    $code = $LASTEXITCODE
} finally {
    Pop-Location
    if ($created) { Invoke-QaSql "DROP DATABASE $db WITH (FORCE)" }
}
exit $code
