<#
.SYNOPSIS
  Sharded (parallel) runner for the PICPOS desktop flutter test suite.

.DESCRIPTION
  ROOT CAUSE it works around: every `flutter test` start runs the native-assets hook of
  package:sqlite3 and (re)writes ONE shared file  <project>\.dart_tool\lib\sqlite3.dll
  (+ <project>\.dart_tool\native_assets.yaml, .dart_tool\hooks_runner\shared\sqlite3\build\...).
  A flutter_tester that already loaded that dll keeps it locked, so a second `flutter test` started
  on the SAME project dir fails with  "errno = 183 / file exists / being used by another process".
  Fix = each shard runs from its OWN project root (shard dir) that contains its OWN `.dart_tool`
  and NTFS junctions to the real source folders (lib, test, packages, assets, ...). Nothing that
  flutter writes at start-up is shared any more. One global mutex is still held for the whole run.

  This script is the ONLY thing that takes Global\PicposFlutterSerial; shards do not.

.EXAMPLE
  pwsh -File tool\qa\run_suite_sharded.ps1 -Shards 3 -Only 'test/structural/**'
  pwsh -File tool\qa\run_suite_sharded.ps1 -Changed HEAD~5          # FAST-CHECK only
  pwsh -File tool\qa\run_suite_sharded.ps1 -Shards 4                # whole default suite
#>
[CmdletBinding()]
param(
  [int]$Shards = 3,
  [string[]]$Only = @(),          # globs relative to repo root, e.g. 'test/unit/**' 'test/structural/*_test.dart'
  [string]$Changed = '',          # git ref: FAST-CHECK = tests related to files changed since this ref
  [string]$FileList = '',         # text file with one test path per line (overrides the git-tracked list)
  [int]$Limit = 0,                # take only the first N files after selection (experiments)
  [int]$Concurrency = 0,          # per-shard --concurrency ; 0 = auto (logical CPUs / shards, min 2)
  [string]$LogRoot = 'D:\qa\logs',
  [string]$WorkRoot = 'D:\qa\shards',
  [switch]$IncludeSkippedByDefault, # also run opt-in dirs (integration_pg, pg_e2e, e2e) - they are skipped by tags anyway
  [switch]$NoLock,                 # NEVER use in normal runs (only for the lock-free proof experiment)
  [switch]$ListOnly                # print the shard plan and exit
)
$ErrorActionPreference = 'Stop'
$repo = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim() -replace '/', '\'
Set-Location $repo
$psHost = (Get-Process -Id $PID).Path   # works for Windows PowerShell 5.1 and pwsh 7
$flutterRoot = Split-Path (Split-Path (Get-Command flutter).Source)
$dartExe = "$flutterRoot\bin\cache\dart-sdk\bin\dart.exe"
$MaxCmdChars = 24000
$cpu = [Environment]::ProcessorCount
if ($Concurrency -le 0) { $Concurrency = [Math]::Max(2, [int][Math]::Floor($cpu / [Math]::Max(1,$Shards))) }

# ---------- 1. select files -------------------------------------------------
$all = @(git ls-files 'test/*_test.dart') | ForEach-Object { $_ -replace '\\','/' }
# opt-in suites are skipped by dart_test.yaml tags (pg / needs_postgres): no point paying a process for them
$optIn = '^test/(integration_pg|pg_e2e|e2e)/'
if ($FileList) { $all = @(Get-Content $FileList | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() -replace '\\','/' }) }
$sel = if ($IncludeSkippedByDefault) { $all } else { $all | Where-Object { $_ -notmatch $optIn } }

if ($Only.Count -gt 0) {
  $sel = $sel | Where-Object { $f = $_; ($Only | Where-Object { $f -like ($_ -replace '\\','/' -replace '\*\*','*') }).Count -gt 0 }
}
$mode = 'FULL'
if ($Changed) {
  $mode = "FAST-CHECK(changed since $Changed) - NOT a replacement for the full run"
  $chg = @(git diff --name-only $Changed) + @(git ls-files -m -o --exclude-standard) | Sort-Object -Unique
  $pick = New-Object System.Collections.Generic.HashSet[string]
  foreach ($c in $chg) {
    $c = $c -replace '\\','/'
    if ($c -like 'test/*_test.dart') { [void]$pick.Add($c); continue }
    if ($c -notmatch '^(lib|packages|server|mobile[^/]*)/.*\.dart$') { continue }
    $stem = [IO.Path]::GetFileNameWithoutExtension($c)
    $stem = $stem -replace '\.(g|freezed)$',''
    foreach ($t in $sel) {
      $tn = [IO.Path]::GetFileNameWithoutExtension($t)
      if ($tn -eq "${stem}_test" -or $tn -like "*${stem}*") { [void]$pick.Add($t) }
    }
  }
  # structural tests are cheap and guard cross-cutting rules: always include them
  foreach ($t in $sel) { if ($t -like 'test/structural/*' -or $t -like 'test/static/*') { [void]$pick.Add($t) } }
  $sel = $sel | Where-Object { $pick.Contains($_) }
}
$sel = @($sel | Sort-Object)
if ($Limit -gt 0) { $sel = @($sel | Select-Object -First $Limit) }
if ($sel.Count -eq 0) { Write-Host 'no test files selected'; exit 4 }

# ---------- 2. files that must stay in ONE dedicated sequential shard -------
# fixed ports bound by the test itself, or shared PG databases (picpos_qa_*, :55432)
$seqPat = 'picpos_qa_|:55432|HttpServer\.bind(Secure)?\([^)]*,\s*[1-9]\d{3,4}\s*\)|ServerSocket\.bind\([^)]*,\s*[1-9]\d{3,4}\s*\)|shelf_io\.serve\([^)]*,\s*[1-9]\d{3,4}\s*[,)]|\bport:\s*(18443|18090|9191|55644)\b'
$seq = @($sel | Where-Object { Select-String -Path $_ -Pattern $seqPat -Quiet })
$par = @($sel | Where-Object { $seq -notcontains $_ })

# ---------- 3. balance by historical weight (LPT) ---------------------------
$hist = @{}
$hp = Join-Path $LogRoot 'sharded_file_weights.json'
if (Test-Path $hp) { (Get-Content $hp -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $hist[$_.Name] = [double]$_.Value } }
function Get-Weight($f) {
  if ($hist.ContainsKey($f)) { return $hist[$f] }
  $len = (Get-Item $f).Length
  $w = [Math]::Max(1.0, $len / 1000.0)
  if ($f -like 'test/widget/*' -or $f -like 'test/golden*') { $w *= 1.8 }   # pumpWidget tests are heavier
  return $w
}
$k = [Math]::Max(1, [Math]::Min($Shards, [Math]::Max(1, $par.Count)))
$bins = 1..$k | ForEach-Object { [pscustomobject]@{ Name = "s$_"; Files = [System.Collections.ArrayList]@(); W = 0.0; Seq = $false } }
foreach ($f in ($par | Sort-Object { -(Get-Weight $_) })) {
  $b = $bins | Sort-Object W | Select-Object -First 1
  [void]$b.Files.Add($f); $b.W += (Get-Weight $f)
}
if ($seq.Count -gt 0) {
  $bins = @($bins) + [pscustomobject]@{ Name = 'seq'; Files = [System.Collections.ArrayList]@($seq); W = 0.0; Seq = $true }
}
$bins = @($bins | Where-Object { $_.Files.Count -gt 0 })

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$logDir = Join-Path $LogRoot "sharded_$stamp"
Write-Host "mode=$mode files=$($sel.Count) (parallel=$($par.Count) sequential-shard=$($seq.Count)) shards=$($bins.Count) per-shard-concurrency=$Concurrency cpu=$cpu"
foreach ($b in $bins) { Write-Host ("  {0}: {1} files, weight {2:N0}" -f $b.Name, $b.Files.Count, $b.W) }
if ($ListOnly) { $bins | ForEach-Object { "--- $($_.Name)"; $_.Files } ; exit 0 }
New-Item -ItemType Directory -Force $logDir | Out-Null

# ---------- 4. one global lock for the whole sharded run --------------------
$mutex = $null; $got = $false
$sw = [Diagnostics.Stopwatch]::StartNew()
try {
  if (-not $NoLock) {
    $mutex = New-Object System.Threading.Mutex($false, 'Global\PicposFlutterSerial')
    try { $got = $mutex.WaitOne([TimeSpan]::FromHours(5)) } catch [System.Threading.AbandonedMutexException] { $got = $true }
    if (-not $got) { Write-Host '[sharded] timed out waiting for the flutter lock'; exit 3 }
    if ($sw.Elapsed.TotalSeconds -gt 2) { Write-Host ("[sharded] waited {0:N0}s for the flutter lock" -f $sw.Elapsed.TotalSeconds) }
  }
  $runSw = [Diagnostics.Stopwatch]::StartNew()

  # ---------- 5. build isolated shard roots (junction farm) -----------------
  $runWork = Join-Path $WorkRoot "run_$stamp"
  $keepOut = @('.dart_tool', 'build', 'coverage', 'dist', 'logs', 'backups')
  $copyFiles = @('pubspec.yaml', 'pubspec.lock', 'dart_test.yaml', 'analysis_options.yaml', 'build.yaml', '.flutter-plugins-dependencies', '.metadata', '.env.example')
  $procs = @()
  foreach ($b in $bins) {
    $root = Join-Path $runWork $b.Name
    New-Item -ItemType Directory -Force $root, "$root\.dart_tool", "$root\_tmp", "$root\build" | Out-Null
    foreach ($e in Get-ChildItem -LiteralPath $repo -Force) {
      if ($keepOut -contains $e.Name) { continue }
      $dest = Join-Path $root $e.Name
      if ($e.PSIsContainer) {
        # every top-level folder is linked (read access for structural tests that scan installer/, docs/, ...)
        New-Item -ItemType Junction -Path $dest -Target $e.FullName | Out-Null
      } elseif ($copyFiles -contains $e.Name -or ($e.Length -lt 3MB -and $e.Name -notmatch '^flutter_\d+\.log$|\.(zip|txt|bat|log|md)$')) { Copy-Item -LiteralPath $e.FullName $dest }   # root assets (e.g. logo.PNG) are referenced by pubspec.yaml
    }
    # package config is relative ("../"), copying it keeps `--no-pub` valid inside the shard root
    Copy-Item "$repo\.dart_tool\package_config.json", "$repo\.dart_tool\package_graph.json", "$repo\.dart_tool\version" "$root\.dart_tool\" -ErrorAction SilentlyContinue
    # Windows limits a command line to 32767 chars (flutter.bat/cmd.exe: 8191) -> a shard's files are split
    # into chunks of <= $MaxCmdChars and run one after another in the same shard root (same isolation).
    $chunks = @(); $cur = @(); $len = 0
    foreach ($f in $b.Files) {
      if ($len + $f.Length + 3 -gt $MaxCmdChars -and $cur.Count -gt 0) { $chunks += ,$cur; $cur = @(); $len = 0 }
      $cur += $f; $len += $f.Length + 3
    }
    if ($cur.Count -gt 0) { $chunks += ,$cur }
    for ($ci = 0; $ci -lt $chunks.Count; $ci++) { $chunks[$ci] | Set-Content (Join-Path $logDir ("{0}.c{1}.files.txt" -f $b.Name, ($ci + 1))) -Encoding utf8 }
    $conc = if ($b.Seq) { 1 } else { $Concurrency }
    $cmd = @"
`$env:TEMP='$root\_tmp'; `$env:TMP='$root\_tmp'; `$env:TMPDIR='$root\_tmp'
`$env:FLUTTER_ROOT='$flutterRoot'
`$env:PATH = `$env:PATH + ';$flutterRoot\bin\mingit\cmd'
Set-Location '$root'
`$ErrorActionPreference='Continue'
`$worst = 0
for (`$i = 1; `$i -le $($chunks.Count); `$i++) {
  `$files = @(Get-Content ('$logDir\$($b.Name).c' + `$i + '.files.txt') | Where-Object { `$_ })
  `$sw=[Diagnostics.Stopwatch]::StartNew()
  `$log = '$logDir\$($b.Name).c' + `$i + '.log'
  & '$dartExe' --packages='$flutterRoot\packages\flutter_tools\.dart_tool\package_config.json' '$flutterRoot\bin\cache\flutter_tools.snapshot' test @files -r compact --no-pub --concurrency=$conc --file-reporter ('json:$logDir\$($b.Name).c' + `$i + '.json') 2>&1 | ForEach-Object { `$_.ToString() } | Set-Content `$log -Encoding UTF8
  `$ec = `$LASTEXITCODE
  Add-Content `$log ('[chunk-wall-seconds] ' + [int]`$sw.Elapsed.TotalSeconds + ' exit=' + `$ec)
  if (`$ec -gt `$worst) { `$worst = `$ec }
}
exit `$worst
"@
    $cf = Join-Path $logDir "$($b.Name).cmd.ps1"; $cmd | Set-Content $cf -Encoding UTF8
    $p = Start-Process $psHost -ArgumentList @('-NoProfile', '-File', $cf) -PassThru -WindowStyle Hidden
    $procs += [pscustomobject]@{ Name = $b.Name; Proc = $p; Files = $b.Files; Root = $root; Chunks = $chunks.Count }
    Start-Sleep -Milliseconds 1500   # stagger start-up a little; isolation does not depend on it
  }
  $procs | ForEach-Object { $_.Proc.WaitForExit() }
  $wall = $runSw.Elapsed.TotalSeconds

  # ---------- 6. merge --------------------------------------------------------
  $tp = 0; $ts = 0; $tf = 0; $failFiles = New-Object System.Collections.Generic.SortedSet[string]
  $rows = @(); $bad183 = 0
  foreach ($r in $procs) {
    $p = 0; $s = 0; $f = 0; $swall = 0; $txtAll = ''
    for ($ci = 1; $ci -le $r.Chunks; $ci++) {
      $log = Join-Path $logDir ("{0}.c{1}.log" -f $r.Name, $ci)
      $txt = Get-Content $log -Raw -ErrorAction SilentlyContinue; if (-not $txt) { $txt = '' }
      $txtAll += $txt
      $last = $null
      foreach ($m in [regex]::Matches($txt, '\+(\d+)(?: ~(\d+))?(?: -(\d+))?: ')) { $last = $m }
      $cp = 0; $cs = 0; $cf = 0
      if ($last) { $cp = [int]$last.Groups[1].Value; if ($last.Groups[2].Success) { $cs = [int]$last.Groups[2].Value }; if ($last.Groups[3].Success) { $cf = [int]$last.Groups[3].Value } }
      $p += $cp; $s += $cs; $f += $cf
      if ($txt -match 'chunk-wall-seconds\] (\d+) exit=(-?\d+)') { $swall += [int]$Matches[1]; $cex = [int]$Matches[2] } else { $cex = -1 }
      $jp = Join-Path $logDir ("{0}.c{1}.json" -f $r.Name, $ci)
      if (Test-Path $jp) {
        $suites = @{}; $tests = @{}
        foreach ($line in [IO.File]::ReadLines($jp)) {
          if ($line.Length -lt 10 -or $line[0] -ne '{') { continue }
          if ($line.Contains('"type":"suite"')) { $mm = [regex]::Match($line, '"suite":\{"id":(\d+),"platform":"[^"]*","path":"((?:[^"\\]|\\.)*)"'); if ($mm.Success) { $suites[$mm.Groups[1].Value] = ($mm.Groups[2].Value -replace '\\\\','/') } }
          elseif ($line.Contains('"type":"testStart"')) { $mm = [regex]::Match($line, '"test":\{"id":(\d+),.*?"suiteID":(\d+)'); if ($mm.Success) { $tests[$mm.Groups[1].Value] = $mm.Groups[2].Value } }
          elseif ($line.Contains('"type":"testDone"') -and $line -match '"result":"(error|failure)"' -and $line.Contains('"hidden":false')) {
            $mm = [regex]::Match($line, '"testID":(\d+)'); $sid = $tests[$mm.Groups[1].Value]
            if ($sid -and $suites.ContainsKey($sid)) { [void]$failFiles.Add(($suites[$sid] -replace '\\','/' -replace [regex]::Escape(($r.Root -replace '\\','/') + '/'), '')) }
          }
        }
      }
      if ($cex -ne 0 -and $cf -eq 0) {  # crashed / failed to load: no per-test failure counted
        foreach ($x in $r.Files) { if ($txt.Contains($x)) { [void]$failFiles.Add($x) } }
      }
    }
    if ($txtAll -match 'errno = 183|PathExistsException|Cannot copy file') { $bad183++ }
    $tp += $p; $ts += $s; $tf += $f
    $ec = if ($r.Proc.HasExited) { $r.Proc.ExitCode } else { -1 }
    $rows += [pscustomobject]@{ shard = $r.Name; files = $r.Files.Count; chunks = $r.Chunks; passed = $p; skipped = $s; failed = $f; exit = $ec; seconds = $swall }
  }
  $summary = [ordered]@{
    mode = $mode; stamp = $stamp; shards = $procs.Count; perShardConcurrency = $Concurrency; files = $sel.Count
    passed = $tp; skipped = $ts; failed = $tf; wallSeconds = [int]$wall
    sqlite_or_errno183_mentions = $bad183
    anyShardNonZero = [bool](@($rows | Where-Object { $_.exit -ne 0 }).Count)
    failingFiles = @($failFiles); perShard = $rows
  }
  ($summary | ConvertTo-Json -Depth 5) | Set-Content (Join-Path $logDir 'summary.json') -Encoding utf8
  $failFiles | Set-Content (Join-Path $logDir 'failing_files.txt') -Encoding utf8
  $rows | Format-Table -AutoSize | Out-String | Write-Host
  Write-Host ("TOTAL passed={0} skipped={1} failed={2} wall={3}s  errno183/sqlite-mentions={4}" -f $tp, $ts, $tf, [int]$wall, $bad183)
  Write-Host "logs: $logDir"
  if ($failFiles.Count -gt 0) { Write-Host 'FAILING FILES:'; $failFiles | ForEach-Object { "  $_" } }

  # ---------- 7. cleanup junctions (unlink only, never recurse into targets) -
  foreach ($r in $procs) {
    foreach ($e in Get-ChildItem -LiteralPath $r.Root -Force -Directory -ErrorAction SilentlyContinue) {
      if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($e.FullName) }
    }
    Remove-Item -LiteralPath $r.Root -Recurse -Force -ErrorAction SilentlyContinue
  }
  Remove-Item -LiteralPath $runWork -Force -ErrorAction SilentlyContinue
  if ($tf -gt 0 -or $summary.anyShardNonZero) { exit 1 } else { exit 0 }
} finally { if ($got) { try { $mutex.ReleaseMutex() } catch {} } }





