param(
  # Subset of integration_test files (name fragments, e.g. j01,j02). Default: all j*.
  [string[]]$Only = @(),
  [string]$RunName = (Get-Date -Format 'yyyyMMdd-HHmmss'),
  [string]$Brand = 'picpos',
  [switch]$OsCapture,        # also capture the window with PrintWindow (slower)
  [switch]$KeepTemp,
  [int]$PerFileTimeoutSec = 480
)
# Visual E2E runner. Every flutter command goes through the GLOBAL serial lock.
#   pwsh -File tool\visual_e2e\run_visual_e2e.ps1 [-Only j01,j02] [-OsCapture]
# Output: D:\qa\visual\<RunName>\  (index.md, logs\, <journey>\NN_name.png)
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$repo = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$runDir = "D:\qa\visual\$RunName"
$logDir = Join-Path $runDir 'logs'
$tempRoot = 'D:\qa\visual-tmp'
New-Item -ItemType Directory -Force $runDir, $logDir, $tempRoot | Out-Null
Remove-Item (Join-Path $runDir 'results.jsonl'), (Join-Path $runDir 'shots.jsonl') -ErrorAction SilentlyContinue

$files = Get-ChildItem (Join-Path $repo 'integration_test') -Filter 'j*_test.dart' | Sort-Object Name
if ($Only.Count -gt 0) {
  $files = $files | Where-Object { $n = $_.Name; ($Only | Where-Object { $n -like "$_*" -or $n -like "*$_*" }).Count -gt 0 }
}

# ---- SQLCipher ----------------------------------------------------------------
# The sqlite3 package hook drops a PLAIN sqlite3.dll next to the Debug runner, so the
# app would refuse to open its DB. The test harness (integration_test/support) copies
# this SQLCipher DLL over <exe dir>\sqlite3.dll BEFORE the first DB open (the DLL is
# not loaded yet at that point). Built by sqlcipher_flutter_libs during a normal build.
$env:VISUAL_SQLCIPHER_DLL = if ($env:PICPOS_SQLCIPHER_DLL) { $env:PICPOS_SQLCIPHER_DLL } else { Join-Path $repo 'build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll' }
if (-not (Test-Path $env:VISUAL_SQLCIPHER_DLL)) { Write-Host "WARN: SQLCipher DLL missing: $env:VISUAL_SQLCIPHER_DLL" }
# ---- static gate: a compile error would otherwise cost a 1-minute Windows build per file
$an = & D:\qa\tools\flutter_serial.ps1 flutter analyze integration_test --no-pub 2>&1 | Out-String
Set-Content (Join-Path $logDir 'analyze.log') $an -Encoding UTF8
if ($an -match '(?m)^\s*error\s+-') { Write-Host "ANALYZE ERRORS - see $logDir\analyze.log"; Write-Host $an; exit 2 }
$summary = @()
$total = [Diagnostics.Stopwatch]::StartNew()
foreach ($f in $files) {
  $stem = [IO.Path]::GetFileNameWithoutExtension($f.Name)
  $dataDir = Join-Path $tempRoot "$RunName-$stem"
  if (Test-Path $dataDir) { Remove-Item $dataDir -Recurse -Force }
  New-Item -ItemType Directory -Force $dataDir | Out-Null
  $log = Join-Path $logDir "$stem.log"
  $env:PICPOS_DATA_DIR = $dataDir
  $env:PICPOS_VISUAL_TEMP_ROOT = $tempRoot
  $env:VISUAL_RUN_DIR = $runDir
  $env:VISUAL_CAPTURE_SCRIPT = Join-Path $PSScriptRoot 'capture_window.ps1'
  $env:VISUAL_OS_CAPTURE = $(if ($OsCapture) { '1' } else { '0' })
  Write-Host "== $($f.Name)  data=$dataDir"
  # flutter_tools parses the literal `$ENV{BRAND_BINARY_NAME}` out of
  # windows/CMakeLists.txt and tries to launch that file name. Provide a copy of the
  # real runner under that name (no repo file is modified). Needs one prior build.
  $dbg = Join-Path $repo 'build\windows\x64\runner\Debug'
  $real = Join-Path $dbg 'PicPos.exe'
  $decoy = Join-Path $dbg '$ENV{BRAND_BINARY_NAME}.exe'
  if (Test-Path -LiteralPath $real) { Copy-Item -LiteralPath $real -Destination $decoy -Force }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $job = Start-Job -ScriptBlock {
    param($repo, $file, $brand, $log)
    Set-Location $repo
    & D:\qa\tools\flutter_serial.ps1 flutter test "integration_test\$file" --device-id=windows `
      "--dart-define=APP_BRAND=$brand" --no-pub *> $log
    $LASTEXITCODE
  } -ArgumentList $repo, $f.Name, $Brand, $log
  $done = Wait-Job $job -Timeout $PerFileTimeoutSec
  if (-not $done) {
    Write-Host "TIMEOUT after $PerFileTimeoutSec s"
    Stop-Job $job
    $code = 'TIMEOUT'
  } else {
    $code = (Receive-Job $job | Select-Object -Last 1)
  }
  Remove-Job $job -Force
  # Stop only test-app processes spawned from THIS repo's Debug runner folder.
  Get-Process -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and $_.Path -like (Join-Path $repo 'build\windows\x64\runner\Debug\*')
  } | Stop-Process -Force -ErrorAction SilentlyContinue
  $sw.Stop()
  $summary += [pscustomobject]@{ File = $f.Name; Exit = $code; Seconds = [int]$sw.Elapsed.TotalSeconds; Log = $log }
  if (-not $KeepTemp) {
    # Safety: only delete folders strictly under the temp root.
    if ((Resolve-Path $dataDir).Path.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -and $dataDir.Length -gt $tempRoot.Length + 3) {
      Remove-Item $dataDir -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
}
$total.Stop()

# ---- index.md ----
$md = New-Object Text.StringBuilder
[void]$md.AppendLine("# Visual E2E run $RunName")
[void]$md.AppendLine("")
[void]$md.AppendLine("Brand: $Brand, total time: $([int]$total.Elapsed.TotalSeconds)s")
[void]$md.AppendLine("")
[void]$md.AppendLine("## Journeys")
[void]$md.AppendLine("| Journey | Status | Seconds | Overflows | Other errors | Drawer pulses | Overflow sites | Detail |")
[void]$md.AppendLine("|---|---|---|---|---|---|---|---|")
$resFile = Join-Path $runDir 'results.jsonl'
$status = @{}
if (Test-Path $resFile) {
  foreach ($l in Get-Content $resFile -Encoding UTF8) {
    if (-not $l.Trim()) { continue }
    $r = $l | ConvertFrom-Json
    $status[$r.journey] = $r
    $sites = if ($r.overflowSites) { ($r.overflowSites.PSObject.Properties | % { "$($_.Name) x$($_.Value)" }) -join ", " } else { "" }
    $d = ($r.detail -replace '\|', '/' -replace "[\r\n]+", ' ')
    if ($d.Length -gt 160) { $d = $d.Substring(0, 160) }
    [void]$md.AppendLine("| $($r.journey) | **$($r.status)** | $($r.seconds) | $($r.overflows) | $($r.otherErrors) | $($r.pulses) | $sites | $d |")
  }
}
[void]$md.AppendLine("")
[void]$md.AppendLine("## Files")
[void]$md.AppendLine("| File | flutter exit | Seconds | Log |")
[void]$md.AppendLine("|---|---|---|---|")
foreach ($s in $summary) { [void]$md.AppendLine("| $($s.File) | $($s.Exit) | $($s.Seconds) | $($s.Log) |") }
[void]$md.AppendLine("")
[void]$md.AppendLine("## Screenshots")
[void]$md.AppendLine("| Journey | Step | Method | File | Journey status |")
[void]$md.AppendLine("|---|---|---|---|---|")
$shotsFile = Join-Path $runDir 'shots.jsonl'
if (Test-Path $shotsFile) {
  foreach ($l in Get-Content $shotsFile -Encoding UTF8) {
    if (-not $l.Trim()) { continue }
    $s = $l | ConvertFrom-Json
    $st = if ($status.ContainsKey($s.journey)) { $status[$s.journey].status } else { 'n/a' }
    [void]$md.AppendLine("| $($s.journey) | $($s.step) | $($s.method) | $($s.file) | $st |")
  }
}
Set-Content (Join-Path $runDir 'index.md') $md.ToString() -Encoding UTF8
Write-Host "index: $(Join-Path $runDir 'index.md')"
$summary | Format-Table -AutoSize | Out-String | Write-Host






