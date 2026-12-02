# run_full_gate.ps1 - the official full-suite gate (flutter test test) in the CORRECT environment, always:
#   * real SQLCipher engine via tool\qa\with_sqlcipher.ps1 (so test/tool/bookings_inventory_test.dart RUNS, never skips),
#   * the global Flutter lock via D:\qa\tools\flutter_serial.ps1 (taken HERE - the caller must NOT wrap this script),
#   * TEST_DB_* pointing at the QA PG on 127.0.0.1:55432 (never 5432/5433),
#   * --timeout=3m -r compact, log under D:\qa\logs\ + a sibling .exit file (the script's exit code).
#
# EXACT USAGE (from D:\PICPOS-ERP; do not wrap in flutter_serial.ps1):
#   powershell -NoProfile -File tool\qa\run_full_gate.ps1
#
# ONE gate: the whole project is PicPos (owner decision 2026-12-02), so Brand.id defaults to 'picpos' (lib/core/config/brand.dart)
# and NO --dart-define=APP_BRAND is passed: the gate exercises the real default. There is no -Brand switch and no default-brand tag.
# See .agents\qa\full_gate_howto.md.
#
# Optional: -Target <path> narrows what is run (default: test = the whole suite), e.g. to smoke-test the gate itself:
#   powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target test/tool/bookings_inventory_test.dart
# Log : D:\qa\logs\full_gate_picpos_<yyyyMMdd_HHmmss>.log   Exit: same name with .exit (0 = all green)
# Phone-round tooling lives in tool\phone_e2e\ (not collected by `flutter test test`).
param(
    [string]$Target = 'test'
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $root

$env:TEST_DB_HOST = '127.0.0.1'
$env:TEST_DB_PORT = '55432'
$env:TEST_DB_USER = 'picpos_test'
$env:TEST_DB_PASSWORD = 'picpos_test_only'
$env:TEST_DB_NAME = 'picpos_qa_s5'

$logDir = 'D:\qa\logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$log = Join-Path $logDir "full_gate_picpos_$stamp.log"
$exitFile = [IO.Path]::ChangeExtension($log, '.exit')

$flutterArgs = @('flutter', 'test', $Target, '--no-pub', '--timeout=3m', '-r', 'compact')

Write-Host "[gate] target=$Target log=$log"
$code = 1
try {
    & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File (Join-Path $root 'tool\qa\with_sqlcipher.ps1') @flutterArgs 2>&1 |
        Tee-Object -FilePath $log
    $code = $LASTEXITCODE
}
finally {
    Set-Content -Path $exitFile -Value $code -Encoding ascii
    Write-Host "[gate] exit=$code (written to $exitFile)"
}
exit $code
