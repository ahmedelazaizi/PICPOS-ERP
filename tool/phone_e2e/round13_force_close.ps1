# DEFECT-086 retest, desktop side: force-close the cashier's open shift on the
# round-13 LAN DB as `manager` through the production DAO (what the desktop
# manager does). Host-side only; no adb. Needs the flutter lock (queues behind
# other flutter commands). The LAN host may stay running.
param([double]$ActualCash = 0)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$env:PHONE13_FORCE_CLOSE = '1'
$env:PHONE13_FORCE_CASH = "$ActualCash"
$env:PG_TEST_DSN = 'postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_phone13'
Set-Location $root
& D:\qa\tools\flutter_serial.ps1 flutter test tool/phone_e2e/round13_force_close_test.dart --no-pub --reporter expanded
exit $LASTEXITCODE
