param([Parameter(Mandatory)][string]$DataDir,
  [Parameter(Mandatory)][string]$LogPath, [ValidateSet('pos','warehouse','van')][string]$Kind='pos',
  [switch]$Resume)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$env:PHONE_HOST='1'
$env:PHONE_KIND=$Kind
$env:PHONE_AUTO_RESUME=$(if ($Resume) { '1' } else { '0' })
$qaDb=$(if ($env:PHONE_QA_DB) { $env:PHONE_QA_DB } else { 'picpos_qa_phoneauto' })
if ($qaDb -cnotmatch '^picpos_qa_[a-z0-9_]+$') { throw 'Only picpos_qa_* databases are allowed' }
$env:PHONE_QA_DB=$qaDb
$env:PG_TEST_DSN="postgres://picpos_test:picpos_test_only@127.0.0.1:55432/$qaDb"
$env:PICPOS_DATA_DIR=$DataDir
Set-Location $root
# The host holds the global lock only while it builds; the lock is released as
# soon as the readiness JSON exists so `flutter test -d <device>` can build.
$release="$PSScriptRoot\serve_host_release_lock.ps1"
if ($Kind -eq 'van') {
  & $release -ReadyFile (Join-Path $DataDir 'cloud.json') -LogPath $LogPath -Exe dart -ArgumentList @(
    '--packages=server/.dart_tool/package_config.json','tool/phone_e2e/cloud_host.dart')
} else {
  & $release -ReadyFile (Join-Path $DataDir 'host.json') -LogPath $LogPath -Exe flutter -ArgumentList @(
    'test','tool/phone_e2e/serve_phoneauto_test.dart','--no-pub','--concurrency=1','--reporter','expanded')
}
exit $LASTEXITCODE
