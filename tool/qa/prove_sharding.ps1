# Proof experiment: 1 process vs K shards on the same subset, 3 repeats. Holds the global lock ONCE.
param([int]$K = 3, [int]$Repeats = 3)
$ErrorActionPreference = 'Continue'
$repo = 'D:\PICPOS-ERP'; Set-Location $repo
$out = 'D:\qa\logs\shardproof'; New-Item -ItemType Directory -Force $out | Out-Null
$struct = @(git ls-files 'test/structural/*_test.dart')
$unit = @(git ls-files 'test/unit/*_test.dart' | Sort-Object); $i = 0
$pick = $unit | Where-Object { ($script:i++ % 4) -eq 0 } | Select-Object -First 200
$files = $struct + $pick
$files | Set-Content "$out\subset.txt"
"subset files: $($files.Count)" | Tee-Object "$out\proof.log" -Append
$m = New-Object Threading.Mutex($false, 'Global\PicposFlutterSerial')
try { $got = $m.WaitOne([TimeSpan]::FromHours(5)) } catch [Threading.AbandonedMutexException] { $got = $true }
try {
  "lock acquired $(Get-Date)" | Tee-Object "$out\proof.log" -Append
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $fr = Split-Path (Split-Path (Get-Command flutter).Source); $env:FLUTTER_ROOT = $fr; $env:PATH += ";$fr\bin\mingit\cmd"
  & "$fr\bin\cache\dart-sdk\bin\dart.exe" --packages="$fr\packages\flutter_tools\.dart_tool\package_config.json" "$fr\bin\cache\flutter_tools.snapshot" test @files -r compact 2>&1 | ForEach-Object { $_.ToString() } | Set-Content "$out\single.log" -Encoding UTF8
  "SINGLE wall=$([int]$sw.Elapsed.TotalSeconds)s exit=$LASTEXITCODE" | Tee-Object "$out\proof.log" -Append
  (Select-String -Path "$out\single.log" -Pattern '\+\d+' | Select-Object -Last 1).Line | Tee-Object "$out\proof.log" -Append
  for ($r = 1; $r -le $Repeats; $r++) {
    $sw.Restart()
    & powershell -NoProfile -File "$repo\tool\qa\run_suite_sharded.ps1" -Shards $K -FileList "$out\subset.txt" -NoLock *> "$out\sharded_run$r.log"
    "SHARDED K=$K run$r wall=$([int]$sw.Elapsed.TotalSeconds)s exit=$LASTEXITCODE" | Tee-Object "$out\proof.log" -Append
    (Select-String -Path "$out\sharded_run$r.log" -Pattern '^TOTAL').Line | Tee-Object "$out\proof.log" -Append
  }
  "DONE $(Get-Date)" | Tee-Object "$out\proof.log" -Append
} finally { if ($got) { try { $m.ReleaseMutex() } catch {} } }

