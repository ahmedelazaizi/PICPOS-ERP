# PicPos clean-install test, phase A (network disabled). PowerShell 5.1 compatible.
# Runs inside Windows Sandbox via LogonCommand. In: C:\in (read-only)  Out: C:\out (rw)
$ErrorActionPreference = 'Continue'
$out = 'C:\out'
New-Item -ItemType Directory -Force "$out\shots","$out\flags","$out\logs" | Out-Null
Start-Transcript -Path "$out\transcript.txt" -Force | Out-Null
$results = [ordered]@{}
$script:shotN = 0
function Log($m){ ('{0:HH:mm:ss} {1}' -f (Get-Date), $m) | Out-File "$out\steps.log" -Append -Encoding utf8 }
function Res($k,$v){ $results[$k] = $v; Log "$k = $v" }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Shot($name){
  try {
    $script:shotN++
    $b = [Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Left, $b.Top, 0, 0, $bmp.Size)
    $f = '{0}\shots\{1:D2}_{2}.png' -f $out, $script:shotN, $name
    $bmp.Save($f, [Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()
    Log "shot $f"
  } catch { Log "shot FAIL $name : $_" }
}
function Dump($file, $scriptblock){ try { & $scriptblock | Out-File "$out\$file" -Encoding utf8 -Width 250 } catch { "ERR $_" | Out-File "$out\$file" } }
function Collect($tag){
  $dst = "$out\logs\$tag"; New-Item -ItemType Directory -Force $dst | Out-Null
  $docs = [Environment]::GetFolderPath('MyDocuments')
  Get-ChildItem $docs -Force -ErrorAction SilentlyContinue | Select Name,Length,LastWriteTime | Out-File "$dst\documents_listing.txt" -Width 250
  Get-ChildItem $docs -Filter 'picpos_*.txt' -ErrorAction SilentlyContinue | Copy-Item -Destination $dst -Force
  foreach($p in @("$env:TEMP\picpos_startup_log.txt","C:\Program Files\PicPos\picpos_startup_log.txt")){
    if(Test-Path $p){ Copy-Item $p ("$dst\" + ($p -replace '[:\\ ]','_')) -Force }
  }
  if(Test-Path "$env:APPDATA\PicPos"){ Copy-Item "$env:APPDATA\PicPos" "$dst\appdata" -Recurse -Force -ErrorAction SilentlyContinue }
}
function Aclas-Load($dll){
  # Loaded in a CHILD powershell so the DLL is not left locked in this process (it would block uninstall cleanup).
  $cmd = '$ErrorActionPreference="Stop"; Add-Type -Namespace W -Name N -MemberDefinition ''[DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] public static extern IntPtr LoadLibrary(string f); [DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint m);''; [W.N]::SetErrorMode(0x8001) | Out-Null; $h=[W.N]::LoadLibrary(''' + $dll + '''); $e=[Runtime.InteropServices.Marshal]::GetLastWin32Error(); "handle=$h lasterror=$e"'
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd
}
$installer = (Get-ChildItem C:\in -Filter 'PicPos-Setup-*.exe' | Select -First 1)
$exp = Get-Content C:\in\expected.json -Raw | ConvertFrom-Json
$appDir = 'C:\Program Files\PicPos'
$exe = "$appDir\PicPos.exe"
$docs = [Environment]::GetFolderPath('MyDocuments')

try {
# ---- 1 baseline
Shot 'desktop_baseline'
Dump 'baseline_os.txt' { Get-CimInstance Win32_OperatingSystem | Select Caption,Version,BuildNumber; $PSVersionTable | Out-String; whoami; whoami /groups }
Dump 'baseline_vc.txt' {
  foreach($f in 'vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll'){ "$f : " + (Test-Path "C:\Windows\System32\$f") }
  Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue | Out-String }
$vcBefore = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue).Installed
Res 'vc_installed_before' "$vcBefore"
Dump 'baseline_processes.txt' { Get-Process | Select Id,ProcessName | Sort ProcessName }
Dump 'baseline_listen.txt' { Get-NetTCPConnection -State Listen | Select LocalAddress,LocalPort,OwningProcess | Sort LocalPort }
Dump 'baseline_cmdkey.txt' { cmdkey /list }
Dump 'net_check.txt' { Test-Connection 8.8.8.8 -Count 1 -Quiet; 'online-check done' }

# ---- 2 integrity
$sha = (Get-FileHash -Algorithm SHA256 $installer.FullName).Hash
Res 'installer_sha256' $sha
Res 'installer_sha_matches_expected' ($sha -eq $exp.installerSha256)
$sig = Get-AuthenticodeSignature $installer.FullName
Res 'installer_signature' "$($sig.Status)"

# ---- 3 silent install
Shot 'before_install'
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process -FilePath $installer.FullName -Wait -PassThru -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-','/COMPONENTS="app"','/TASKS="desktopicon"','/LOG="C:\out\setup.log"'
Res 'install_exit' $p.ExitCode
Res 'install_seconds' ([int]$sw.Elapsed.TotalSeconds)
Shot 'after_install'
Res 'exe_present' (Test-Path $exe)
# file compare
$miss = @(); $diff = @()
foreach($f in $exp.files){
  $t = Join-Path $appDir $f.path
  if(-not (Test-Path $t)){ $miss += $f.path } elseif((Get-FileHash -Algorithm SHA256 $t).Hash -ne $f.sha256){ $diff += $f.path }
}
$installed = @(Get-ChildItem $appDir -Recurse -File -ErrorAction SilentlyContinue)
Res 'files_expected' $exp.files.Count
Res 'files_installed_incl_unins' $installed.Count
Res 'files_missing' ($miss -join ';')
Res 'files_hash_differ' ($diff -join ';')
Dump 'install_listing.txt' { Get-ChildItem $appDir -Recurse -File | Select FullName,Length }
# sqlcipher
$sd = Join-Path $appDir 'sqlite3.dll'
if(Test-Path $sd){
  $bytes = [IO.File]::ReadAllBytes($sd)
  $txt = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
  Res 'sqlite3_size' $bytes.Length
  Res 'sqlite3_has_sqlcipher_marker' ($txt.IndexOf('sqlcipher', [StringComparison]::OrdinalIgnoreCase) -ge 0)
}
# vc
$vcAfter = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue).Installed
Res 'vc_installed_after' "$vcAfter"
Res 'vcruntime_files' ((@('vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll') | % { "$_=" + (Test-Path "C:\Windows\System32\$_") }) -join ',')
Dump 'vc_in_setuplog.txt' { Select-String -Path C:\out\setup.log -Pattern 'vc_redist|VC\+\+|redist|Runtimes' | % Line }
Dump 'setup_log_errors.txt' { Select-String -Path C:\out\setup.log -Pattern 'error|fail|exception' -CaseSensitive:$false | % Line }
# uninstall key
$uk = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue | Get-ItemProperty | ? { $_.DisplayName -like '*PicPos*' }
Res 'uninstall_key' (($uk | % { "$($_.DisplayName) v$($_.DisplayVersion) pub=$($_.Publisher)" }) -join '|')
Dump 'shortcuts.txt' {
  Get-ChildItem 'C:\Users\Public\Desktop','C:\ProgramData\Microsoft\Windows\Start Menu\Programs',"$env:USERPROFILE\Desktop","$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Recurse -Filter '*PicPos*' -ErrorAction SilentlyContinue | Select FullName }
# fonts in bundle
Dump 'bundle_fonts.txt' { Get-ChildItem "$appDir\data\flutter_assets\assets\fonts" -ErrorAction SilentlyContinue | Select Name,Length }
# imports / aclas
$ac = Get-ChildItem $appDir -Recurse -Filter 'AclasSDK.dll' -ErrorAction SilentlyContinue | Select -First 1
if($ac){ Dump 'aclas_load.txt' { Aclas-Load $ac.FullName }; Res 'aclas_load' ((Get-Content "$out\aclas_load.txt") -join ' ') } else { Res 'aclas_load' 'AclasSDK.dll not found' }
$pd = Get-ChildItem $appDir -Recurse -Filter 'pdfium.dll' | Select -First 1
if($pd){ Dump 'pdfium_load.txt' { Aclas-Load $pd.FullName } }

# ---- 4 first launch
Dump 'cmdkey_before_run.txt' { cmdkey /list }
$so = "$out\stdout.txt"; $se = "$out\stderr.txt"
$app = Start-Process -FilePath $exe -WorkingDirectory $appDir -RedirectStandardOutput $so -RedirectStandardError $se -PassThru
Res 'app_pid' $app.Id
$t0 = Get-Date; $title = ''
while(((Get-Date)-$t0).TotalSeconds -lt 120){
  $app.Refresh()
  if($app.HasExited){ break }
  if($app.MainWindowHandle -ne 0){ $title = $app.MainWindowTitle; break }
  Start-Sleep -Seconds 2
}
Res 'window_seconds' ([int]((Get-Date)-$t0).TotalSeconds)
Res 'window_title' $title
Res 'app_exited_early' $app.HasExited
foreach($s in 10,20,30){ Start-Sleep -Seconds $s; Shot "first_run_t$s" }
Start-Sleep -Seconds 20; Shot 'first_run_t80'
Dump 'process_state.txt' { Get-Process PicPos -ErrorAction SilentlyContinue | Select Id,WS,CPU,MainWindowTitle,Responding }
Dump 'windows_visible.txt' { Get-Process | ? { $_.MainWindowHandle -ne 0 } | Select Id,ProcessName,MainWindowTitle }
Dump 'listen_after_launch.txt' { Get-NetTCPConnection -State Listen | Select LocalAddress,LocalPort,OwningProcess | Sort LocalPort; "--- PicPos-owned:"; Get-NetTCPConnection -OwningProcess $app.Id -ErrorAction SilentlyContinue | Select LocalAddress,LocalPort,State,RemoteAddress }
$l8080 = @(Get-NetTCPConnection -State Listen -LocalPort 8080 -ErrorAction SilentlyContinue).Count
Res 'listening_8080' $l8080
Res 'picpos_listening_ports' ((Get-NetTCPConnection -State Listen -OwningProcess $app.Id -ErrorAction SilentlyContinue | % LocalPort) -join ',')
Collect 'run1'
# db header (16 bytes only)
$db = Join-Path $docs 'picpos_unified.db'
if(Test-Path $db){
  $fs = [IO.File]::Open($db,'Open','Read','ReadWrite'); $buf = New-Object byte[] 16; $null = $fs.Read($buf,0,16); $fs.Close()
  $hdr = [Text.Encoding]::ASCII.GetString($buf)
  Res 'db_exists' $true; Res 'db_size' (Get-Item $db).Length
  Res 'db_header_is_plain_sqlite' ($hdr -like 'SQLite format 3*')
  ('first16hex=' + (($buf | % { $_.ToString('X2') }) -join ' ')) | Out-File "$out\db_header.txt"
} else { Res 'db_exists' $false }
Res 'keyinfo_exists' (Test-Path (Join-Path $docs 'picpos_unified.db.keyinfo.json'))
Dump 'cmdkey_after_run.txt' { cmdkey /list }
# ---- 7 second instance
$p2 = Start-Process -FilePath $exe -WorkingDirectory $appDir -PassThru
Start-Sleep -Seconds 12; Shot 'second_instance'
$p2.Refresh(); Res 'second_instance_exited' $p2.HasExited
Dump 'second_instance_windows.txt' { Get-Process | ? { $_.MainWindowHandle -ne 0 } | Select Id,ProcessName,MainWindowTitle }
if(-not $p2.HasExited){ Stop-Process -Id $p2.Id -Force -ErrorAction SilentlyContinue }
# ---- 9 close
$app.Refresh()
if(-not $app.HasExited){
  $null = $app.CloseMainWindow(); Start-Sleep -Seconds 4; Shot 'close_dialog'
  Start-Sleep -Seconds 20; $app.Refresh()
  Res 'closed_without_confirmation' $app.HasExited
  if(-not $app.HasExited){ Stop-Process -Id $app.Id -Force; Start-Sleep -Seconds 3 }
}
Collect 'run1_after_close'
Dump 'stdout_tail.txt' { Get-Content $so -Tail 400 -ErrorAction SilentlyContinue }
# ---- 10 relaunch
Remove-Item "$out\stdout2.txt","$out\stderr2.txt" -ErrorAction SilentlyContinue
$app2 = Start-Process -FilePath $exe -WorkingDirectory $appDir -RedirectStandardOutput "$out\stdout2.txt" -RedirectStandardError "$out\stderr2.txt" -PassThru
Start-Sleep -Seconds 45; Shot 'relaunch'
$app2.Refresh(); Res 'relaunch_alive' (-not $app2.HasExited); Res 'relaunch_title' $app2.MainWindowTitle
Collect 'run2'
if(-not $app2.HasExited){ Stop-Process -Id $app2.Id -Force; Start-Sleep -Seconds 3 }
# ---- log scan
$pat = 'FLUTTER_ERROR|PLATFORM_ERROR|Unhandled|Exception|FATAL|RECONCILE-FAIL|SQLCipher|DbKeyBlocked'
$ok  = 'Standalone mode|\[TRIAL\]|\[EDITION\]|Post-seed verify OK|RECONCILE-OK'
$all = @("$out\stdout.txt","$out\stdout2.txt","$out\stderr.txt","$out\stderr2.txt") + @(Get-ChildItem "$out\logs" -Recurse -File -Filter '*.txt' | % FullName)
Dump 'log_scan_errors.txt' { Select-String -Path $all -Pattern $pat -ErrorAction SilentlyContinue | % { "$($_.Filename):$($_.LineNumber): $($_.Line)" } }
Dump 'log_scan_expected.txt' { Select-String -Path $all -Pattern $ok -ErrorAction SilentlyContinue | % { "$($_.Filename):$($_.LineNumber): $($_.Line)" } }
Res 'stderr_bytes' ((Get-Item "$out\stderr.txt" -ErrorAction SilentlyContinue).Length)
Res 'stderr2_bytes' ((Get-Item "$out\stderr2.txt" -ErrorAction SilentlyContinue).Length)

# ---- 11 uninstall
$un = Join-Path $appDir 'unins000.exe'
$pu = Start-Process -FilePath $un -Wait -PassThru -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/LOG="C:\out\uninstall.log"'
Res 'uninstall_exit' $pu.ExitCode
Start-Sleep -Seconds 3; Shot 'after_uninstall'
Res 'appdir_removed' (-not (Test-Path $appDir))
Dump 'post_uninstall.txt' {
  "ProgramFiles\PicPos exists: " + (Test-Path $appDir)
  if(Test-Path $appDir){ Get-ChildItem $appDir -Recurse -Force | Select FullName,Length }
  "--- uninstall key:"; Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue | Get-ItemProperty | ? { $_.DisplayName -like '*PicPos*' } | Select DisplayName
  "--- shortcuts:"; Get-ChildItem 'C:\Users\Public\Desktop','C:\ProgramData\Microsoft\Windows\Start Menu\Programs',"$env:USERPROFILE\Desktop","$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Recurse -Filter '*PicPos*' -ErrorAction SilentlyContinue | Select FullName
  "--- Documents leftovers:"; Get-ChildItem $docs -Force | Select Name,Length
  "--- AppData leftovers:"; Get-ChildItem "$env:APPDATA\PicPos","$env:LOCALAPPDATA\PicPos" -Recurse -Force -ErrorAction SilentlyContinue | Select FullName
  "--- cmdkey:"; cmdkey /list
  "--- processes:"; Get-Process PicPos -ErrorAction SilentlyContinue | Select Id }
Dump 'defender.txt' { Get-MpThreatDetection -ErrorAction SilentlyContinue | Select ThreatID,Resources,InitialDetectionTime | Out-String; 'MpThreat query done' }
} catch { Log "SCRIPT EXCEPTION: $_"; Res 'script_exception' "$_" }
$results | ConvertTo-Json -Depth 4 | Out-File "$out\summary.json" -Encoding utf8
Stop-Transcript | Out-Null
'done' | Out-File "$out\done.txt"

