# run_full_gate.ps1 - the official gate: EVERY *_test.dart under test/ in the CORRECT environment, in one command:
#   powershell -NoProfile -File tool\qa\run_full_gate.ps1
#
# Do NOT wrap it in flutter_serial.ps1: every batch takes the global Flutter lock itself, so other workers get their turn.
#   * real SQLCipher engine via tool\qa\with_sqlcipher.ps1 (so test/tool/bookings_inventory_test.dart RUNS, never skips),
#   * files are discovered, never listed: a new test directory is picked up automatically (target "misc"),
#   * batches stay below the Windows command line limit (flutter.bat goes through cmd.exe: 8191 characters),
#   * PostgreSQL suites run with --run-skipped, one at a time, on a temporary database that is dropped at the end;
#     without a PostgreSQL server they are reported as NOT RUN (exit 1 with -RequirePg).
#
# -Target  one or more of the targets below (comma separated), any directory name under test/ ("scenarios"),
#          or a path ("test/unit/auth", "test/tool/bookings_inventory_test.dart"). Default: all.
#   money       integration, scenarios, qa_e2e, phase*, audit_repro, accounting, assessment
#   unit        unit
#   widget      widget, presentation
#   structural  structural, static
#   security    security
#   services    services, core, data, domain, tool
#   devices     e2e_fleet, integration_devices, device_lab, phone_e2e
#   misc        every other file under test/
#   timing      files tagged 'timing' (a wall clock limit): alone and one at a time, so parallel tests cannot fail them
#   pg          every PostgreSQL file, wherever it lives (integration_pg, pg_e2e, e2e, phase*, audit_repro)
#   http_e2e    opt-in, not part of "all" (see .agents\qa\full_gate_howto.md)
#   golden      opt-in, not part of "all" (screenshots of the first-run wizard, Windows fonts)
# -List        print the plan (targets, batches, files) and exit without running anything.
# -NoPg        skip the PostgreSQL target on purpose (still reported as NOT RUN).
# -RequirePg   PostgreSQL files that could not run make the gate fail.
#
# PostgreSQL: PG_TEST_DSN when the caller sets it (127.0.0.1:55432/picpos_qa_* only), otherwise the QA container
# picpos-cloud-test-postgres-1. Never 5432/5433.
#
# Output: D:\qa\logs\full_gate_picpos_<stamp>.log   summary: one line per batch, every failure, every skip reason
#         D:\qa\logs\full_gate_picpos_<stamp>\      the full log of each batch
#         D:\qa\logs\full_gate_picpos_<stamp>.exit  0 = all green
param(
    [string[]]$Target = @('all'),
    [switch]$List,
    [switch]$NoPg,
    [switch]$RequirePg,
    [string]$Timeout = '4x',
    [int]$MaxArgChars = 4000,
    [string]$LogRoot = 'D:\qa\logs'
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $root
$pgContainer = 'picpos-cloud-test-postgres-1'
$serial = 'D:\qa\tools\flutter_serial.ps1'
$withCipher = Join-Path $root 'tool\qa\with_sqlcipher.ps1'

# ---------- 1. classify every test file --------------------------------------
$groupOfDir = @{
    integration = 'money'; scenarios = 'money'; qa_e2e = 'money'; audit_repro = 'money'; accounting = 'money'; assessment = 'money'
    unit = 'unit'; widget = 'widget'; presentation = 'widget'; structural = 'structural'; static = 'structural'
    security = 'security'; services = 'services'; core = 'services'; data = 'services'; domain = 'services'; tool = 'services'
    e2e_fleet = 'devices'; integration_devices = 'devices'; device_lab = 'devices'; phone_e2e = 'devices'
    http_e2e = 'http_e2e'
}
$groupOrder = @('structural', 'security', 'money', 'services', 'unit', 'widget', 'devices', 'misc', 'timing', 'pg')
$optIn = @('http_e2e', 'golden')

$tests = foreach ($f in Get-ChildItem (Join-Path $root 'test') -Recurse -File -Filter '*_test.dart') {
    $rel = $f.FullName.Substring($root.Length + 1) -replace '\\', '/'
    $parts = $rel.Split('/')
    $dir = if ($parts.Count -gt 2) { $parts[1] } else { '' }
    $text = [IO.File]::ReadAllText($f.FullName)
    $tagged = $text -match "@Tags\(\s*(const\s*)?\[[^\]]*'(pg|needs_postgres)'"
    $group = if ($groupOfDir.ContainsKey($dir)) { $groupOfDir[$dir] } elseif ($dir -match '^phase\d+$') { 'money' } else { 'misc' }
    if ($dir -ne 'http_e2e' -and ($tagged -or $dir -eq 'integration_pg' -or $dir -eq 'pg_e2e')) { $group = 'pg' }
    if ($group -ne 'pg' -and $text -match "@Tags\(\s*(const\s*)?\[[^\]]*'timing'") { $group = 'timing' }
    if ($text -match "@Tags\(\s*(const\s*)?\[[^\]]*'golden'") { $group = 'golden' }
    [pscustomobject]@{ Path = $rel; Dir = $dir; Group = $group; Tagged = $tagged }
}
$tests = @($tests | Sort-Object Path)

# ---------- 2. select --------------------------------------------------------
$wanted = @($Target | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().TrimEnd('\', '/') -replace '\\', '/' } | Where-Object { $_ })
$picked = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($w in $wanted) {
    if ($w -eq 'all' -or $w -eq 'test') { $hits = @($tests | Where-Object { $optIn -notcontains $_.Group }) }
    elseif ($groupOrder -contains $w -or $optIn -contains $w) { $hits = @($tests | Where-Object { $_.Group -eq $w }) }
    else {
        $p = if ($w -like 'test/*') { $w } else { "test/$w" }
        $hits = @($tests | Where-Object { $_.Path -eq $p -or $_.Path.StartsWith("$p/") })
    }
    if ($hits.Count -eq 0) { Write-Host "[gate] no test files for target '$w'"; exit 4 }
    foreach ($h in $hits) { [void]$picked.Add($h.Path) }
}
$sel = @($tests | Where-Object { $picked.Contains($_.Path) })

function Split-Batches([string[]]$files) {
    $out = New-Object Collections.ArrayList; $cur = @(); $len = 0
    foreach ($f in $files) {
        if ($len + $f.Length + 1 -gt $MaxArgChars -and $cur.Count) { [void]$out.Add($cur); $cur = @(); $len = 0 }
        $cur += $f; $len += $f.Length + 1
    }
    if ($cur.Count) { [void]$out.Add($cur) }
    , $out
}
$plan = @()
foreach ($g in $groupOrder + $optIn) {
    $inGroup = @($sel | Where-Object { $_.Group -eq $g })
    # Files tagged pg/needs_postgres are skipped by dart_test.yaml, so they need --run-skipped. The untagged ones decide
    # from the environment and hold heavy load roles that --run-skipped would start by accident: they run without it.
    $kinds = if ($g -eq 'pg') { @('tagged', 'env') } else { @('any') }
    foreach ($k in $kinds) {
        $files = @($inGroup | Where-Object { $k -eq 'any' -or $_.Tagged -eq ($k -eq 'tagged') } | ForEach-Object { $_.Path })
        if ($files.Count -eq 0) { continue }
        $extra = @()
        if ($g -eq 'pg') { $extra = @('-j', '1'); if ($k -eq 'tagged') { $extra += '--run-skipped' } }
        if ($g -eq 'timing') { $extra = @('-j', '1') }
        if ($g -eq 'http_e2e') { $extra = @('-j', '1', '--run-skipped') }
        $name = if ($k -eq 'env') { "${g}_env" } else { $g }
        $i = 0; $batches = Split-Batches $files
        foreach ($b in $batches) { $i++; $plan += [pscustomobject]@{ Name = "${name}_$i"; Of = $batches.Count; Group = $g; Files = @($b); Extra = $extra } }
    }
}
if ($List) {
    foreach ($b in $plan) { "[{0}/{1}] {2} files {3}" -f $b.Name, $b.Of, $b.Files.Count, ($b.Extra -join ' '); $b.Files | ForEach-Object { "    $_" } }
    "total: {0} files in {1} batches; not selected: {2}" -f $sel.Count, $plan.Count, ($tests.Count - $sel.Count)
    $tests | Where-Object { -not $picked.Contains($_.Path) } | Group-Object Group | ForEach-Object { "    not selected: $($_.Name) $($_.Count) files" }
    exit 0
}

# ---------- 3. run -----------------------------------------------------------
New-Item -ItemType Directory -Force -Path $LogRoot | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$log = Join-Path $LogRoot "full_gate_picpos_$stamp.log"
$exitFile = [IO.Path]::ChangeExtension($log, '.exit')
$batchDir = Join-Path $LogRoot "full_gate_picpos_$stamp"
New-Item -ItemType Directory -Force -Path $batchDir | Out-Null
function Say([string]$m) { Write-Host $m; Add-Content -LiteralPath $log -Value $m -Encoding UTF8 }

function Invoke-Flutter([string[]]$cmd, [string]$file) {
    # native stderr must not become a terminating error in Windows PowerShell
    $ErrorActionPreference = 'Continue'
    $r = [ordered]@{ Line = $null; Passed = 0; Skipped = 0; Failed = 0; Fails = @(); Reasons = @{}; Exit = 1 }
    $w = New-Object IO.StreamWriter($file, $false, (New-Object Text.UTF8Encoding($false)))
    try {
        & powershell -NoProfile -File $serial @cmd 2>&1 | ForEach-Object {
            $l = "$_"; $w.WriteLine($l)
            if ($l -match '^\d\d:\d\d') {
                if ($l -match '\[E\]\s*$') { $r.Fails += ($l -replace '^\S+\s[^:]*: ', '').Trim() }
                elseif ($l -match '^\d\d:\d\d(:\d\d)? \+(\d+)(?: ~(\d+))?(?: -(\d+))?: (All tests passed|All other tests passed|Some tests failed|No tests ran|All tests skipped)') {
                    $r.Passed = [int]$Matches[2]; $r.Skipped = [int]$Matches[3]; $r.Failed = [int]$Matches[4]; $r.Line = $l.Trim()
                }
            }
            elseif ($l -match '^\s+Skip: (.+)$') { $r.Reasons[$Matches[1].Trim()]++ }
        }
        $r.Exit = $LASTEXITCODE
    }
    finally { $w.Dispose() }
    if ($null -eq $r.Exit) { $r.Exit = 1 }
    if ($null -eq $r.Line -and $r.Exit -eq 0) { $r.Exit = 1 }   # no result line = nothing was proven
    [pscustomobject]$r
}

$pgVars = 'PG_TEST_DSN', 'TEST_DB_HOST', 'TEST_DB_PORT', 'TEST_DB_USER', 'TEST_DB_PASSWORD', 'TEST_DB_NAME'
$callerEnv = @{}; foreach ($v in $pgVars) { $callerEnv[$v] = [Environment]::GetEnvironmentVariable($v) }
$tempDb = $null; $pgUser = $null; $pgReason = $null
function Set-PgEnv([string]$dsn) {
    $u = [Uri]$dsn; $auth = $u.UserInfo.Split(':')
    $env:PG_TEST_DSN = $dsn; $env:TEST_DB_HOST = $u.Host; $env:TEST_DB_PORT = "$($u.Port)"; $env:TEST_DB_NAME = $u.AbsolutePath.Trim('/')
    $env:TEST_DB_USER = [Uri]::UnescapeDataString($auth[0]); $env:TEST_DB_PASSWORD = [Uri]::UnescapeDataString($auth[1])
}
function Clear-PgEnv { foreach ($v in $pgVars) { Remove-Item "Env:\$v" -ErrorAction SilentlyContinue } }
function Enter-Pg {
    $ErrorActionPreference = 'Continue'
    if ($NoPg) { return '-NoPg was given' }
    if ($callerEnv['PG_TEST_DSN']) {
        if ($callerEnv['PG_TEST_DSN'] -notmatch '@127\.0\.0\.1:55432/picpos_qa_[a-z0-9_]+$') { return 'PG_TEST_DSN is not 127.0.0.1:55432/picpos_qa_*' }
        Set-PgEnv $callerEnv['PG_TEST_DSN']; return $null
    }
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { return 'no PG_TEST_DSN and no docker' }
    $vars = @(docker inspect $pgContainer --format '{{range .Config.Env}}{{println .}}{{end}}' 2>$null)
    $script:pgUser = (($vars | Where-Object { $_ -like 'POSTGRES_USER=*' }) -split '=', 2)[1]
    $secret = (($vars | Where-Object { $_ -like 'POSTGRES_PASSWORD=*' }) -split '=', 2)[1]
    if (-not $script:pgUser -or -not $secret) { return "no PG_TEST_DSN and container $pgContainer not found" }
    $name = "picpos_qa_conam_gate_$stamp"   # some suites accept only picpos_qa_conam_*
    docker exec $pgContainer psql -U $script:pgUser -d postgres -q -c "CREATE DATABASE $name" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { return "container $pgContainer is not running or refused CREATE DATABASE" }
    $script:tempDb = $name
    Set-PgEnv "postgres://$($script:pgUser):$([Uri]::EscapeDataString($secret))@127.0.0.1:55432/$name"
    return $null
}

$code = 1; $bad = 0; $sum = @{ Passed = 0; Skipped = 0; Failed = 0 }; $reasons = @{}; $fails = @(); $notRun = @()
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
    Say "[gate] head=$(git rev-parse --short HEAD) targets=$($wanted -join ',') files=$($sel.Count) batches=$($plan.Count) log=$log"
    if (-not (Test-Path '.dart_tool\package_config.json')) { throw "run 'flutter pub get' in $root first" }
    # A fresh worktree has no SQLCipher build: borrow the one of the main tree.
    $dll = 'build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll'
    if (-not $env:PICPOS_SQLCIPHER_DLL -and -not (Test-Path $dll) -and (Test-Path "D:\PICPOS-ERP\$dll")) { $env:PICPOS_SQLCIPHER_DLL = "D:\PICPOS-ERP\$dll" }
    # ... and no sqlite3 hook output for with_sqlcipher.ps1 to swap: build it with one tiny file.
    if (-not (Get-ChildItem '.dart_tool\hooks_runner\sqlite3' -Recurse -Filter output.json -ErrorAction SilentlyContinue)) {
        $w = Invoke-Flutter @('flutter', 'test', '--no-pub', '-r', 'expanded', 'test/unit/con_u_cashier_sale_only_matrix_test.dart') (Join-Path $batchDir 'warmup.log')
        Say "[warmup] fresh worktree: built the sqlite3 hook, exit=$($w.Exit)"
    }
    $pgState = 'unknown'
    foreach ($b in $plan) {
        $needsPg = @('pg', 'http_e2e') -contains $b.Group
        if ($needsPg -and $pgState -eq 'unknown') { $pgReason = Enter-Pg; $pgState = if ($pgReason) { 'off' } else { 'on' } }
        if ($needsPg -and $pgState -eq 'off') { $notRun += $b.Files; Say "[$($b.Name)/$($b.Of)] NOT RUN files=$($b.Files.Count): $pgReason"; continue }
        if (-not $needsPg) { Clear-PgEnv }
        if ($b.Group -eq 'golden') { $env:PICPOS_GOLDENS = '1' }
        $t0 = $clock.Elapsed
        $cmd = @('powershell', '-NoProfile', '-File', $withCipher, 'flutter', 'test', '--no-pub', "--timeout=$Timeout", '-r', 'expanded') + $b.Extra + $b.Files
        $r = Invoke-Flutter $cmd (Join-Path $batchDir "$($b.Name).log")
        Remove-Item Env:\PICPOS_GOLDENS -ErrorAction SilentlyContinue
        $sum.Passed += $r.Passed; $sum.Skipped += $r.Skipped; $sum.Failed += $r.Failed
        foreach ($k in $r.Reasons.Keys) { $reasons[$k] += $r.Reasons[$k] }
        if ($r.Exit -ne 0) { $bad++ }
        $line = if ($r.Line) { $r.Line } else { 'NO RESULT LINE (see the batch log)' }
        Say ("[{0}/{1}] {2:HH:mm} files={3} minutes={4:N1} exit={5} | {6}" -f $b.Name, $b.Of, (Get-Date), $b.Files.Count, ($clock.Elapsed - $t0).TotalMinutes, $r.Exit, $line)
        foreach ($f in $r.Fails) { $fails += "$($b.Name): $f"; Say "    FAIL $f" }
    }
    $code = if ($bad -gt 0 -or ($RequirePg -and $notRun.Count -gt 0)) { 1 } else { 0 }
    Say ''
    Say ("== passed={0} skipped={1} failed={2} batches-not-green={3} wall={4:N0} min (lock waits included)" -f $sum.Passed, $sum.Skipped, $sum.Failed, $bad, $clock.Elapsed.TotalMinutes)
    foreach ($f in $fails) { Say "   FAIL $f" }
    if ($reasons.Count) { Say '== skipped tests by reason'; $reasons.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { Say ("   {0,4}x {1}" -f $_.Value, $_.Key) } }
    if ($notRun.Count) { Say "== NOT RUN: $($notRun.Count) PostgreSQL files ($pgReason)"; foreach ($f in $notRun) { Say "   $f" } }
    foreach ($g in $optIn) {
        $left = @($tests | Where-Object { $_.Group -eq $g -and -not $picked.Contains($_.Path) }).Count
        if ($left) { Say "== opt-in, not selected: $g ($left files), run with -Target $g" }
    }
}
catch { Say "[gate] ERROR: $_"; $code = 1 }
finally {
    if ($tempDb) { $ErrorActionPreference = 'Continue'; docker exec $pgContainer psql -U $pgUser -d postgres -q -c "DROP DATABASE IF EXISTS $tempDb WITH (FORCE)" 2>&1 | Out-Null }
    foreach ($v in $pgVars) { [Environment]::SetEnvironmentVariable($v, $callerEnv[$v]) }
    Set-Content -Path $exitFile -Value $code -Encoding ascii
    Write-Host "[gate] exit=$code (written to $exitFile)"
}
exit $code
