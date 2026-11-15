# Phone-only QA helpers. Dot-source; never addresses another attached device.
$script:PhoneAdb = 'D:\dev-cache\android-sdk\platform-tools\adb.exe'
$script:PhoneSerial = 'A3SQUT5530001476'
$script:PhoneRun = 'D:\qa\phone\20261115_0947'
function Phone-Adb { & $script:PhoneAdb -s $script:PhoneSerial @args }
function Phone-Tap([int]$X, [int]$Y) { Phone-Adb shell input tap $X $Y }
function Phone-Type([int]$X, [int]$Y, [string]$Text) {
  Phone-Tap $X $Y
  Phone-Adb shell input keyevent KEYCODE_MOVE_END
  Phone-Adb shell input keyevent (@(67) * 180)
  Phone-Adb shell input text ($Text -replace ' ', '%s' -replace '([&|<>();`"''\\$#])', '\$1')
}
function Phone-Shot([string]$Name) {
  Start-Sleep -Milliseconds 1800
  $path = Join-Path $script:PhoneRun "$Name.png"
  cmd /c "`"$script:PhoneAdb`" -s $script:PhoneSerial exec-out screencap -p > `"$path`""
  Phone-Adb shell uiautomator dump /sdcard/phone_qa_ui.xml | Out-Null
  Phone-Adb pull /sdcard/phone_qa_ui.xml (Join-Path $script:PhoneRun "$Name.xml")
  Phone-Adb logcat -d -v threadtime -s flutter AndroidRuntime | Out-File (Join-Path $script:PhoneRun "$Name-logcat.txt") -Encoding utf8
  Write-Output $path
}
function Phone-Launch([string]$Package) { Phone-Adb shell am start --user 0 -n "$Package/.MainActivity" }
function Phone-Press([string]$Pattern) {
  Phone-Adb shell uiautomator dump /sdcard/phone_qa_ui.xml | Out-Null
  $local = Join-Path $script:PhoneRun 'current-ui.xml'
  Phone-Adb pull /sdcard/phone_qa_ui.xml $local | Out-Null
  [xml]$ui = [IO.File]::ReadAllText($local)
  $node = $ui.SelectNodes('//node') | Where-Object { $_.clickable -eq 'true' -and ($_.text + '|' + $_.'content-desc') -match $Pattern } | Select-Object -First 1
  if (!$node -or $node.bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { throw "No node matches $Pattern" }
  Phone-Tap ([int](([int]$Matches[1]+[int]$Matches[3])/2)) ([int](([int]$Matches[2]+[int]$Matches[4])/2))
}
function Phone-Field([int]$Index, [string]$Text) {
  Phone-Adb shell uiautomator dump /sdcard/phone_qa_ui.xml | Out-Null
  $local = Join-Path $script:PhoneRun 'current-ui.xml'
  Phone-Adb pull /sdcard/phone_qa_ui.xml $local | Out-Null
  [xml]$ui = [IO.File]::ReadAllText($local)
  $fields = @($ui.SelectNodes('//node[@class="android.widget.EditText"]'))
  if ($fields.Count -le $Index) { throw "Only $($fields.Count) fields, requested $Index" }
  if ($fields[$Index].bounds -notmatch '\[(\d+),(\d+)\]\[(\d+),(\d+)\]') { throw 'Missing bounds' }
  $x = [int](([int]$Matches[1] + [int]$Matches[3]) / 2)
  $y = [int](([int]$Matches[2] + [int]$Matches[4]) / 2)
  Phone-Type $x $y $Text
  Phone-Adb shell input keyevent KEYCODE_BACK
}
