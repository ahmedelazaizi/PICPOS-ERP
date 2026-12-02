# جولة 2 (هـ) — PostgreSQL الاختباري 127.0.0.1:55432 فقط (D:\qa\pg-test\README):
# N عمال OS متوازين يبيعون فواتير متعددة الأسطر على المنتجات نفسها بترتيبات مختلفة، + sampler
# لانتظار الأقفال (document_sequences وغيرها)، + (اختياري) اختبار انهيار: قتل عملية postgres
# أثناء الكتابة ثم إعادة تشغيل الخادم والتحقق من الثوابت + amcheck/pg_amcheck + مجاميع التحقق.
#
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_bulk_r2.ps1 -Workers A,B,C,D -Invoices 300
#   ... -CrashMode backend|postmaster -CrashAfterSec 45
#
# القاعدة picpos_qa_bulk_<ts> تُنشأ وتُحذف هنا (إلا مع -KeepDb). لا يلمس 5432/5433.
# إعادة تشغيل الخادم (للانهيار) تستعمل -PgOptions نفسها (أعِد بها الإعدادات المطلوبة: fsync…).
[CmdletBinding()]
param(
    [string[]]$Workers = @('A', 'B'),
    [int]$Invoices = 200,
    [int]$MinLines = 3,
    [int]$MaxLines = 8,
    [ValidateSet('none', 'backend', 'postmaster')][string]$CrashMode = 'none',
    [int]$CrashAfterSec = 45,
    [string]$PgOptions = '-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=off',
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin',
    [string]$Data = 'D:\qa\pg-test\data',
    [string]$PgLog = 'D:\qa\pg-test\pg.log',
    [string]$Root = 'D:\qa\db_corruption',
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [int]$MaxRunSec = 840,
    [int]$WorkSec = 0,   # >0: كل عامل يتوقف بنظافة بعد هذه المدّة (يكتب worker_*.json) بدل القتل عند MaxRunSec
    [switch]$KeepDb
)
$ErrorActionPreference = 'Stop'
# flutter_serial.ps1 يمرّر المصفوفة A,B كنص واحد 'A B' (جولة 3: شُغّل عامل واحد بالخطأ) — نفكّكها هنا.
$Workers = @($Workers | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ })
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$db = "picpos_qa_bulk_$ts"
if ($db -notmatch '^picpos_qa_bulk_[0-9_]+$') { throw "Unsafe name: $db" }
$run = Join-Path $Root "${ts}_R2pg"
New-Item -ItemType Directory -Force $run | Out-Null
$psql = Join-Path $PgBin 'psql.exe'
$flutter = (Get-Command flutter).Source
$env:PGPASSWORD = 'picpos_test_only'
$wlist = $Workers -join ','

function Invoke-QaSql([string]$Database, [string]$Sql, [switch]$Quiet) {
    if ($Database -ne 'picpos_qa' -and $Database -ne $db) { throw "Refusing unexpected database: $Database" }
    $ErrorActionPreference = 'Continue'   # الفشل يُحكَم بـ$LASTEXITCODE أدناه لا باستثناء NativeCommandError
    $o = & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d $Database -v ON_ERROR_STOP=1 -At -c $Sql 2>&1
    if ($LASTEXITCODE -ne 0) { throw "psql failed: $LASTEXITCODE $o" }
    # نصوص فقط: ErrorRecord (stderr تحت 5.1) داخل $result يجعل ConvertTo-Json -Depth 8 يدور بلا نهاية
    return @($o | ForEach-Object { "$_" })
}
function Start-Role([string]$role, [string]$name) {
    $env:PG_L6_ROLE = $role; $env:PG_L6_NAME = $name
    $tag = if ($name) { "${role}_$name" } else { $role }
    # جولة 4: `flutter test` المتزامنة قد تتسابق على نسخ build\native_assets\sqlite3.dll (PathExistsException errno 183)
    # فتموت فور الإطلاق؛ نعيد الإطلاق (حتى 5 مرات) إن ماتت خلال 15s وسجلّها يحمل هذا الخطأ.
    for ($try = 1; $try -le 5; $try++) {
    $proc = Start-Process -FilePath $flutter -WorkingDirectory $ProjectRoot -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $run "$tag.out.log") -RedirectStandardError (Join-Path $run "$tag.err.log") `
        -ArgumentList @('test', 'test/pg_e2e/bulk_invoice_multiprocess_pg_test.dart', '--no-pub', '--concurrency=1', '-r', 'expanded')
    if ($proc.WaitForExit(15000) -and (Select-String -Path (Join-Path $run "$tag.err.log") -Pattern 'PathExistsException' -Quiet)) { Write-Host "relaunch $tag (native_assets race, try $try)"; continue }
    return $proc
    }
    return $proc
}
function Wait-Pg([int]$sec = 120) {
    $ErrorActionPreference = 'Continue'   # psql يكتب "in recovery mode" على stderr؛ في PS 5.1 مع Stop يصير استثناءً
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $sec) {
        $o = & $psql -X -h 127.0.0.1 -p 55432 -U picpos_test -d picpos_qa -At -c 'select 1' 2>&1
        if ($LASTEXITCODE -eq 0 -and "$o".Trim() -eq '1') { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

$created = $false
$result = [ordered]@{ database = $db; run_dir = $run; workers = $Workers; invoices_per_worker = $Invoices; crash_mode = $CrashMode }
try {
    if (-not (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue)) { throw 'test PG not listening on 55432 (start it per D:\qa\pg-test\README)' }
    $result.pg_settings = @('fsync', 'full_page_writes', 'synchronous_commit', 'wal_sync_method', 'data_checksums', 'deadlock_timeout', 'shared_buffers') |
        ForEach-Object { "$_=" + (Invoke-QaSql 'picpos_qa' "show $_") }
    Invoke-QaSql 'picpos_qa' "CREATE DATABASE $db" | Out-Null; $created = $true
    $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$db"
    $env:PG_L6_OUT = $run; $env:PG_L6_INVOICES = "$Invoices"; $env:PG_L6_WORKERS = $wlist
    $env:PG_L6_MINLINES = "$MinLines"; $env:PG_L6_MAXLINES = "$MaxLines"; $env:PG_L6_MAXSEC = "$WorkSec"
    $env:PG_L6_STOP_AFTER_ERRS = $(if ($CrashMode -ne 'none') { '5' } else { '0' })
    "R2 PG run dir: $run ; db=$db ; workers=$wlist ; invoices/worker=$Invoices ; crash=$CrashMode ; $($result.pg_settings -join ' ')"

    $p = Start-Role 'seed' ''; $p.WaitForExit()
    if (-not (Test-Path (Join-Path $run 'seed.json'))) { throw "seed failed (exit $($p.ExitCode)); see seed.*.log" }

    $procs = @{}
    foreach ($w in $Workers) { $procs[$w] = Start-Role 'worker' $w }
    $sampler = Start-Role 'sampler' ''
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $all = $true
        foreach ($w in $Workers) { if (-not (Test-Path (Join-Path $run "ready_$w"))) { $all = $false } }
        if (-not (Test-Path (Join-Path $run 'ready_sampler'))) { $all = $false }
        if ($all) { break }
        if ($sw.Elapsed.TotalMinutes -gt 20 -or ($procs.Values | Where-Object { $_.HasExited })) { throw 'a role died before the barrier; see worker_*.log' }
        Start-Sleep -Milliseconds 200
    }
    Set-Content (Join-Path $run 'go') 'go'
    $t = [Diagnostics.Stopwatch]::StartNew()

    if ($CrashMode -ne 'none') {
        Start-Sleep -Seconds $CrashAfterSec
        $inflight = Invoke-QaSql $db "select count(*) from pg_stat_activity where datname=current_database() and state='active' and pid<>pg_backend_pid()"
        $result.active_backends_at_crash = "$inflight"
        $result.invoices_acked_before_crash = (Get-ChildItem $run -Filter 'ok_*.txt' | ForEach-Object { @(Get-Content $_.FullName).Count } | Measure-Object -Sum).Sum
        if ($CrashMode -eq 'backend') {
            $victim = Invoke-QaSql $db "select pid from pg_stat_activity where datname=current_database() and state='active' and pid<>pg_backend_pid() order by random() limit 1"
            $result.killed = "backend pid $victim (taskkill /F)"
        } else {
            $victim = (Get-Content (Join-Path $Data 'postmaster.pid') -TotalCount 1).Trim()
            $result.killed = "postmaster pid $victim + all children (taskkill /F)"
        }
        $result.crash_time_s = [int]$t.Elapsed.TotalSeconds
        if ($CrashMode -eq 'postmaster') {
            $kids = Get-CimInstance Win32_Process | Where-Object { $_.ParentProcessId -eq [int]$victim } | ForEach-Object { $_.ProcessId }
            & taskkill /F /PID ([int]$victim) | Out-Null
            foreach ($k in $kids) { cmd /c "taskkill /F /PID $k >nul 2>&1" }
        } else {
            & taskkill /F /PID ([int]$victim) | Out-Null
        }
        "CRASH injected: $($result.killed) at $($result.crash_time_s)s"
        # العمال يتوقفون بعد 5 أخطاء متتالية.
        foreach ($w in $Workers) { $procs[$w].WaitForExit(240000) | Out-Null }
        Set-Content (Join-Path $run 'stop') 'stop'
        $sampler.WaitForExit(30000) | Out-Null
        # إعادة التشغيل (الخلفية تُعيد نفسها تلقائياً بعد انهيار backend؛ الـpostmaster يحتاج تشغيلاً).
        $up = Wait-Pg 90   # crash recovery بعد قتل backend قد يطول (fsync=on)؛ المنفذ يُصغي أثناءها
        if (-not $up -and -not (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue)) {
            "server down; restarting with: $PgOptions"
            # بلا -w (قد يقتل الإلغاءُ شجرة الخادم): Start-Process منفصلة ثم حلقة فحص اتصال (Wait-Pg أدناه).
            Start-Process -FilePath (Join-Path $PgBin 'pg_ctl.exe') -WindowStyle Hidden `
                -ArgumentList @('-D', $Data, '-o', "`"$PgOptions`"", '-l', $PgLog, 'start', '-W') | Out-Null
        }
        $result.server_back_up = (Wait-Pg 180)
        $result.recovery_log_tail = @(Get-Content $PgLog -Tail 400 | Where-Object { $_ -match 'not properly shut down|automatic recovery|redo|crash of another|terminating|database system is ready|checkpoint' } | Select-Object -Last 12 | ForEach-Object { "$_" })   # نصوص عادية: سلاسل Get-Content تحمل PSPath/PSDrive فيتفجّر ConvertTo-Json في 5.1
    } else {
        $deadline = [Diagnostics.Stopwatch]::StartNew()
        foreach ($w in $Workers) {
            $left = [Math]::Max(1000, ($MaxRunSec * 1000) - $deadline.ElapsedMilliseconds)
            if (-not $procs[$w].WaitForExit($left)) { "worker $w exceeded MaxRunSec; killing"; & taskkill /PID $procs[$w].Id /T /F | Out-Null; $result."worker_${w}_timeout" = $true }
        }
        Set-Content (Join-Path $run 'stop') 'stop'
        $sampler.WaitForExit(60000) | Out-Null
    }
    $result.workers_elapsed_s = [int]$t.Elapsed.TotalSeconds

    $v = Start-Role 'verify' ''; $v.WaitForExit()
    $result.verify_exit = $v.ExitCode
    if (Test-Path (Join-Path $run 'verify.json')) { $result.verify = Get-Content (Join-Path $run 'verify.json') -Raw | ConvertFrom-Json }
    if (Test-Path (Join-Path $run 'locks.json')) { $result.locks = Get-Content (Join-Path $run 'locks.json') -Raw | ConvertFrom-Json }

    # ───── سلامة التخزين: amcheck + مجاميع التحقق (على القاعدة الاختبارية فقط) ─────
    try {
        Invoke-QaSql $db 'CREATE EXTENSION IF NOT EXISTS amcheck' | Out-Null
        $amLog = Join-Path $run 'pg_amcheck.log'
        & (Join-Path $PgBin 'pg_amcheck.exe') -h 127.0.0.1 -p 55432 -U picpos_test -d $db --heapallindexed *> $amLog
        $result.pg_amcheck_exit = $LASTEXITCODE
        $result.pg_amcheck_output_lines = @(Get-Content $amLog -ErrorAction SilentlyContinue).Count
        $result.pg_amcheck_head = @(Get-Content $amLog -TotalCount 8 -ErrorAction SilentlyContinue | ForEach-Object { "$_" })
        $result.checksum_failures = "" + (Invoke-QaSql $db "select coalesce(checksum_failures,0) from pg_stat_database where datname=current_database()")
        $result.tables_checked = "" + (Invoke-QaSql $db "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where c.relkind='r' and n.nspname='public'")
    } catch { $result.amcheck_error = "$_" }
    $result.pg_stat_database = Invoke-QaSql $db "select 'deadlocks='||deadlocks||' rollbacks='||xact_rollback||' commits='||xact_commit||' conflicts='||conflicts||' temp_files='||temp_files from pg_stat_database where datname=current_database()"
} finally {
    if ($created -and -not $KeepDb) { try { Invoke-QaSql 'picpos_qa' "DROP DATABASE $db WITH (FORCE)" | Out-Null } catch { "drop failed: $_" } }
    $result | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $run 'r2_result.json') -Encoding utf8
    $result | ConvertTo-Json -Depth 8
}
