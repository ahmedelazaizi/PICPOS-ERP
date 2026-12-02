# D4 (round 2, قسم ي) — دورات انهيار متتالية على PostgreSQL الاختباري (127.0.0.1:55432 فقط).
# كل دورة = تشغيل run_pg_bulk_r2.ps1 مرة بـ-CrashMode (يبدّل backend/postmaster) ثم يلخّص النتيجة
# في سطر jsonl. يحتاج -PgOptions مطابقة لما يعمل به الخادم الآن (fsync=on…).
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-ERP\tool\qa\run_pg_crash_loop_r2.ps1 -ProjectRoot D:\PICPOS-ERP -Cycles 3 -StartCycle 1
[CmdletBinding()]
param(
    [int]$Cycles = 3,
    [int]$StartCycle = 1,
    [string]$ProjectRoot = 'D:\PICPOS-ERP',
    [string]$Workers = 'A,B,C,D',
    [int]$Invoices = 400,
    [int]$CrashAfterSec = 40,
    [string]$PgOptions = '-p 55432 -c listen_addresses=127.0.0.1 -c max_connections=200 -c fsync=on -c full_page_writes=on',
    [string]$Summary = 'D:\qa\logs\r3_d4_crash_summary.jsonl'
)
$ErrorActionPreference = 'Stop'
$script = Join-Path $ProjectRoot 'tool\qa\run_pg_bulk_r2.ps1'
for ($i = $StartCycle; $i -lt $StartCycle + $Cycles; $i++) {
    $mode = if ($i % 2 -eq 1) { 'backend' } else { 'postmaster' }
    # لا تبدأ دورة والخادم ما زال في recovery (المنفذ يُصغي لكن psql يرفض).
    $env:PGPASSWORD = 'picpos_test_only'
    $ready = $false
    for ($w = 0; $w -lt 240 -and -not $ready; $w++) {
        $ErrorActionPreference = 'Continue'
        $o = & 'C:\Program Files\PostgreSQL\18\bin\psql.exe' -X -h 127.0.0.1 -p 55432 -U picpos_test -d picpos_qa -At -c 'select 1' 2>&1
        $ErrorActionPreference = 'Stop'
        if ($LASTEXITCODE -eq 0 -and "$o".Trim() -eq '1') { $ready = $true } else { Start-Sleep -Milliseconds 500 }
    }
    "===== cycle $i mode=$mode ready=$ready $(Get-Date -Format o) ====="
    # -Workers كنص واحد 'A,B,C,D' (مع -File تُفكَّك المصفوفة إلى وسائط موضعية فتفشل)؛ السكربت الابن يفكّكه.
    $ErrorActionPreference = 'Continue'   # stderr للابن (5.1) لا يجب أن يرمي استثناء
    $raw = & powershell -NoProfile -File $script -ProjectRoot $ProjectRoot -Workers $Workers -Invoices $Invoices `
        -MinLines 3 -MaxLines 8 -CrashMode $mode -CrashAfterSec $CrashAfterSec -PgOptions $PgOptions 2>&1
    $ErrorActionPreference = 'Stop'
    $txt = ($raw | Out-String)
    $dirLine = $txt -split "`n" | Where-Object { $_ -match 'R2 PG run dir:' } | Select-Object -First 1
    $dir = if ($dirLine -match 'run dir: (\S+)') { $Matches[1] } else { $null }
    $row = [ordered]@{ cycle = $i; mode = $mode; run_dir = $dir; script_exit = $LASTEXITCODE }
    if ($dir -and (Test-Path (Join-Path $dir 'r2_result.json'))) {
        $r = Get-Content (Join-Path $dir 'r2_result.json') -Raw | ConvertFrom-Json
        $row.pg_settings = $r.pg_settings -join ' '
        $row.killed = $r.killed
        $row.crash_time_s = $r.crash_time_s
        $row.active_backends_at_crash = $r.active_backends_at_crash
        $row.invoices_acked_before_crash = $r.invoices_acked_before_crash
        $row.server_back_up = $r.server_back_up
        $row.recovery_log_tail = $r.recovery_log_tail
        $row.verify_exit = $r.verify_exit
        if ($r.verify) {
            $row.violations = $r.verify.violations
            $row.counts = $r.verify.counts
        }
        $row.pg_amcheck_exit = $r.pg_amcheck_exit
        $row.pg_amcheck_output_lines = $r.pg_amcheck_output_lines
        $row.pg_amcheck_head = $r.pg_amcheck_head
        $row.checksum_failures = $r.checksum_failures
        $row.amcheck_error = $r.amcheck_error
    } else { $row.error = 'no r2_result.json'; $row.output_tail = ($txt -split "`n" | Select-Object -Last 15) -join "`n" }
    ($row | ConvertTo-Json -Depth 8 -Compress) | Add-Content $Summary -Encoding utf8
    "cycle $i done: exit=$($row.script_exit) violations=$($row.violations -join ';') amcheck=$($row.pg_amcheck_exit) back_up=$($row.server_back_up)"
}
