# Runs one http_e2e test file through the global serial lock; writes D:\qa\logs\http_<name>.log
param([Parameter(Mandatory)][string]$Name, [string]$Dsn = 'postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_http')
$env:PG_TEST_DSN = $Dsn
Set-Location (Resolve-Path (Join-Path $PSScriptRoot '..\..'))
$log = "D:\qa\logs\http_$Name.log"
& D:\qa\tools\flutter_serial.ps1 flutter test "test/http_e2e/$Name" --no-pub --tags needs_postgres --run-skipped -r expanded *> $log
"EXIT=$LASTEXITCODE" | Add-Content $log
