# L6 المختصر — عمليتا OS متوازيتان تبيعان المنتجات نفسها على PostgreSQL الاختباري.
# 127.0.0.1:55432 فقط، قاعدة picpos_qa_bulk_<ts> تُنشأ وتُحذف هنا (نمط tool/pg/run_pg_suite.ps1).
# لا يلمس 5432/5433 ولا قواعد المالك.
#
#   & D:\qa\tools\flutter_serial.ps1 pwsh -File tool\qa\run_pg_bulk_l6.ps1 -Invoices 200
[CmdletBinding()]
param(
    [int]$Invoices = 200,
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin',
    [string]$Root = 'D:\qa\db_corruption',
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
)
$ErrorActionPreference = 'Stop'
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$db = "picpos_qa_bulk_$ts"
if ($db -notmatch '^picpos_qa_bulk_[0-9_]+$') { throw "Unsafe name: $db" }
$run = Join-Path $Root "${ts}_L6pg"
New-Item -ItemType Directory -Force $run | Out-Null
$psql = Join-Path $PgBin 'psql.exe'
$flutter = (Get-Command flutter).Source
$env:PGPASSWORD = 'picpos_test_only'

function Invoke-QaSql([string]$Database, [string]$Sql) {
    if ($Database -ne 'picpos_qa' -and $Database -ne $db) { throw "Refusing unexpected database: $Database" }
    & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d $Database -v ON_ERROR_STOP=1 -c $Sql 2>&1
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $LASTEXITCODE" }
}
function Start-Role([string]$role, [string]$name) {
    $env:PG_L6_ROLE = $role; $env:PG_L6_NAME = $name
    $tag = if ($name) { "${role}_$name" } else { $role }
    return Start-Process -FilePath $flutter -WorkingDirectory $ProjectRoot -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $run "$tag.out.log") -RedirectStandardError (Join-Path $run "$tag.err.log") `
        -ArgumentList @('test', 'test/pg_e2e/bulk_invoice_multiprocess_pg_test.dart', '--no-pub', '--concurrency=1', '-r', 'expanded')
}

$created = $false
try {
    $listener = Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue
    if (-not $listener) {
        & (Join-Path $PgBin 'pg_ctl.exe') -D D:\qa\pg-test\data -o '-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=off' -l D:\qa\pg-test\pg.log start
        if ($LASTEXITCODE -ne 0) { throw 'Could not start disposable cluster' }
    }
    Invoke-QaSql 'picpos_qa' "CREATE DATABASE $db"; $created = $true
    $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$db"
    $env:PG_L6_OUT = $run
    $env:PG_L6_INVOICES = "$Invoices"
    "L6 run dir: $run ; db=$db"

    $p = Start-Role 'seed' ''; $p.WaitForExit()
    # الأدوار الأخرى تُتخطّى بـskip؛ إن كان seed.json غائباً فالبذر فشل.
    if (-not (Test-Path (Join-Path $run 'seed.json'))) { throw "seed failed (exit $($p.ExitCode)); see seed.*.log" }

    $a = Start-Role 'worker' 'A'
    $b = Start-Role 'worker' 'B'
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not ((Test-Path (Join-Path $run 'ready_A')) -and (Test-Path (Join-Path $run 'ready_B')))) {
        if ($a.HasExited -or $b.HasExited -or $sw.Elapsed.TotalMinutes -gt 20) { throw 'a worker died before the barrier; see worker_*.log' }
        Start-Sleep -Milliseconds 200
    }
    Set-Content (Join-Path $run 'go') 'go'
    $t = [Diagnostics.Stopwatch]::StartNew()
    $a.WaitForExit(); $b.WaitForExit()
    "workers finished in $([int]$t.Elapsed.TotalSeconds)s (exit A=$($a.ExitCode) B=$($b.ExitCode))"

    $v = Start-Role 'verify' ''; $v.WaitForExit()
    "verify exit=$($v.ExitCode)"
    if (Test-Path (Join-Path $run 'verify.json')) { Get-Content (Join-Path $run 'verify.json') -Raw }
} finally {
    if ($created) { Invoke-QaSql 'picpos_qa' "DROP DATABASE $db WITH (FORCE)" }
}
