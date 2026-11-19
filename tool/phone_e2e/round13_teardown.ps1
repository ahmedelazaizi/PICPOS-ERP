# Round 13 (HONOR) teardown. Run ONLY when the round is over / the owner asks.
# Stops the QA hosts (stop files, then the recorded pids as a fallback), removes
# adb reverse, restores font_scale=0.85, rotation 0/0, locale en-EG and
# stay_on_while_plugged_in=0. It does NOT stop PostgreSQL and drops no database.
param([string]$Serial = 'A3SQUT5530001476', [int]$StopWaitSeconds = 90, [switch]$SkipPhone)
$ErrorActionPreference = 'Continue'
$adb = 'D:\dev-cache\android-sdk\platform-tools\adb.exe'
$lanDir = 'D:\qa\phone-tmp\round13_lan'
$adminDir = 'D:\qa\phone-tmp\round13_admin_real'
$state = 'D:\qa\phone_round13\round13_state.json'

# 1) Hosts: cooperative stop first.
Set-Content "$lanDir\stop" 'stop' -Encoding ascii
Set-Content "$adminDir\stop" 'stop' -Encoding ascii
Set-Content "$adminDir\cloud-stop" 'stop' -Encoding ascii
$pidMap = $null
if (Test-Path $state) { $pidMap = (Get-Content -Raw $state | ConvertFrom-Json).pids }
if ($pidMap) {
  $end = (Get-Date).AddSeconds($StopWaitSeconds)
  foreach ($prop in $pidMap.PSObject.Properties) {
    $p = Get-Process -Id $prop.Value -ErrorAction SilentlyContinue
    if ($p) {
      $left = [int][math]::Max(1, ($end - (Get-Date)).TotalSeconds)
      if (-not $p.WaitForExit($left * 1000)) {
        "fallback kill of $($prop.Name) pid=$($prop.Value) (did not exit within ${StopWaitSeconds}s)"
        try { Stop-Process -Id $prop.Value -Force } catch {}
      } else { "$($prop.Name) stopped (pid $($prop.Value))" }
    } else { "$($prop.Name) already gone (pid $($prop.Value))" }
  }
} else { 'no state file: only stop files were written; check the listeners below' }
'listeners on 18443/18081 (should be empty):'
Get-NetTCPConnection -LocalPort 18443, 18081 -State Listen -ErrorAction SilentlyContinue | Select-Object LocalPort, OwningProcess

# 2) Phone restore (only the exact serial; never other devices).
if ($SkipPhone) { 'phone restore skipped (-SkipPhone)'; return }
$attached = (& $adb devices) -match "^$Serial\s+device"
if (-not $attached) { Write-Warning "Phone $Serial not attached as 'device': phone restore NOT done."; return }
function A { & $adb -s $Serial @args }
A reverse --remove tcp:18443
A reverse --remove tcp:18081
A shell settings put system font_scale 0.85
A shell settings put system accelerometer_rotation 0
A shell settings put system user_rotation 0
A shell settings put global stay_on_while_plugged_in 0
$loc = (A shell getprop persist.sys.locale | Out-String).Trim()
if ($loc -ne 'en-EG') {
  # Round-11 baseline of this phone: system_locales=en-EG,ar-EG-u-nu-latn
  A shell settings put system system_locales 'en-EG,ar-EG-u-nu-latn'
  A shell setprop persist.sys.locale en-EG 2>$null
}
'--- readback ---'
'reverse list (should be empty):'; A reverse --list
'font_scale           : ' + (A shell settings get system font_scale)
'accelerometer_rotation: ' + (A shell settings get system accelerometer_rotation)
'user_rotation        : ' + (A shell settings get system user_rotation)
'stay_on_while_plugged_in: ' + (A shell settings get global stay_on_while_plugged_in)
'persist.sys.locale   : ' + (A shell getprop persist.sys.locale)
'system_locales       : ' + (A shell settings get system system_locales)
'NOTE: if persist.sys.locale is still not en-EG (needs root), set the language from Android Settings.'
