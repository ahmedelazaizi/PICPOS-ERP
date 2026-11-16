[CmdletBinding()]
param([Parameter(Mandatory)][string]$Serial,
  [string[]]$Journeys=@('cash','card','click','transfer','mixed','return','arabic'),
  [string]$RunDir=('D:\qa\phone_auto\' + (Get-Date -Format yyyyMMdd_HHmmss) + '_' + [guid]::NewGuid().ToString('N').Substring(0,6)),
  [string]$HostJson, [switch]$ResumeHost, [switch]$BuildOnly, [switch]$SkipBuild,
  [switch]$DeviceAvailable,
  [string]$Adb='D:\dev-cache\android-sdk\platform-tools\adb.exe',
  [string]$Psql='C:\Program Files\PostgreSQL\18\bin\psql.exe',
  [int]$TimeoutSeconds=900)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\ui.ps1"
. "$PSScriptRoot\device_artifacts.ps1"
. "$PSScriptRoot\host_offer.ps1"
. "$PSScriptRoot\flutter_command.ps1"
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$selected=@($Journeys | ForEach-Object { $_.Split(',') } | Select-Object -Unique)
$allowed=@('cash','card','click','transfer','mixed','return','arabic','warehouse','van')
if (!$selected.Count -or @($selected | Where-Object { $_ -notin $allowed }).Count) { throw "Journeys: $($allowed -join ',')" }
if ('return' -in $selected -and 'cash' -notin $selected) { throw 'return requires cash in the same run' }
$vanOnly='van' -in $selected
if ($vanOnly -and $selected.Count -ne 1) { throw 'Run van separately: its cloud host and LAN host share the global serial lock.' }
$port=$(if ($vanOnly) { '18080' } else { '18443' })
$stopName=$(if ($vanOnly) { 'cloud-stop' } else { 'stop' })
if (!$BuildOnly -and !$DeviceAvailable) { throw 'Phone is reserved: pass -DeviceAvailable only after the owner releases it.' }
if (Test-Path $RunDir) { throw "RunDir already exists; refusing to mix evidence: $RunDir" }
New-Item -ItemType Directory -Path $RunDir -Force | Out-Null
$apps=@()
if (!$vanOnly -and @($selected | Where-Object { $_ -ne 'warehouse' }).Count) {
  $apps+=@{kind='pos'; package='mobile_pos'; id='com.picpos.pos'; journeys=@($selected | Where-Object { $_ -ne 'warehouse' })}
}
if ('warehouse' -in $selected) {
  $apps+=@{kind='warehouse'; package='mobile_warehouse'; id='com.picpos.warehouse'; journeys=@('warehouse')}
}
if ($vanOnly) {
  $apps+=@{kind='van'; package='mobile'; id='com.picpos.picpos_van'; journeys=@('van')}
}
$table=[Collections.Generic.List[object]]::new()
$hostProcess=$null; $hostDir=$null; $marker=$null; $reverseAdded=$false; $activePackage=$null
try {
  foreach ($app in $apps) {
    if (!$SkipBuild) {
      Push-Location (Join-Path $root $app.package)
      try {
        $buildExit=Invoke-SerializedFlutterCommand -Arguments @('flutter','build','apk','--debug','--target',
          'integration_test/phone_auto_test.dart','--dart-define=INTEGRATION_TEST_SHOULD_REPORT_RESULTS_TO_NATIVE=false') -LogPath (Join-Path $RunDir "$($app.kind)-build.log")
        if ($buildExit -ne 0) { throw "Build $($app.kind) [exit code: $buildExit]" }
      } finally { Pop-Location }
    }
    $app.apk=Join-Path $root "$($app.package)\build\app\outputs\flutter-apk\app-debug.apk"
    if (!(Test-Path $app.apk)) { throw "Missing APK: $($app.apk)" }
    Get-FileHash -Algorithm SHA256 $app.apk | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $RunDir "$($app.kind)-apk.json")
    $table.Add([pscustomobject]@{Journey="$($app.kind)-build";Status=$(if ($SkipBuild) {'REUSED'} else {'PASS'});Detail=$app.apk})
  }
  if (!$BuildOnly) {
    Invoke-QaSql -Query 'SELECT 1' -Psql $Psql | Out-Null
    Initialize-PhoneUi -Serial $Serial -RunDir $RunDir -Adb $Adb -DeviceAvailable
    if ((Invoke-PhoneAdb -Arguments @('get-state')).Trim() -ne 'device') { throw 'Device is not ready' }
    # Never clear logcat, app data, owner settings, or somebody else's reverse mappings.
    $reverses=Invoke-PhoneAdb -Arguments @('reverse','--list')
    if ($reverses -match "tcp:$port\s+(?!tcp:$port(?:\s|$))") { throw "Conflicting reverse for $port" }
    if ($reverses -notmatch "tcp:$port\s+tcp:$port(?:\s|$)") {
      Invoke-PhoneAdb -Arguments @('reverse',"tcp:$port","tcp:$port") | Out-Null
      $reverseAdded=$true
    }
    $marker=New-PhoneLogMarker
    if (!$HostJson) {
      # The dedicated DB must already exist; no CREATE/DROP/RESET is automated.
      $hostDir='D:\qa\phone-tmp\auto_' + [guid]::NewGuid().ToString('N')
      New-Item -ItemType Directory -Force -Path $hostDir | Out-Null
      $HostJson=Join-Path $hostDir $(if ($vanOnly) { 'cloud.json' } else { 'host.json' })
      $hostArgs=@('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSScriptRoot\start_auto_host.ps1`"",
        '-DataDir',"`"$hostDir`"",'-LogPath',"`"$(Join-Path $RunDir 'host.log')`"",'-Kind',$apps[0].kind)
      if ($ResumeHost) { $hostArgs+='-Resume' }
      $hostProcess=Start-Process -FilePath powershell.exe -ArgumentList $hostArgs -PassThru
      @{pid=$hostProcess.Id; dataDir=$hostDir} | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $RunDir 'host-process.json')
    }
    $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
    while (!(Test-Path $HostJson)) {
      if ($hostProcess -and $hostProcess.HasExited) { throw "Host [exit code: $($hostProcess.ExitCode)]; see host.log" }
      if ((Get-Date) -gt $deadline) { throw 'Host readiness timed out (possibly waiting for global Flutter lock)' }
      Start-Sleep -Milliseconds 500
    }
    $afterInvoiceId=0L
    if (!$vanOnly) { $afterInvoiceId=[long](Invoke-QaSql -Query 'SELECT coalesce(max(id),0) FROM sales_invoices' -Psql $Psql) }
    $hostInfo=Read-PhoneHostOffer -Path $HostJson -Kind $apps[0].kind
    foreach ($app in $apps) {
      # Request a fresh one-time code AFTER the build, for each app kind.
      if ($vanOnly) {
        if (!$hostProcess -or $hostInfo.url -cne 'http://127.0.0.1:18080') { throw 'Van requires the dedicated runner-started QA cloud host' }
      } elseif ($hostInfo.database -cne 'picpos_qa_phoneauto' -or $hostInfo.url -cne 'https://127.0.0.1:18443') { throw 'Non-QA host descriptor refused' }
      $controlDir=Split-Path $HostJson -Parent
      $previousCode=''
      if ($vanOnly) { $previousCode=$hostInfo.repCode }
      elseif ($hostInfo.codes.PSObject.Properties[$app.kind]) { $previousCode=$hostInfo.codes.($app.kind) }
      Set-Content -NoNewline -Encoding ascii -Path (Join-Path $controlDir 'kind') -Value $app.kind
      Set-Content -Encoding ascii -Path (Join-Path $controlDir $(if ($vanOnly) { 'cloud-issue' } else { 'issue' })) -Value 'refresh'
      $hostInfo=Read-PhoneHostOffer -Path $HostJson -Kind $app.kind -PreviousCode $previousCode
      $code=$(if ($vanOnly) { $hostInfo.repCode } else { $hostInfo.codes.($app.kind) })
      if (!$code) { throw "Missing pairing code for $($app.kind)" }
      $config=@{database='picpos_qa_phoneauto';kind=$app.kind;url=$hostInfo.url;
        code=$code;journeys=$app.journeys}
      if (!$vanOnly) { $config.fingerprint=$hostInfo.fingerprint }
      $configPath=Join-Path $RunDir "$($app.kind)-config.json"
      # JSON must be BOM-free for Dart jsonDecode.
      [IO.File]::WriteAllText($configPath,($config | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
      Invoke-PhoneAdb -Arguments @('install','-r',$app.apk) | Out-File -Encoding utf8 (Join-Path $RunDir "$($app.kind)-install.log")
      Invoke-PhoneAdb -Arguments @('shell','am','force-stop',$app.id) | Out-Null
      Invoke-PhoneAdb -Arguments @('push',$configPath,'/data/local/tmp/phone_auto_config.json') | Out-Null
      Invoke-PhoneAdb -Arguments @('shell','run-as',$app.id,'mkdir','-p','cache/phone_auto') | Out-Null
      # Verify exact isolated target before removing old test artifacts only.
      $cache=(Invoke-PhoneAdb -Arguments @('shell','run-as',$app.id,'pwd')).Trim() + '/cache/phone_auto'
      if ($cache -notin @("/data/user/0/$($app.id)/cache/phone_auto","/data/data/$($app.id)/cache/phone_auto")) { throw "Unexpected test cache: $cache" }
      Invoke-PhoneAdb -Arguments @('shell','run-as',$app.id,'rm','-r',$cache) | Out-Null
      Invoke-PhoneAdb -Arguments @('shell','run-as',$app.id,'mkdir','-p',$cache) | Out-Null
      Invoke-PhoneAdb -Arguments @('shell','run-as',$app.id,'cp','/data/local/tmp/phone_auto_config.json','cache/phone_auto_config.json') | Out-Null
      $activePackage=$app.id
      Invoke-PhoneAdb -Arguments @('shell','am','start','-n',"$($app.id)/.MainActivity") | Out-Null
      $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
      do {
        Start-Sleep -Milliseconds 500
        # test returns 1 until completion; this is a readiness probe, not a test pass.
        & $Adb -s $Serial shell run-as $app.id test -f cache/phone_auto/done.json 2>$null
        $done=$LASTEXITCODE -eq 0
      } while (!$done -and (Get-Date) -lt $deadline)
      $artifactDir=Join-Path $RunDir $app.kind
      Export-PhoneAppArtifacts -Package $app.id -Destination $artifactDir
      if (!$done) { throw "Device $($app.kind) timed out; partial artifacts collected" }
      $framework=Get-Content -Raw -Encoding utf8 (Join-Path $artifactDir 'done.json') | ConvertFrom-Json
      $results=@(Get-Content -Raw -Encoding utf8 (Join-Path $artifactDir 'results.json') | ConvertFrom-Json)
      foreach ($row in $results) { $table.Add([pscustomobject]@{Journey=$row.journey;Status=$row.status;Detail="$($row.milliseconds) ms"}) }
      foreach ($journey in $app.journeys) {
        if ($journey -notin $results.journey) { $table.Add([pscustomobject]@{Journey=$journey;Status='FAIL';Detail='Not executed'}) }
      }
      if (!$framework.frameworkPassed) { $table.Add([pscustomobject]@{Journey="$($app.kind)-framework";Status='FAIL';Detail='Flutter assertion/layout error'}) }
      Invoke-PhoneAdb -Arguments @('shell','am','force-stop',$app.id) | Out-Null
      $activePackage=$null
    }
    & "$PSScriptRoot\assert_auto.ps1" -Journeys $selected -AfterInvoiceId $afterInvoiceId -OutputPath (Join-Path $RunDir 'sql.jsonl') -Psql $Psql |
      ForEach-Object { $table.Add([pscustomobject]@{Journey="SQL:$($_.name)";Status='PASS';Detail=$_.actual}) }
  }
} catch {
  $table.Add([pscustomobject]@{Journey='runner';Status='FAIL';Detail=$_.Exception.Message})
} finally {
  if ($activePackage) {
    try { Invoke-PhoneAdb -Arguments @('shell','am','force-stop',$activePackage) | Out-Null }
    catch { $table.Add([pscustomobject]@{Journey='cleanup-app';Status='FAIL';Detail=$_.Exception.Message}) }
  }
  if ($marker) {
    try { Save-PhoneLogTail -Marker $marker | Out-Null }
    catch { $table.Add([pscustomobject]@{Journey='logcat';Status='FAIL';Detail=$_.Exception.Message}) }
  }
  if ($reverseAdded) {
    try { Invoke-PhoneAdb -Arguments @('reverse','--remove',"tcp:$port") | Out-Null }
    catch { $table.Add([pscustomobject]@{Journey='cleanup-reverse';Status='FAIL';Detail=$_.Exception.Message}) }
  }
  if ($hostProcess) {
    Set-Content -Encoding ascii -Path (Join-Path $hostDir $stopName) -Value 'stop'
    if (!$hostProcess.WaitForExit(30000)) {
      $table.Add([pscustomobject]@{Journey='cleanup-host';Status='FAIL';Detail="PID $($hostProcess.Id) still stopping or waiting for lock; stop file is set; see host-process.json"})
    } elseif ($hostProcess.ExitCode -ne 0) {
      $table.Add([pscustomobject]@{Journey='host';Status='FAIL';Detail="Host [exit code: $($hostProcess.ExitCode)]"})
    }
  }
  $table | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 (Join-Path $RunDir 'summary.json')
  $table | Format-Table -AutoSize | Out-Host
  Write-Host "Evidence: $RunDir"
}
if (@($table | Where-Object Status -eq 'FAIL').Count) { exit 1 }
exit 0
