function Read-PhoneHostOffer {
  param([Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][ValidateSet('pos','warehouse','van')][string]$Kind,
    [string]$PreviousCode, [int]$TimeoutSeconds=30)
  $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
  do {
    # The existing host writes JSON in-place; a reader may see a partial write.
    $raw=Get-Content -Raw -Encoding utf8 -Path $Path
    $offer=$null
    try { $offer=$raw | ConvertFrom-Json -ErrorAction Stop } catch { $offer=$null }
    if ($null -ne $offer) {
      $codeProperty=$null
      if ($Kind -eq 'van') { $codeProperty=$offer.PSObject.Properties['repCode'] }
      elseif ($offer.PSObject.Properties['codes']) { $codeProperty=$offer.codes.PSObject.Properties[$Kind] }
      if ($codeProperty -and $codeProperty.Value -and $codeProperty.Value -cne $PreviousCode) { return $offer }
    }
    Start-Sleep -Milliseconds 100
  } while ((Get-Date) -lt $deadline)
  throw "No complete fresh $Kind pairing offer within $TimeoutSeconds seconds: $Path"
}
