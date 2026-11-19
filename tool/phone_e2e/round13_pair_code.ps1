# Ask the running round-13 LAN host (resume mode) for a FRESH one-time pairing
# code (needed after "unpair this device" in the 086 retest). Host-side only:
# writes the `issue` file and reads host.json; no adb, no phone.
param([ValidateSet('pos', 'warehouse')][string]$Kind = 'pos', [int]$TimeoutSeconds = 30)
$ErrorActionPreference = 'Stop'
$dir = 'D:\qa\phone-tmp\round13_lan'
. "$PSScriptRoot\host_offer.ps1"
$prev = (Get-Content -Raw -Encoding utf8 "$dir\host.json" | ConvertFrom-Json).codes.$Kind
Set-Content "$dir\kind" $Kind -Encoding ascii
Set-Content "$dir\issue" '1' -Encoding ascii
$offer = Read-PhoneHostOffer -Path "$dir\host.json" -Kind $Kind -PreviousCode $prev -TimeoutSeconds $TimeoutSeconds
"url         : $($offer.url)"
"fingerprint : $($offer.fingerprint)"
"$Kind code  : $($offer.codes.$Kind)"
