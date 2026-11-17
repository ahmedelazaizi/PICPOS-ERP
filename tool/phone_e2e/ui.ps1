# Dot-source this file. No adb command runs until Initialize-PhoneUi is called.
Set-StrictMode -Version Latest
$script:PhoneUi = $null

function Initialize-PhoneUi {
  param([Parameter(Mandatory)][string]$Serial,
    [string]$RunDir = ('D:\qa\phone_auto\manual_' + (Get-Date -Format yyyyMMdd_HHmmss)),
    [string]$Adb = 'D:\dev-cache\android-sdk\platform-tools\adb.exe',
    [switch]$DeviceAvailable)
  if (!$DeviceAvailable) { throw 'Device access requires -DeviceAvailable after the owner releases the phone.' }
  if ($Serial -notmatch '^[A-Za-z0-9_.:-]+$') { throw 'Invalid serial' }
  New-Item -ItemType Directory -Force -Path $RunDir | Out-Null
  $script:PhoneUi = @{ Serial=$Serial; Adb=$Adb; RunDir=$RunDir; Cache=$null; CacheAt=[datetime]::MinValue; Shot=0 }
}
function Invoke-PhoneAdb {
  param([Parameter(Mandatory)][string[]]$Arguments)
  if ($null -eq $script:PhoneUi) { throw 'Call Initialize-PhoneUi first.' }
  $previousPreference=$ErrorActionPreference
  try {
    $ErrorActionPreference='Continue'
    $output = & $script:PhoneUi.Adb -s $script:PhoneUi.Serial @Arguments 2>&1
    $adbExit=$LASTEXITCODE
  } finally { $ErrorActionPreference=$previousPreference }
  if ($adbExit -ne 0) { throw "adb [exit code: $adbExit]: $output" }
  return ($output -join "`n")
}
function Clear-UiCache { $script:PhoneUi.Cache = $null }
function Get-UiTree {
  param([switch]$Fresh, [int]$CacheMs=750)
  if ($null -eq $script:PhoneUi) { throw 'Call Initialize-PhoneUi first.' }
  if (!$Fresh -and $null -ne $script:PhoneUi.Cache -and
      ((Get-Date)-$script:PhoneUi.CacheAt).TotalMilliseconds -lt $CacheMs) { return $script:PhoneUi.Cache }
  # exec-out avoids an extra pull and a shared /sdcard filename.
  $remote = '/sdcard/phone_auto_' + $script:PhoneUi.Serial.Replace(':','_') + '.xml'
  Invoke-PhoneAdb -Arguments @('shell','uiautomator','dump','--compressed',$remote) | Out-Null
  $raw = Invoke-PhoneAdb -Arguments @('exec-out','cat',$remote)
  [xml]$tree = $raw.Substring($raw.IndexOf('<?xml'))
  $script:PhoneUi.Cache = $tree
  $script:PhoneUi.CacheAt = Get-Date
  return $tree
}
function Find-UiNode {
  param([Parameter(Mandatory)][string]$Value,
    [ValidateSet('text','content-desc','resource-id')][string]$By='text',
    [switch]$Contains, [switch]$Fresh, [int]$Index=0)
  $tree = Get-UiTree -Fresh:$Fresh
  $nodes = @($tree.SelectNodes('//node') | Where-Object {
    $actual = $_.GetAttribute($By)
    $_.GetAttribute('enabled') -ne 'false' -and
      $(if ($Contains) { $actual.Contains($Value) } else { $actual -ceq $Value })
  })
  if ($Index -lt 0 -or $Index -ge $nodes.Count) { return $null }
  return $nodes[$Index]
}
function Get-UiCenter {
  param([Parameter(Mandatory)]$Node)
  if ($Node.GetAttribute('bounds') -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') { throw 'Missing UI bounds' }
  $x1=[int]$Matches[1]; $y1=[int]$Matches[2]; $x2=[int]$Matches[3]; $y2=[int]$Matches[4]
  if ($x2 -le $x1 -or $y2 -le $y1) { throw 'UI node has empty bounds' }
  return @([int](($x1+$x2)/2), [int](($y1+$y2)/2))
}
function Tap-Ui {
  param([Parameter(Mandatory)][string]$Value,
    [ValidateSet('text','content-desc','resource-id')][string]$By='text',
    [switch]$Contains, [int]$Index=0)
  # Retry lookup with a fresh dump, never retry a successful tap (payments!).
  $node = Find-UiNode -Value $Value -By $By -Contains:$Contains -Index $Index
  if ($null -eq $node) { $node = Find-UiNode -Value $Value -By $By -Contains:$Contains -Index $Index -Fresh }
  if ($null -eq $node) { throw "UI node not found: $By=$Value" }
  $point = Get-UiCenter -Node $node
  Invoke-PhoneAdb -Arguments @('shell','input','tap',"$($point[0])","$($point[1])") | Out-Null
  Clear-UiCache
}
function Wait-UiText {
  param([Parameter(Mandatory)][string]$Text, [double]$TimeoutSeconds=15, [switch]$Contains)
  $clock=[Diagnostics.Stopwatch]::StartNew()
  do {
    $node=Find-UiNode -Value $Text -Contains:$Contains -Fresh
    if ($null -ne $node) { return $node }
    Start-Sleep -Milliseconds 150
  } while ($clock.Elapsed.TotalSeconds -lt $TimeoutSeconds)
  throw "Timed out waiting for text: $Text ($TimeoutSeconds seconds)"
}
function Swipe-Ui {
  param([int]$X1,[int]$Y1,[int]$X2,[int]$Y2,[int]$DurationMs=250)
  Invoke-PhoneAdb -Arguments @('shell','input','swipe',"$X1","$Y1","$X2","$Y2","$DurationMs") | Out-Null
  Clear-UiCache
}
function Scroll-UiUntilVisible {
  param([Parameter(Mandatory)][string]$Value,
    [ValidateSet('text','content-desc','resource-id')][string]$By='text',
    [int]$X=500,[int]$FromY=1600,[int]$ToY=600,[int]$MaxSwipes=8)
  for ($i=0; $i -le $MaxSwipes; $i++) {
    $node=Find-UiNode -Value $Value -By $By -Fresh
    if ($null -ne $node) { return $node }
    if ($i -lt $MaxSwipes) { Swipe-Ui -X1 $X -Y1 $FromY -X2 $X -Y2 $ToY }
  }
  throw "Not visible after $MaxSwipes swipes: $Value"
}
function Set-UiArabicText {
  param([Parameter(Mandatory)][string]$Text)
  # ADBKeyboard commits UTF-8 via the active IME, without clipboard or shell Unicode.
  # Never change the owner's selected IME automatically.
  $ime=Invoke-PhoneAdb -Arguments @('shell','settings','get','secure','default_input_method')
  if ($ime.Trim() -ne 'com.android.adbkeyboard/.AdbIME') {
    throw 'ADBKeyboard must be installed and selected by the owner. Stock input text cannot reliably type Arabic. Use the Flutter journey for clipboard-free Unicode entry.'
  }
  $encoded=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text))
  $result=Invoke-PhoneAdb -Arguments @('shell','am','broadcast','-a','ADB_INPUT_B64','-p','com.android.adbkeyboard','--es','msg',$encoded)
  if ($result -notmatch 'Broadcast completed') { throw "ADBKeyboard broadcast failed: $result" }
  Clear-UiCache
  return $result
}
function Save-UiScreenshot {
  param([Parameter(Mandatory)][string]$Name)
  if ($Name -notmatch '^[A-Za-z0-9_-]+$') { throw 'Screenshot name must be a safe basename' }
  $script:PhoneUi.Shot++
  $base='{0:D3}_{1}' -f $script:PhoneUi.Shot,$Name
  $path=Join-Path $script:PhoneUi.RunDir "$base.png"
  # File redirection of binary native output is unsafe in Windows PowerShell 5.
  $remote="/sdcard/phone_auto_$base.png"
  Invoke-PhoneAdb -Arguments @('shell','screencap','-p',$remote) | Out-Null
  Invoke-PhoneAdb -Arguments @('pull',$remote,$path) | Out-Null
  (Get-UiTree -Fresh).Save((Join-Path $script:PhoneUi.RunDir "$base.xml"))
  return $path
}
function New-PhoneLogMarker {
  $marker='PHONE_AUTO_' + [guid]::NewGuid().ToString('N')
  Invoke-PhoneAdb -Arguments @('shell','log','-t','PHONE_AUTO',$marker) | Out-Null
  return $marker
}
function Save-PhoneLogTail {
  param([Parameter(Mandatory)][string]$Marker,[int]$Lines=3000,[string]$Name='logcat.txt')
  if ($Name -notmatch '^[A-Za-z0-9_.-]+$') { throw 'Invalid log filename' }
  $log=Invoke-PhoneAdb -Arguments @('logcat','-d','-v','threadtime','-t',"$Lines",'-s','flutter','AndroidRuntime','PHONE_AUTO')
  $index=$log.IndexOf($Marker,[StringComparison]::Ordinal)
  if ($index -lt 0) { $log="MARKER_NOT_IN_RING_BUFFER: $Marker`n$log" } else { $log=$log.Substring($index) }
  $path=Join-Path $script:PhoneUi.RunDir $Name
  $log | Set-Content -Encoding utf8 -Path $path
  return $path
}
function Invoke-QaSql {
  param([Parameter(Mandatory)][string]$Query,
    [string]$Database=$(if ($env:PHONE_QA_DB) { $env:PHONE_QA_DB } else { 'picpos_qa_phoneauto' }),
    [string]$Psql='C:\Program Files\PostgreSQL\18\bin\psql.exe')
  if ($Database -cnotmatch '^picpos_qa_[a-z0-9_]+$') { throw 'Only picpos_qa_* databases are allowed' }
  $oldPassword=$env:PGPASSWORD; $oldOptions=$env:PGOPTIONS
  try {
    $env:PGPASSWORD='picpos_test_only'
    $env:PGOPTIONS='-c default_transaction_read_only=on -c statement_timeout=15000'
    $out=& $Psql -X -w -h 127.0.0.1 -p 55432 -U picpos_test -d $Database -A -t -v ON_ERROR_STOP=1 -c $Query 2>&1
    if ($LASTEXITCODE -ne 0) { throw "psql [exit code: $LASTEXITCODE]: $out" }
    return ($out -join "`n").Trim()
  } finally { $env:PGPASSWORD=$oldPassword; $env:PGOPTIONS=$oldOptions }
}
function Assert-Sql {
  param([Parameter(Mandatory)][string]$Query,[Parameter(Mandatory)][AllowEmptyString()][string]$Expected,
    [string]$Name='sql', [string]$Database=$(if ($env:PHONE_QA_DB) { $env:PHONE_QA_DB } else { 'picpos_qa_phoneauto' }),
    [string]$Psql='C:\Program Files\PostgreSQL\18\bin\psql.exe', [string]$OutputPath)
  try { $actual=Invoke-QaSql -Query $Query -Database $Database -Psql $Psql }
  catch {
    if ($OutputPath) {
      @{name=$Name;pass=$false;expected=$Expected;query=$Query;error=$_.Exception.Message} |
        ConvertTo-Json -Compress | Add-Content -Encoding utf8 -Path $OutputPath
    }
    throw
  }
  $pass=$actual -ceq $Expected
  $row=[pscustomobject]@{name=$Name;pass=$pass;expected=$Expected;actual=$actual;query=$Query}
  if ($OutputPath) { $row | ConvertTo-Json -Compress | Add-Content -Encoding utf8 -Path $OutputPath }
  if (!$pass) { throw "SQL assertion $Name expected <$Expected>, got <$actual>" }
  return $row
}
