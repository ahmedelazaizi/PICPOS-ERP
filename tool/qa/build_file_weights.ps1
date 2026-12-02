<# Builds D:\qa\logs\sharded_file_weights.json (seconds of wall time per test file) from the json reporter files of
   previous sharded runs, so the next run balances shards by REAL duration instead of file size.
   usage: powershell -File tool\qa\build_file_weights.ps1 D:\qa\logs\sharded_2026...  [more dirs] #>
param([Parameter(Mandatory=$true,Position=0)][string[]]$Dirs, [Parameter(Position=99)][string]$Out = 'D:\qa\logs\sharded_file_weights.json')
$acc = @{}
foreach ($d in $Dirs) { foreach ($jp in Get-ChildItem $d -Filter '*.json' | Where-Object { $_.Name -match '\.c\d+\.json$' }) {
  $suites=@{}; $first=@{}; $last=@{}; $tests=@{}
  foreach ($line in [IO.File]::ReadLines($jp.FullName)) {
    if ($line.Length -lt 10 -or $line[0] -ne '{') { continue }
    $tm = [regex]::Match($line, '"time":(\d+)'); if (-not $tm.Success) { continue }; $time = [double]$tm.Groups[1].Value
    if ($line.Contains('"type":"suite"')) { $mm=[regex]::Match($line,'"suite":\{"id":(\d+),"platform":"[^"]*","path":"((?:[^"\\]|\\.)*)"'); if($mm.Success){ $suites[$mm.Groups[1].Value]=$mm.Groups[2].Value } }
    elseif ($line.Contains('"type":"testStart"')) { $mm=[regex]::Match($line,'"test":\{"id":(\d+),.*?"suiteID":(\d+)'); if($mm.Success){ $sid=$mm.Groups[2].Value; $tests[$mm.Groups[1].Value]=$sid; if(-not $first.ContainsKey($sid)){ $first[$sid]=$time }; $last[$sid]=$time } }
    elseif ($line.Contains('"type":"testDone"')) { $mm=[regex]::Match($line,'"testID":(\d+)'); $sid=$tests[$mm.Groups[1].Value]; if($sid){ $last[$sid]=$time } }
  }
  foreach ($sid in $suites.Keys) { if ($first.ContainsKey($sid)) {
    $path = ($suites[$sid] -replace '\\\\','/' -replace '\\','/'); $i = $path.IndexOf('/test/'); if ($i -lt 0) { continue }; $rel = $path.Substring($i + 1)
    $sec = [Math]::Max(0.2, ($last[$sid] - $first[$sid]) / 1000.0)
    if (-not $acc.ContainsKey($rel) -or $acc[$rel] -lt $sec) { $acc[$rel] = [Math]::Round($sec, 2) } } }
} }
$acc | ConvertTo-Json | Set-Content $Out -Encoding UTF8
"files with weights: $($acc.Count) -> $Out"

