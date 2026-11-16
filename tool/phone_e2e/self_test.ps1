# Host-only behavior checks. All adb/psql process boundaries are faked.
$ErrorActionPreference='Stop'
. "$PSScriptRoot\ui.ps1"
$checks=0
function Check([bool]$Condition,[string]$Message) {
  if (!$Condition) { throw "FAIL: $Message" }
  $script:checks++
}
function Rejects([scriptblock]$Action,[string]$Message) {
  $rejected=$false
  try { & $Action | Out-Null } catch { $rejected=$true }
  Check $rejected $Message
}
Rejects { Initialize-PhoneUi -Serial 'reserved' } 'Device access requires explicit owner release'
# Codepoints keep this fixture Unicode-correct even in Windows PowerShell 5.
$arabic=-join [char[]]@(0x0623,0x0631,0x0632)
$arabicDigits=$arabic + ' ' + (-join [char[]]@(0x0661,0x0662,0x0663))
$script:PhoneUi=@{Serial='fake';Adb='never-run';RunDir=$env:TEMP;Cache=$null;CacheAt=[datetime]::MinValue;Shot=0}
$script:calls=[Collections.Generic.List[object]]::new()
$script:xml='<?xml version="1.0"?><hierarchy><node text="ARABIC" content-desc="Milk" resource-id="qa:id/product" enabled="true" bounds="[10,20][110,80]"/><node text="disabled" enabled="false" bounds="[1,1][2,2]"/></hierarchy>'
$script:xml=$script:xml.Replace('ARABIC',$arabic)
$script:ime='com.android.adbkeyboard/.AdbIME'
function Invoke-PhoneAdb {
  param([string[]]$Arguments)
  $script:calls.Add($Arguments)
  if ($Arguments[0] -eq 'exec-out') { return $script:xml }
  if ($Arguments -contains 'default_input_method') { return $script:ime }
  if ($Arguments -contains 'broadcast') { return 'Broadcast completed: result=0' }
  return 'OK'
}
$node=Find-UiNode -Value $arabic
Check ($null -ne $node) 'Find exact Arabic visible text'
Check ($null -ne (Find-UiNode -Value 'Milk' -By content-desc)) 'Find content description'
Check ($null -ne (Find-UiNode -Value 'qa:id/product' -By resource-id)) 'Find resource ID'
Check ($script:calls.Count -eq 2) 'Reuse one UI dump inside cache lifetime'
Tap-Ui -Value 'Milk' -By content-desc
$tap=$script:calls[$script:calls.Count-1]
Check (($tap -join ' ') -eq 'shell input tap 60 50') 'Tap bounds center, not hardcoded coordinates'
Check ($null -eq $script:PhoneUi.Cache) 'Tap invalidates cache'
$before=$script:calls.Count
Rejects { Tap-Ui -Value missing } 'Missing node fails after one fresh retry'
Check (($script:calls.Count-$before) -eq 4) 'Missing node does two dumps, never taps'
Check ($null -eq (Find-UiNode -Value disabled)) 'Ignore disabled nodes'
$script:xml='<?xml version="1.0"?><hierarchy><node text="empty" bounds="[0,0][0,0]"/></hierarchy>'
Clear-UiCache
Rejects { Tap-Ui -Value empty } 'Never tap empty bounds'
Rejects { Wait-UiText -Text absent -TimeoutSeconds 0 } 'Wait has a bounded failure'
$script:xml='<?xml version="1.0"?><hierarchy><node text="arrived" bounds="[1,1][2,2]"/></hierarchy>'
Check ($null -ne (Wait-UiText -Text arrived -TimeoutSeconds 1)) 'Wait returns when text appears'
Set-UiArabicText -Text $arabicDigits | Out-Null
$broadcast=$script:calls[$script:calls.Count-1]
$decoded=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($broadcast[$broadcast.Count-1]))
Check ($decoded -ceq $arabicDigits) 'Unicode uses UTF-8 Base64 without clipboard'
$script:ime='owner.keyboard/.IME'
Rejects { Set-UiArabicText -Text $arabic } 'Refuse unsupported IME without silently changing it'
Rejects { Invoke-QaSql -Query 'SELECT 1' -Database production } 'Refuse non-QA DB before launching psql'
$fakePsql=Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'test\phone_e2e\fake_psql.ps1'
Assert-Sql -Query 'SELECT 7' -Expected '7' -Psql $fakePsql | Out-Null
$checks++
Rejects { Assert-Sql -Query 'SELECT 7' -Expected '8' -Psql $fakePsql } 'SQL mismatch fails'
Rejects { Assert-Sql -Query 'FAIL' -Expected '7' -Psql $fakePsql } 'SQL process failure never passes'
. "$PSScriptRoot\device_artifacts.ps1"
$fixtureRoot='D:\qa\logs\phoneauto_binary_' + [guid]::NewGuid().ToString('N')
$source=Join-Path $fixtureRoot 'source'; $destination=Join-Path $fixtureRoot 'extracted'
New-Item -ItemType Directory -Force $source,$destination | Out-Null
[IO.File]::WriteAllBytes((Join-Path $source 'bytes.bin'),[byte[]]@(0,10,13,128,255,0,42))
$start=[Diagnostics.ProcessStartInfo]::new()
$start.FileName=(Get-Command tar.exe).Source
$start.Arguments="-C `"$source`" -cf - ."
$archive=Join-Path $fixtureRoot 'bytes.tar'
Save-NativeBytes -Start $start -Path $archive
& tar.exe -xf $archive -C $destination
Check ($LASTEXITCODE -eq 0) 'Binary native output is a valid tar archive'
$sourceHash=(Get-FileHash (Join-Path $source 'bytes.bin')).Hash
$destinationHash=(Get-FileHash (Join-Path $destination 'bytes.bin')).Hash
Check ($sourceHash -ceq $destinationHash) 'Native pipe preserves NUL, CR/LF and non-ASCII bytes'
. "$PSScriptRoot\host_offer.ps1"
$offerPath=Join-Path $fixtureRoot 'offer.json'
[IO.File]::WriteAllText($offerPath,'{"codes":{"pos":"FRESH"}}')
Check ((Read-PhoneHostOffer -Path $offerPath -Kind pos -PreviousCode OLD).codes.pos -ceq 'FRESH') 'Read complete fresh pairing code'
Rejects { Read-PhoneHostOffer -Path $offerPath -Kind pos -PreviousCode FRESH -TimeoutSeconds 0 } 'Never reuse stale one-time code'
[IO.File]::WriteAllText($offerPath,'{"codes":')
Rejects { Read-PhoneHostOffer -Path $offerPath -Kind pos -TimeoutSeconds 0 } 'Partial JSON never becomes a valid pairing offer'
Write-Output "PASS: $checks host-only toolkit checks; zero device/DB commands"
