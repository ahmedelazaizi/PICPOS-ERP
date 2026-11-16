# HONOR-only ROUND 3 input helpers; no product hooks or injected API calls.
. "$PSScriptRoot\phone.ps1"
$script:PhoneRun = 'D:\qa\phone3b\shots'
function Phone-UnlockWarehouse {
  Phone-Adb shell uiautomator dump /sdcard/phone_qa_ui.xml | Out-Null
  $local = Join-Path $script:PhoneRun 'unlock-ui.xml'
  Phone-Adb pull /sdcard/phone_qa_ui.xml $local | Out-Null
  if ([IO.File]::ReadAllText($local).Contains('التطبيق مقفل')) {
    Phone-Field 0 '314159'
    Phone-Press '\|فتح$'
  }
}
# Coordinates apply only to the owner's existing Arabic SwiftKey layout at
# 1280x2800, portrait, font_scale=0.85. Read each screenshot to verify input.
function Phone-ArabicQuery([string]$Query, [int]$Y = 515) {
  Phone-Field 0 'x'
  Phone-Tap 650 $Y
  Phone-Adb shell input keyevent KEYCODE_DEL
  Start-Sleep -Milliseconds 600
  $keys = @{
    'ا'=@(640,2285); 'ر'=@(430,2430); 'ز'=@(850,2430);
    'م'=@(960,2285); 'ع'=@(690,2130); 'ك'=@(1060,2285);
    'ن'=@(850,2285); 'و'=@(745,2430); 'ة'=@(640,2430);
    'ق'=@(380,2130); 'ه'=@(800,2130); 'ي'=@(325,2285);
    'ح'=@(1005,2130); 'ل'=@(535,2285); 'ى'=@(535,2430)
  }
  foreach ($ch in $Query.ToCharArray()) {
    $xy = $keys[[string]$ch]
    if (!$xy) { throw "No verified SwiftKey coordinate for $ch" }
    Phone-Tap $xy[0] $xy[1]
  }
  Phone-Adb shell input keyevent KEYCODE_BACK
}
