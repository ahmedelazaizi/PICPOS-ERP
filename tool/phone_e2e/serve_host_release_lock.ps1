# Runs a long-lived QA host (flutter test / dart) under the GLOBAL serial lock
# only while it BUILDS: the lock is released as soon as the readiness JSON
# appears, so the device-side `flutter test -d <serial>` can build while the host
# keeps serving. The host keeps running until its stop file / exit.
param([Parameter(Mandatory)][string]$ReadyFile,
  [Parameter(Mandatory)][string]$LogPath,
  [Parameter(Mandatory)][string]$Exe,
  [Parameter(Mandatory)][string[]]$ArgumentList,
  [int]$ReadyTimeoutSeconds=1500)
$ErrorActionPreference='Stop'
$mutex=New-Object System.Threading.Mutex($false,'Global\PicposFlutterSerial')
$held=$false
try {
  try { $held=$mutex.WaitOne([TimeSpan]::FromHours(5)) } catch [System.Threading.AbandonedMutexException] { $held=$true }
  if (!$held) { Write-Host '[serial] timed out waiting for the flutter lock'; exit 3 }
  $command=(Get-Command $Exe -ErrorAction Stop | Select-Object -First 1).Source
  $err="$LogPath.err"
  $process=Start-Process -FilePath $command -ArgumentList $ArgumentList -PassThru -NoNewWindow `
    -RedirectStandardOutput $LogPath -RedirectStandardError $err
  $deadline=(Get-Date).AddSeconds($ReadyTimeoutSeconds)
  while (!(Test-Path $ReadyFile) -and !$process.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
  if ($held) { try { $mutex.ReleaseMutex() } catch {}; $held=$false }  # host now serves WITHOUT the lock
  if (!(Test-Path $ReadyFile) -and !$process.HasExited) { try { $process.Kill($true) } catch {}; Write-Host 'ready timeout'; exit 4 }
  $process.WaitForExit()
  exit $process.ExitCode
} finally { if ($held) { try { $mutex.ReleaseMutex() } catch {} } }
