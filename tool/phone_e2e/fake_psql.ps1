# psql process boundary fixture, never connects to any database.
$Arguments=$args
if ($env:PGOPTIONS -notmatch 'default_transaction_read_only=on') { throw 'Missing read-only guard' }
$joined=$Arguments -join ' '
if ($joined -notmatch '-h 127.0.0.1 -p 55432 -U picpos_test -d picpos_qa_phoneauto') { throw 'Unsafe psql connection' }
if ($Arguments -contains 'FAIL') { $global:LASTEXITCODE=2; Write-Output 'simulated query failure'; return }
$global:LASTEXITCODE=0
Write-Output '7'
