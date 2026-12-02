# D5 (round 2, قسم ي) — L2 على PostgreSQL الاختباري (127.0.0.1:55432 فقط) عبر عمليات OS متعددة:
# كاشيران + 4 هواتف (6 عمليات flutter test) + sampler اختياري لا يوجد هنا، + إعادة إرسال بالـglobalId نفسه.
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_l2_r2.ps1 -N 100 -Resend 0.10
# القاعدة picpos_qa_l2_<ts> تُنشأ وتُحذف هنا (إلا مع -KeepDb). لا يلمس 5432/5433.
[CmdletBinding()]
param(
    [int]$N = 100,
    [double]$Resend = 0.10,
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin',
    [string]$Root = 'D:\qa\db_corruption',
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [int]$MaxRunSec = 780,
    [switch]$KeepDb
)
$ErrorActionPreference = 'Stop'
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$db = "picpos_qa_l2_$ts"
if ($db -notmatch '^picpos_qa_l2_[0-9_]+$') { throw "Unsafe name: $db" }
$run = Join-Path $Root "${ts}_L2pg"
New-Item -ItemType Directory -Force $run | Out-Null
$psql = Join-Path $PgBin 'psql.exe'
$flutter = (Get-Command flutter).Source
$env:PGPASSWORD = 'picpos_test_only'
$ci = [Globalization.CultureInfo]::InvariantCulture

function Invoke-QaSql([string]$Database, [string]$Sql) {
    if ($Database -ne 'picpos_qa' -and $Database -ne $db) { throw "Refusing unexpected database: $Database" }
    $o = & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d $Database -v ON_ERROR_STOP=1 -At -c $Sql 2>&1
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $LASTEXITCODE $o" }
    return @($o | ForEach-Object { "$_" })
}
function Start-Role([string]$role, [string]$name) {
    $env:PG_L2_ROLE = $role; $env:PG_L2_NAME = $name
    $tag = if ($name) { "${role}_$name" } else { $role }
    # جولة 4: `flutter test` المتزامنة قد تتسابق على نسخ build\native_assets\sqlite3.dll (PathExistsException errno 183)
    # فتموت فور الإطلاق؛ نعيد الإطلاق (حتى 5 مرات) إن ماتت خلال 15s وسجلّها يحمل هذا الخطأ.
    for ($try = 1; $try -le 5; $try++) {
    $proc = Start-Process -FilePath $flutter -WorkingDirectory $ProjectRoot -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $run "$tag.out.log") -RedirectStandardError (Join-Path $run "$tag.err.log") `
        -ArgumentList @('test', 'test/pg_e2e/l2_multiclient_multiprocess_pg_test.dart', '--no-pub', '--concurrency=1', '-r', 'expanded')
    if ($proc.WaitForExit(15000) -and (Select-String -Path (Join-Path $run "$tag.err.log") -Pattern 'PathExistsException' -Quiet)) { Write-Host "relaunch $tag (native_assets race, try $try)"; continue }
    return $proc
    }
    return $proc
}

$created = $false
$result = [ordered]@{ database = $db; run_dir = $run; n_per_actor = $N; resend = $Resend }
try {
    if (-not (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue)) { throw 'test PG not listening on 55432' }
    $result.pg_settings = @('fsync', 'full_page_writes', 'synchronous_commit', 'data_checksums') | ForEach-Object { "$_=" + (Invoke-QaSql 'picpos_qa' "show $_") }
    Invoke-QaSql 'picpos_qa' "CREATE DATABASE $db" | Out-Null; $created = $true
    $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$db"
    $env:PG_L2_OUT = $run; $env:PG_L2_N = "$N"; $env:PG_L2_RESEND = $Resend.ToString($ci)
    "L2pg run dir: $run ; db=$db ; N=$N ; resend=$Resend ; $($result.pg_settings -join ' ')"

    $p = Start-Role 'seed' ''; $p.WaitForExit()
    if (-not (Test-Path (Join-Path $run 'seed.json'))) { throw "seed failed (exit $($p.ExitCode)); see seed.*.log" }

    $actors = @{}
    0..1 | ForEach-Object { $actors["c$_"] = Start-Role 'cashier' "$_" }
    0..3 | ForEach-Object { $actors["p$_"] = Start-Role 'phone' "$_" }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $all = $true
        foreach ($a in $actors.Keys) { if (-not (Test-Path (Join-Path $run "ready_$a"))) { $all = $false } }
        if ($all) { break }
        if ($sw.Elapsed.TotalMinutes -gt 10 -or ($actors.Values | Where-Object { $_.HasExited })) { throw 'an actor died before the barrier; see cashier_*/phone_* logs' }
        Start-Sleep -Milliseconds 200
    }
    Set-Content (Join-Path $run 'go') 'go'
    $t = [Diagnostics.Stopwatch]::StartNew()
    foreach ($a in $actors.Keys) {
        $left = [Math]::Max(1000, ($MaxRunSec * 1000) - $t.ElapsedMilliseconds)
        if (-not $actors[$a].WaitForExit($left)) { "actor $a exceeded MaxRunSec; killing"; & taskkill /PID $actors[$a].Id /T /F | Out-Null; $result."actor_${a}_timeout" = $true }
    }
    $result.actors_elapsed_s = [int]$t.Elapsed.TotalSeconds
    $v = Start-Role 'verify' ''; $v.WaitForExit()
    $result.verify_exit = $v.ExitCode
    if (Test-Path (Join-Path $run 'verify.json')) { $result.verify = Get-Content (Join-Path $run 'verify.json') -Raw | ConvertFrom-Json }
    try {
        Invoke-QaSql $db 'CREATE EXTENSION IF NOT EXISTS amcheck' | Out-Null
        $amLog = Join-Path $run 'pg_amcheck.log'
        & (Join-Path $PgBin 'pg_amcheck.exe') -h 127.0.0.1 -p 55432 -U picpos_test -d $db --heapallindexed *> $amLog
        $result.pg_amcheck_exit = $LASTEXITCODE
        $result.pg_amcheck_output_lines = @(Get-Content $amLog -ErrorAction SilentlyContinue).Count
        $result.checksum_failures = "" + (Invoke-QaSql $db "select coalesce(checksum_failures,0) from pg_stat_database where datname=current_database()")
    } catch { $result.amcheck_error = "$_" }
} finally {
    if ($created -and -not $KeepDb) { try { Invoke-QaSql 'picpos_qa' "DROP DATABASE $db WITH (FORCE)" | Out-Null } catch { "drop failed: $_" } }
    $result | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $run 'l2pg_result.json') -Encoding utf8
    $result | ConvertTo-Json -Depth 10
}
