# Mutation check: each mutation must make the tests FAIL, and the source file
# must come back byte-identical afterwards (SHA-256 compared before / after).
# Run from tools_desktop/license_issuer:  pwsh -File qa/mutation_check.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$serial = 'D:\qa\tools\flutter_serial.ps1'

function FileHash256([string]$path) {
  (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash
}

$target = Join-Path $root 'app\src\issuer_service.dart'
$mutations = @(
  @{
    Name = 'M1 machine-id format check removed'
    From = 'return _machineIdPattern.hasMatch(normalizeMachineId(raw));'
    To   = 'return true;'
  },
  @{
    Name = 'M2 ledger-before-output guard removed (ledger written after output accepted)'
    From = 'final ledgerReady = _ledgerHasFingerprint(ledgerPath, line);'
    To   = 'final ledgerReady = true;'
  }
)

$failed = $false
foreach ($m in $mutations) {
  $before = FileHash256 $target
  $bytes = [IO.File]::ReadAllBytes($target)
  $text = [Text.Encoding]::UTF8.GetString($bytes)
  if (-not $text.Contains($m.From)) { throw "mutation anchor not found: $($m.Name)" }
  try {
    [IO.File]::WriteAllText($target, $text.Replace($m.From, $m.To), (New-Object Text.UTF8Encoding($false)))
    $mutated = FileHash256 $target
    & $serial flutter test -r failures-only *> $null
    $code = $LASTEXITCODE
  } finally {
    [IO.File]::WriteAllBytes($target, $bytes)
  }
  $after = FileHash256 $target
  $killed = ($code -ne 0)
  Write-Host ("{0}: tests exit={1} killed={2}" -f $m.Name, $code, $killed)
  Write-Host ("  SHA-256 original={0}" -f $before)
  Write-Host ("  SHA-256 mutated ={0}" -f $mutated)
  Write-Host ("  SHA-256 restored={0} identical={1}" -f $after, ($after -eq $before))
  if (-not $killed -or $after -ne $before) { $failed = $true }
}
if ($failed) { Write-Host 'MUTATION CHECK FAILED'; exit 1 }
Write-Host 'MUTATION CHECK OK: both mutations were killed and the source was restored byte-identical.'
