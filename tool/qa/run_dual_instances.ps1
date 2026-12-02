# L4 موسَّع (جولة 2): نسختان من «التطبيق» (عمليتا flutter_tester، كلٌّ منهما AppDatabase +
# المنسّق الحقيقي + PRAGMA الإنتاج) على ملف SQLite واحد، تكتبان فواتير 5..N سطراً بالتوازي
# لمدة -Seconds بعد حاجز بدء مشترك. بدون حارس النسخة الواحدة (الحارس في main() فقط).
# يُسجَّل لكل عملية: نجاح/فشل بالرمز (517/BUSY/...)، زمن الفاتورة، زمن قراءة الواجهة؛ ثم فحص
# نهائي: integrity_check كامل (+cipher_integrity_check) + ثوابت + أن كل فاتورة أُبلغ بنجاحها موجودة.
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 powershell -NoProfile -File tool\qa\run_dual_instances.ps1 -Seconds 150
[CmdletBinding()]
param(
    [int]$Seconds = 150,
    [int]$MaxLines = 200,
    [int]$Products = 600,
    [string]$Root = 'D:\qa\db_corruption',
    [string]$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
)
$ErrorActionPreference = 'Stop'
if (-not $Root.StartsWith('D:\qa\db_corruption', [StringComparison]::OrdinalIgnoreCase)) { throw 'Root must be under D:\qa\db_corruption' }
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$run = Join-Path $Root "${ts}_DUAL"
New-Item -ItemType Directory -Force $run | Out-Null
$flutter = (Get-Command flutter).Source
$env:QA_DB_FILE = Join-Path $run 'app.db'; $env:QA_OUT_DIR = $run
$env:QA_W_MIN = '5'; $env:QA_W_MAX = "$MaxLines"; $env:QA_PRODUCTS = "$Products"; $env:QA_DUAL_SECONDS = "$Seconds"
Remove-Item Env:\QA_COMMIT_MARKER -ErrorAction SilentlyContinue
"DUAL run dir: $run ; encrypted=$([bool]$env:QA_SQLCIPHER_KEY)"
function Start-W([string]$mode, [int]$iter) {
    $env:QA_MODE = $mode; $env:QA_ITER = "$iter"
    return Start-Process -FilePath $flutter -WorkingDirectory $ProjectRoot -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $run "proc_$iter.out.log") -RedirectStandardError (Join-Path $run "proc_$iter.err.log") `
        -ArgumentList @('test', 'tool/qa/bulk_writer.dart', '--no-pub', '-r', 'expanded')
}
$p = Start-W 'init' 0; $p.WaitForExit()
if (-not (Test-Path (Join-Path $run 'check_0.json'))) { throw "init failed; see proc_0.*.log" }
$a = Start-W 'dual' 1; $b = Start-W 'dual' 2
$sw = [Diagnostics.Stopwatch]::StartNew()
while (-not ((Test-Path (Join-Path $run 'ready_1')) -and (Test-Path (Join-Path $run 'ready_2')))) {
    if ($a.HasExited -or $b.HasExited -or $sw.Elapsed.TotalMinutes -gt 10) { throw 'a dual writer died before the barrier; see proc_*.log' }
    Start-Sleep -Milliseconds 100
}
Set-Content (Join-Path $run 'go') 'go'
$a.WaitForExit(); $b.WaitForExit()
"writers exited A=$($a.ExitCode) B=$($b.ExitCode)"
$v = Start-W 'verify' 3; $v.WaitForExit()
$d = @(1, 2 | ForEach-Object { $f = Join-Path $run "dual_$_.json"; if (Test-Path $f) { Get-Content $f -Raw | ConvertFrom-Json } })
$c = Get-Content (Join-Path $run 'check_3.json') -Raw | ConvertFrom-Json
$out = [ordered]@{ run_dir = $run; seconds = $Seconds; writers = $d; final_integrity = $c.integrity_check; final_violations = @($c.violations); reported_but_missing = @($c.reported_but_missing); counts = $c.counts; encryption = $c.encryption }
$out | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $run 'dual_summary.json') -Encoding utf8
$out | ConvertTo-Json -Depth 8
