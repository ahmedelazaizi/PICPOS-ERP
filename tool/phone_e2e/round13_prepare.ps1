# Round 13 (HONOR) — semi-automatic prepare. Starts the LAN TLS host (+ the
# cloud and the desktop admin executor host) on the ISOLATED QA DBs at
# 127.0.0.1:55432 and PRINTS everything the round needs.
#
# It NEVER touches the phone by default: the only adb call is the read-only
# `adb devices -l`. The reverse commands are PRINTED; they run only when the
# owner has given the go-ahead and you pass -ApplyAdbReverse.
#   pwsh -File tool\phone_e2e\round13_prepare.ps1                 # hosts + print
#   pwsh -File tool\phone_e2e\round13_prepare.ps1 -ApplyAdbReverse # after the owner's signal
param([switch]$SkipAdmin, [switch]$ApplyAdbReverse,
  [string]$Serial = 'A3SQUT5530001476', [int]$ReadyTimeoutSeconds = 1800)
$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$adb = 'D:\dev-cache\android-sdk\platform-tools\adb.exe'
$psql = 'C:\Program Files\PostgreSQL\18\bin\psql.exe'
$lanDb = 'picpos_qa_phone13'; $adminDb = 'picpos_qa_phone13_admin'
$pgPort = 55432
$lanDir = 'D:\qa\phone-tmp\round13_lan'
$adminDir = 'D:\qa\phone-tmp\round13_admin_real'
$logDir = 'D:\qa\logs'
$state = 'D:\qa\phone_round13\round13_state.json'
$lanPort = 18443; $cloudPort = 18081
New-Item -ItemType Directory -Force $lanDir, $adminDir, $logDir, (Split-Path $state) | Out-Null

# 1) Guard rails: only the isolated test server and only the round-13 DBs.
$env:PGPASSWORD = 'picpos_test_only'
function Invoke-Pg([string]$Db, [string]$Sql) {
  & $psql -h 127.0.0.1 -p $pgPort -U picpos_test -d $Db -Atc $Sql
}
$probe = Invoke-Pg 'postgres' "select current_setting('port')"
if ($probe -ne "$pgPort") { throw "Expected PG on $pgPort, got '$probe' - refusing (never 5432/5433)." }
foreach ($db in $lanDb, $adminDb) {
  if ((Invoke-Pg 'postgres' "select count(*) from pg_database where datname='$db'") -ne '1') {
    throw "Database $db is missing; it must be prepared first (see .agents/qa/phone_round13_prep.md)."
  }
}
if ((Invoke-Pg $lanDb "select count(*) from settings where key='phone_qa_seeded'") -ne '1') { throw "$lanDb is not seeded" }
if ((Invoke-Pg $adminDb "select value from settings where key='admin_remote_commands_enabled'") -ne 'true') {
  throw "${adminDb}: admin_remote_commands_enabled is not 'true' (run test/phone_e2e/round13_admin_seed_test.dart)."
}

# 2) Read-only device look. No other adb command is run here by default.
'--- adb devices -l (read-only) ---'
& $adb devices -l

# 3) Clean stale readiness/stop files from a previous run of this round.
foreach ($f in "$lanDir\host.json", "$lanDir\stop", "$lanDir\issue", "$adminDir\bootstrap.json", "$adminDir\host.json",
  "$adminDir\stop", "$adminDir\cloud-stop", "$adminDir\issue") { Remove-Item $f -ErrorAction SilentlyContinue }
Set-Content "$lanDir\kind" 'pos' -Encoding ascii

function Wait-Json([string]$Path, [int]$Seconds) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    if (Test-Path $Path) { try { return (Get-Content -Raw -Encoding utf8 $Path | ConvertFrom-Json -ErrorAction Stop) } catch {} }
    Start-Sleep -Milliseconds 500
  }
  throw "Not ready in time: $Path"
}
$pids = [ordered]@{}
$psExe = (Get-Process -Id $PID).Path   # works for both pwsh and Windows PowerShell 5.1
function Start-Detached([string]$Name, [string]$Command) {
  $p = Start-Process $script:psExe -PassThru -WindowStyle Hidden -WorkingDirectory $root `
    -ArgumentList @('-NoProfile', '-Command', $Command)
  $script:pids[$Name] = $p.Id
  "started $Name pid=$($p.Id)"
}
$release = "$PSScriptRoot\serve_host_release_lock.ps1"

# 4) LAN TLS host (resume mode: DB is already seeded; no reseed).
$env:PHONE_QA_DB = $lanDb
Start-Detached 'lan' "& '$PSScriptRoot\start_auto_host.ps1' -DataDir '$lanDir' -LogPath '$logDir\phone_round13_lan.log' -Kind pos -Resume"
$lan = Wait-Json "$lanDir\host.json" $ReadyTimeoutSeconds

# 5) Cloud + desktop admin executor (admin DB = desktop side + phone_cloud schema).
$admin = $null
if (-not $SkipAdmin) {
  $env:PG_TEST_DSN = "postgres://picpos_test:picpos_test_only@127.0.0.1:$pgPort/$adminDb"
  Start-Detached 'cloud' ("& '$release' -ReadyFile '$adminDir\bootstrap.json' -LogPath '$logDir\phone_round13_cloud.log' -Exe dart " +
    "-ArgumentList @('--packages=server/.dart_tool/package_config.json','tool/phone_e2e/round13_admin_cloud.dart')")
  $null = Wait-Json "$adminDir\bootstrap.json" $ReadyTimeoutSeconds
  $env:PHONE13_ADMIN_HOST = '1'
  Start-Detached 'adminhost' ("& '$release' -ReadyFile '$adminDir\host.json' -LogPath '$logDir\phone_round13_host.log' -Exe flutter " +
    "-ArgumentList @('test','test/phone_e2e/round13_admin_host_test.dart','--no-pub','--concurrency=1','--reporter','expanded')")
  $admin = Wait-Json "$adminDir\host.json" $ReadyTimeoutSeconds
}
Remove-Item Env:PG_TEST_DSN, Env:PHONE13_ADMIN_HOST, Env:PHONE_QA_DB -ErrorAction SilentlyContinue

[pscustomobject]@{ pids = $pids; lanDir = $lanDir; adminDir = $adminDir; serial = $Serial; started = (Get-Date -Format o) } |
  ConvertTo-Json | Set-Content $state -Encoding utf8

$reverse = @("tcp:$lanPort", "tcp:$cloudPort")
if ($ApplyAdbReverse) {
  foreach ($r in $reverse) { & $adb -s $Serial reverse $r $r }
  & $adb -s $Serial reverse --list
}

@"

================ ROUND 13 READY $(Get-Date -Format s) ================
PG            : 127.0.0.1:$pgPort  LAN DB=$lanDb   Admin/Cloud DB=$adminDb
LAN host (TLS): $($lan.url)   (loopback; the phone reaches it through adb reverse)
  fingerprint : $($lan.fingerprint)
  POS pair code: $($lan.codes.pos)       (kind=pos; one-time)
  Re-issue code (needed after the 086 re-pair): pwsh -File tool\phone_e2e\round13_pair_code.ps1
LAN users     : cashier/PhoneCash#2026  advanced/PhoneAdv#2026 (has pos_discount)  manager/PhoneMgr#2026 (credit sale, returns)
                admin/PhoneAdmin#2026   [pos_price_edit = admin only]
"@
if ($admin) {
  @"
Cloud         : http://127.0.0.1:$cloudPort   (admin key: round13-qa-only-admin-key)
Admin pairing : url=$($admin.url)  code=$($admin.code)  (user admin / PhoneAdmin#2026; mobile PIN is chosen on the phone)
  desktop signing-key fingerprint: $($admin.fingerprint)
  QR JSON (paste via 'adb shell sh' file, see prep doc): $($admin.qr)
  Re-issue admin code: New-Item $adminDir\issue ; then read $adminDir\host.json
Seeded drafts : PHONE13 approve one JOD / PHONE13 reject one JOD  (maker = cashier; approver = admin)
"@
}
@"
adb reverse (NOT applied unless -ApplyAdbReverse; run only after the owner's go):
  $adb -s $Serial reverse tcp:$lanPort tcp:$lanPort
  $adb -s $Serial reverse tcp:$cloudPort tcp:$cloudPort
Logs          : $logDir\phone_round13_lan.log, phone_round13_cloud.log, phone_round13_host.log
State (pids)  : $state
Teardown      : pwsh -File tool\phone_e2e\round13_teardown.ps1
=========================================================================
"@
