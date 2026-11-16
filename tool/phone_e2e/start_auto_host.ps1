param([Parameter(Mandatory)][string]$DataDir,
  [Parameter(Mandatory)][string]$LogPath, [ValidateSet('pos','warehouse','van')][string]$Kind='pos',
  [switch]$Resume)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$env:PHONE_HOST='1'
$env:PHONE_KIND=$Kind
$env:PHONE_AUTO_RESUME=$(if ($Resume) { '1' } else { '0' })
$env:PG_TEST_DSN='postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_phoneauto'
$env:PICPOS_DATA_DIR=$DataDir
Set-Location $root
. "$PSScriptRoot\flutter_command.ps1"
if ($Kind -eq 'van') {
  $hostExit=Invoke-SerializedFlutterCommand -Arguments @('dart','--packages=server/.dart_tool/package_config.json',
    'tool/phone_e2e/cloud_host.dart') -LogPath $LogPath
} else {
  $hostExit=Invoke-SerializedFlutterCommand -Arguments @('flutter','test','test/phone_e2e/serve_phoneauto_test.dart',
    '--no-pub','--concurrency=1','--reporter','expanded') -LogPath $LogPath
}
exit $hostExit
