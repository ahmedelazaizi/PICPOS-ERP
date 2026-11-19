param([ValidateSet('mobile_pos','mobile_warehouse','mobile')][string[]]$Packages=@('mobile_pos','mobile_warehouse','mobile'),
  [string]$RunDir=('D:\qa\logs\phoneauto_checks_' + (Get-Date -Format yyyyMMdd_HHmmss)))
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. "$PSScriptRoot\flutter_command.ps1"
New-Item -ItemType Directory -Force $RunDir | Out-Null
$checks=[Collections.Generic.List[object]]::new()
$tests=@{mobile_pos='cashier';mobile_warehouse='warehouse';mobile='van'}
foreach ($package in $Packages) {
  Push-Location (Join-Path $root $package)
  try {
    $pubExit=Invoke-SerializedFlutterCommand -Arguments @('flutter','pub','get') -LogPath (Join-Path $RunDir "$package-pub.log")
    $checks.Add([pscustomobject]@{package=$package;check='pub';exitCode=$pubExit})
    if ($pubExit -ne 0) { continue }
    $analyzeExit=Invoke-SerializedFlutterCommand -Arguments @('flutter','analyze','--no-pub') -LogPath (Join-Path $RunDir "$package-analyze.log")
    $checks.Add([pscustomobject]@{package=$package;check='analyze';exitCode=$analyzeExit})
    $env:PHONE_AUTO_HOST_OUTPUT=Join-Path $RunDir "$package-shots"
    $testExit=Invoke-SerializedFlutterCommand -Arguments @('flutter','test',"../tool/phone_e2e/host_$($tests[$package])_test.dart",
      '--no-pub','--reporter','expanded') -LogPath (Join-Path $RunDir "$package-test.log")
    $checks.Add([pscustomobject]@{package=$package;check='widget';exitCode=$testExit})
  } finally { Pop-Location; Remove-Item Env:PHONE_AUTO_HOST_OUTPUT -ErrorAction SilentlyContinue }
}
Push-Location $root
try {
  $hostAnalyzeExit=Invoke-SerializedFlutterCommand -Arguments @('flutter','analyze','--no-pub',
    'tool/phone_e2e/serve_phoneauto_test.dart') -LogPath (Join-Path $RunDir 'qa-host-analyze.log')
  $checks.Add([pscustomobject]@{package='root';check='qa-host-analyze';exitCode=$hostAnalyzeExit})
} finally { Pop-Location }
$checks | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $RunDir 'checks.json')
$checks | Format-Table -AutoSize
if (@($checks | Where-Object exitCode -ne 0).Count) { exit 1 }
