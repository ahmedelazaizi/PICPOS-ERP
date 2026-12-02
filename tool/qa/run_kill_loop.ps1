# L3 — قتل عملية الكتابة أثناء فواتير كبيرة ثم فحص القاعدة (قياس لا إصلاح).
#
# الاستعمال (أوامر flutter عبر القفل التسلسلي؛ هذا السكربت نفسه يُشغَّل تحته
# فيمسك القفل طوال الحلقة، ويستدعي flutter داخله مباشرةً):
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_kill_loop.ps1 -Kills 100
#   (SQLCipher الحقيقي: ... powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 powershell -NoProfile -File tool\qa\run_kill_loop.ps1 ...)
#
# لماذا flutter test لا dart run: AppDatabase يستورد dart:ui (انظر ترويسة bulk_writer.dart).
# كل جولة = عملية flutter_tester جديدة تفتح القاعدة (تعافي WAL) وتفحصها (integrity_check كامل
# + ثوابت [+ cipher_integrity_check عند التشفير]) ثم تكتب فواتير 100..800 سطر في حلقة.
#
# الجولة 2 — أوضاع القتل (-KillMode):
#   random : بعد زمن عشوائي من لحظة ready (السلوك الأصلي).
#   commit : يُنتظر أول COMMIT جديد (QA_COMMIT_MARKER يُلحَق به سطر من commitFilter داخل SQLite
#            قبل كتابة إطارات COMMIT) ثم يُقتل بعد 0..-JitterMs من الملّي ثانية ⇒ داخل نافذة COMMIT.
#   ckpt   : بعد أول COMMIT جديد ينتظر 15..120ms (فترة الـcheckpoint التلقائي عند 500 صفحة
#            الذي يلي الـCOMMIT في الاتصال نفسه) ثم يُقتل.
#   mixed  : اختيار عشوائي بين الثلاثة لكل جولة.
# القتل: Stop-Process -Id <pid flutter_tester الحقيقي من ملف ready_N> -Force ثم taskkill للشجرة.
# -PowerLoss: بعد كل قتل تُنسخ app.db + app.db-wal إلى pl\p_<i>.db مع **بتر WAL عند بايت
#   عشوائي** (محاكاة انقطاع كهرباء لم تُزامَن ذيله)، وتفحصها الجولة التالية (power_<n>.json).
# -RunDir/-StartIter: متابعة تشغيل سابق على القاعدة نفسها (للتقسيم تحت 15 دقيقة).
# الملفات تحت <Root>\<ts>\ فقط. لا commit، لا يمس lib/.
[CmdletBinding()]
param(
    [int]$Kills = 100,
    [int]$MinMs = 300,
    [int]$MaxMs = 8000,
    [int]$MinLines = 100,
    [int]$MaxLines = 800,
    [int]$Products = 800,
    [int]$Seed = 20261117,
    [string]$Root = 'D:\qa\db_corruption',
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [int]$ReadyTimeoutSec = 900,
    [ValidateSet('random', 'commit', 'ckpt', 'backup', 'mixed')][string]$KillMode = 'random',
    [switch]$Backup,
    [switch]$KeepSnapshots,
    [int]$BackupJitterMs = 1500,
    [int]$PadMb = 0,
    [int]$JitterMs = 8,
    [switch]$PowerLoss,
    [string]$RunDir = '',
    [int]$StartIter = 1,
    [switch]$NoFinalVerify
)
$ErrorActionPreference = 'Stop'
if (-not $Root.StartsWith('D:\qa\db_corruption', [StringComparison]::OrdinalIgnoreCase)) {
    throw "Root must be under D:\qa\db_corruption (got $Root)"
}
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$run = if ($RunDir) { $RunDir } else { Join-Path $Root "${ts}_L3" }
if (-not $run.StartsWith('D:\qa\db_corruption', [StringComparison]::OrdinalIgnoreCase)) { throw "RunDir must be under D:\qa\db_corruption" }
New-Item -ItemType Directory -Force $run | Out-Null
$db = Join-Path $run ($(if ($Backup) { 'uralcash_unified.db' } else { 'app.db' }))
$marker = Join-Path $run 'commit_marker.log'
$flutter = (Get-Command flutter).Source
$rnd = [Random]::new($Seed + $StartIter)
$env:QA_DB_FILE = $db; $env:QA_OUT_DIR = $run
$env:QA_PAD_MB = "$PadMb"
if ($Backup) { $env:QA_BACKUP = '1' } else { Remove-Item Env:\QA_BACKUP -ErrorAction SilentlyContinue }
$env:QA_W_MIN = "$MinLines"; $env:QA_W_MAX = "$MaxLines"; $env:QA_PRODUCTS = "$Products"
if ($KillMode -notin @('random','backup') -or $KillMode -eq 'mixed') { $env:QA_COMMIT_MARKER = $marker } else { Remove-Item Env:\QA_COMMIT_MARKER -ErrorAction SilentlyContinue }
$enc = if ($env:QA_SQLCIPHER_KEY) { 'SQLCipher key set' } else { 'plain sqlite3 - NO SQLCipher' }
"L3 run dir: $run  ($enc) mode=$KillMode powerloss=$($PowerLoss.IsPresent) iters=$StartIter..$($StartIter + $Kills - 1)"

function Start-Writer([string]$mode, [int]$iter) {
    $env:QA_MODE = $mode; $env:QA_ITER = "$iter"
    $o = Join-Path $run "proc_$iter.out.log"; $e = Join-Path $run "proc_$iter.err.log"
    return Start-Process -FilePath $flutter -WorkingDirectory $ProjectRoot -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $o -RedirectStandardError $e `
        -ArgumentList @('test', 'tool/qa/bulk_writer.dart', '--no-pub', '-r', 'expanded')
}
function Marker-Len { try { $fs = [IO.File]::Open($marker, 'Open', 'Read', 'ReadWrite,Delete'); try { return $fs.Length } finally { $fs.Dispose() } } catch { return 0 } }
function Sz([string]$f) { try { $fs = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite,Delete'); try { return $fs.Length } finally { $fs.Dispose() } } catch { return -1 } }

if (-not (Test-Path (Join-Path $run 'check_0.json'))) {
    $p = Start-Writer 'init' 0
    $p.WaitForExit()
    if (-not (Test-Path (Join-Path $run 'check_0.json'))) { throw "init run produced no check_0.json (exit $($p.ExitCode)); see proc_0.*.log" }
}

$killLogFile = Join-Path $run 'kill_log.jsonl'
$modes = if ($Backup) { @('random', 'commit', 'ckpt', 'backup') } else { @('random', 'commit', 'ckpt') }
$last = $StartIter + $Kills - 1
$bkActive = Join-Path $run 'bk_active'
for ($i = $StartIter; $i -le $last; $i++) {
    $m = if ($KillMode -eq 'mixed') { $modes[$rnd.Next(0, $modes.Count)] } else { $KillMode }
    Remove-Item $bkActive -Force -ErrorAction SilentlyContinue
    $p = Start-Writer 'write' $i
    $ready = Join-Path $run "ready_$i"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Test-Path $ready) -and -not $p.HasExited -and $sw.Elapsed.TotalSeconds -lt $ReadyTimeoutSec) {
        Start-Sleep -Milliseconds 100
    }
    $rec = [ordered]@{ iter = $i; mode = $m }
    if (-not (Test-Path $ready)) {
        $rec.note = "never ready (exited=$($p.HasExited))"
        if (-not $p.HasExited) { cmd /c "taskkill /PID $($p.Id) /T /F >nul 2>&1" | Out-Null }
        ($rec | ConvertTo-Json -Compress) | Add-Content $killLogFile
        continue
    }
    $wpid = 0
    try { $wpid = [int](Get-Content $ready -Raw).Trim() } catch { $wpid = 0 }
    $mline0 = if (Test-Path $marker) { @(Get-Content $marker).Count } else { 0 }
    $delay = $rnd.Next($MinMs, $MaxMs + 1)
    $trigger = 'timer'
    if ($m -eq 'random') {
        Start-Sleep -Milliseconds $delay
    } elseif ($m -eq 'backup') {
        # ينتظر بدء نسخة احتياطية (bk_active) ثم يقتل بعد 0..-BackupJitterMs ms ⇒ غالبًا أثناء VACUUM INTO/الفحص.
        $w = [Diagnostics.Stopwatch]::StartNew()
        while (-not (Test-Path $bkActive) -and $w.Elapsed.TotalSeconds -lt 90 -and -not $p.HasExited) { [Threading.Thread]::Sleep(1) }
        $trigger = 'backup-active'
        $delay = $rnd.Next(0, $BackupJitterMs + 1)
        if ($delay -gt 0) { [Threading.Thread]::Sleep($delay) }
    } else {
        # حدٌّ أدنى عشوائي ثم انتظار COMMIT جديد.
        Start-Sleep -Milliseconds $rnd.Next(0, 3000)
        $base = Marker-Len
        $w = [Diagnostics.Stopwatch]::StartNew()
        while ((Marker-Len) -le $base -and $w.Elapsed.TotalSeconds -lt 60 -and -not $p.HasExited) { [Threading.Thread]::Sleep(1) }
        $trigger = 'commit-marker'
        if ($m -eq 'commit') { $j = $rnd.Next(0, $JitterMs + 1) } else { $j = $rnd.Next(15, 121) }
        $delay = $j
        if ($j -gt 0) { [Threading.Thread]::Sleep($j) }
    }
    $already = $p.HasExited
    $inBackup = Test-Path $bkActive
    $walSz = Sz "$db-wal"; $dbSz = Sz $db
    if (-not $already) {
        if ($wpid -gt 0) { Stop-Process -Id $wpid -Force -ErrorAction SilentlyContinue }
        cmd /c "taskkill /PID $($p.Id) /T /F >nul 2>&1" | Out-Null
    }
    $p.WaitForExit(30000) | Out-Null
    $m1 = Marker-Len
    # حالة النافذة: COMMIT بدأ (سطر في marker) لكن لم يُسجَّل END بعد ⇒ القتل داخل COMMIT/الـcheckpoint.
    $prog = @(Get-Content (Join-Path $run 'progress.log') -ErrorAction SilentlyContinue | Where-Object { $_ -like "*iter=$i *" })
    $ends = @($prog | Where-Object { $_ -like 'END*' }).Count
    $begins = @($prog | Where-Object { $_ -like 'BEGIN*' }).Count
    $mlines = if (Test-Path $marker) { @(Get-Content $marker).Count } else { 0 }
    $commitsThisIter = $mlines - $mline0
    $rec.delay_ms = $delay; $rec.trigger = $trigger; $rec.pid = $wpid
    $rec.killed_in_backup_window = ($Backup.IsPresent -and $inBackup)
    $rec.backup_begins = @($prog | Where-Object { $_ -like 'BKBEGIN*' }).Count
    $rec.backup_ends = @($prog | Where-Object { $_ -like 'BKEND*ok=True*' }).Count
    $rec.backup_rejected = @($prog | Where-Object { $_ -like 'BKEND*ok=False*' }).Count
    $rec.exited_before_kill = $already; $rec.wal_bytes = $walSz; $rec.db_bytes = $dbSz
    $rec.begins = $begins; $rec.ends = $ends; $rec.killed_mid_txn = ($begins -gt $ends)
    # COMMIT بدأ (hook) في هذه الجولة أكثر من عدد END ⇒ القتل داخل COMMIT/الـcheckpoint التلقائي التالي.
    $rec.commit_hooks = $commitsThisIter
    $rec.killed_in_commit_window = ($m -ne 'random' -and $commitsThisIter -gt $ends)
    # ضمان عدم بقاء flutter_tester يمسك الملف قبل الجولة التالية.
    Start-Sleep -Milliseconds 500
    if ($KeepSnapshots -and -not $already) {
        # نسخة طبق الأصل (db + -wal) فور القتل قبل أن تفتحها الجولة التالية: لتشخيص أي فحص سيئ لاحقاً.
        $sn = Join-Path $run 'snap'; New-Item -ItemType Directory -Force $sn | Out-Null
        $sd = Join-Path $sn ("s_{0:D4}.db" -f $i)
        Copy-Item $db $sd -Force
        if (Test-Path "$db-wal") { Copy-Item "$db-wal" "$sd-wal" -Force }
        # نحتفظ بآخر 25 لقطة فقط (كل واحدة ~130MB).
        Get-ChildItem $sn -Filter 's_*.db' | Sort-Object Name -Descending | Select-Object -Skip 25 | ForEach-Object { Remove-Item $_.FullName -Force; Remove-Item "$($_.FullName)-wal" -Force -ErrorAction SilentlyContinue }
    }
    if ($PowerLoss -and -not $already) {
        $pl = Join-Path $run 'pl'; New-Item -ItemType Directory -Force $pl | Out-Null
        $dst = Join-Path $pl ("p_{0:D4}.db" -f $i)
        Copy-Item $db $dst -Force
        if (Test-Path "$db-wal") {
            Copy-Item "$db-wal" "$dst-wal" -Force
            $len = (Get-Item "$dst-wal").Length
            if ($len -gt 0) {
                $cut = [int64]($rnd.NextDouble() * $len)
                $fs = [IO.File]::Open("$dst-wal", 'Open', 'ReadWrite'); try { $fs.SetLength($cut) } finally { $fs.Dispose() }
                $rec.powerloss_wal_cut = "$cut/$len"
            }
        }
    }
    ($rec | ConvertTo-Json -Compress) | Add-Content $killLogFile
    "[{0}/{1}] mode={2} killed (delay {3} ms, wal={4}, killed_mid_txn={5})" -f $i, $last, $m, $delay, $walSz, $rec.killed_mid_txn
}

# جولة نهائية: فحص فقط (تفحص أيضاً نسخ pl\ المتبقية).
if (-not $NoFinalVerify) {
    $p = Start-Writer 'verify' ($last + 1)
    $p.WaitForExit()
}

# ───── التلخيص ─────
$checks = @(Get-ChildItem $run -Filter 'check_*.json' | ForEach-Object { Get-Content $_.FullName -Raw | ConvertFrom-Json })
$bad = @($checks | Where-Object { $_.integrity_check -ne 'ok' -or $_.foreign_key_violations -ne 0 -or @($_.violations).Count -gt 0 -or @($_.reported_but_missing).Count -gt 0 })
$lastc = $checks | Sort-Object iter | Select-Object -Last 1
$ok = @(Get-Content (Join-Path $run 'ok.log') -ErrorAction SilentlyContinue).Count
$prog = @(Get-Content (Join-Path $run 'progress.log') -ErrorAction SilentlyContinue)
$begins = @($prog | Where-Object { $_ -like 'BEGIN*' }).Count
$ends = @($prog | Where-Object { $_ -like 'END*' }).Count
$klog = @(Get-Content $killLogFile -ErrorAction SilentlyContinue | ForEach-Object { $_ | ConvertFrom-Json })
$pw = @(Get-ChildItem $run -Filter 'power_*.json' -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_.FullName -Raw | ConvertFrom-Json } | ForEach-Object { $_ })
$pwBad = @($pw | Where-Object { $_.open_error -or $_.integrity_check -ne 'ok' -or @($_.violations).Count -gt 0 })
$bkc = @(Get-ChildItem $run -Filter 'bkcheck_*.json' -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_.FullName -Raw | ConvertFrom-Json })
$bkRows = @($bkc | ForEach-Object { $_.backups } | ForEach-Object { $_ })
$bkBad = @($bkRows | Where-Object { $_.verify -or $_.open_error -or @($_.violations).Count -gt 0 })
$summary = [ordered]@{
    backup_mode = $Backup.IsPresent
    backup_kills_in_window = @($klog | Where-Object { $_.killed_in_backup_window }).Count
    backup_files_independently_checked = $bkRows.Count; backup_files_bad = $bkBad.Count
    backup_bad_detail = @($bkBad | Select-Object -First 5)
    backup_partials_seen_max = ($bkc | Measure-Object partials_present -Maximum).Maximum
    backup_rejected_total = ($klog | Measure-Object backup_rejected -Sum).Sum
    run_dir = $run; encryption = $enc; kill_mode = $KillMode
    kills_requested = $Kills
    kills_effective = @($klog | Where-Object { $_.delay_ms -ne $null -and -not $_.exited_before_kill }).Count
    kills_by_mode = @($klog | Group-Object mode | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ','
    kills_mid_txn = @($klog | Where-Object { $_.killed_mid_txn }).Count
    kills_in_commit_window = @($klog | Where-Object { $_.killed_in_commit_window }).Count
    checks_done = $checks.Count; checks_bad = $bad.Count
    bad_iters = @($bad | ForEach-Object { $_.iter })
    invoices_reported_ok = $ok; begins = $begins; ends = $ends
    killed_mid_transaction_estimate = $begins - $ends
    final_integrity = $lastc.integrity_check; final_violations = @($lastc.violations)
    final_counts = $lastc.counts
    max_wal_bytes_at_open = ($checks | Measure-Object wal_bytes_at_open_after_recovery -Maximum).Maximum
    powerloss_copies_checked = $pw.Count; powerloss_bad = $pwBad.Count
    powerloss_bad_detail = @($pwBad | Select-Object -First 5)
}
$summary | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $run 'kill_loop_summary.json') -Encoding utf8
$summary.GetEnumerator() | ForEach-Object { "{0} = {1}" -f $_.Key, ($_.Value | ConvertTo-Json -Compress -Depth 4) }
if ($bad.Count -gt 0 -or $pwBad.Count -gt 0 -or $bkBad.Count -gt 0) { "WARNING bad iterations: " + (($bad | ForEach-Object { $_.iter }) -join ',') ; exit 1 }
exit 0
