# with_sqlcipher.ps1 — يشغّل أمراً (flutter test ... أو powershell -File ...) والمحرّك المحمَّل
# SQLCipher الحقيقي بدل sqlite3 العادية، بنفس آلية tool/run_sqlcipher_tests.ps1:
# تبديل مؤقت لملفات sqlite3.dll التي يستعملها hook الحزمة sqlite3 (داخل .dart_tool
# المتجاهَل من git) ثم استعادتها في finally.
#
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test <file> --no-pub
#   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 powershell -NoProfile -File tool\qa\run_kill_loop.ps1 ...
#
# يضبط QA_SQLCIPHER_KEY (إن لم يكن مضبوطاً) بمفتاح خام عشوائي 64 hex (نوع rawV2 كالإنتاج الجديد)،
# ويضبط PICPOS_REQUIRE_SQLCIPHER=1. DLL: PICPOS_SQLCIPHER_DLL أو ما بناه sqlcipher_flutter_libs.
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Cmd)
$ErrorActionPreference = 'Stop'
if (-not $Cmd -or $Cmd.Count -eq 0) { throw 'usage: with_sqlcipher.ps1 <command...>' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $root
$Dll = if ($env:PICPOS_SQLCIPHER_DLL) { $env:PICPOS_SQLCIPHER_DLL } else { 'build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll' }
if (-not (Test-Path $Dll)) { throw "SQLCipher DLL not found: $Dll" }
$dllFull = (Resolve-Path $Dll).Path
$head = [IO.File]::ReadAllBytes($dllFull)[0..1]
if ($head[0] -ne 0x4D -or $head[1] -ne 0x5A -or (Get-Item $dllFull).Length -lt 3MB) { throw "$dllFull is not SQLCipher-sized DLL" }
if (-not (Select-String -Path $dllFull -Pattern 'sqlcipher' -Quiet)) { throw "$dllFull has no sqlcipher marker" }

$hooks = '.dart_tool\hooks_runner\sqlite3'
$cacheRoot = '.dart_tool\hooks_runner\shared\sqlite3\build'
Get-ChildItem $cacheRoot -Recurse -Filter 'sqlite3.dll.plain-bak' -ErrorAction SilentlyContinue | ForEach-Object {
    Move-Item $_.FullName ($_.FullName -replace '\.plain-bak$', '') -Force
}
# Stale copy left by an interrupted run: flutter then fails with "Cannot copy file". Done here because the caller holds the lock.
Remove-Item 'build\native_assets\windows\sqlite3.dll' -Force -ErrorAction SilentlyContinue
$targets = @()
Get-ChildItem $hooks -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $out = Join-Path $_.FullName 'output.json'
    if (Test-Path $out) {
        $json = Get-Content $out -Raw | ConvertFrom-Json
        foreach ($a in @($json.assets)) {
            $f = $a.encoding.file
            if ($f -and (Test-Path $f) -and $f -like '*sqlite3.dll') { $targets += $f }
        }
    }
}
$targets = $targets | Select-Object -Unique
if (-not $targets) { throw "No hook-built sqlite3.dll under $hooks; run 'flutter test' once first." }

if (-not $env:QA_SQLCIPHER_KEY) {
    $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    $env:QA_SQLCIPHER_KEY = 'raw:' + (($b | ForEach-Object { $_.ToString('x2') }) -join '')
}
$swapped = @()
$code = 1
try {
    foreach ($t in $targets) { Move-Item $t "$t.plain-bak" -Force; Copy-Item $dllFull $t -Force; $swapped += $t }
    Write-Host "SQLCipher DLL swapped into $($swapped.Count) hook file(s): $dllFull"
    $env:PICPOS_REQUIRE_SQLCIPHER = '1'
    $exe = $Cmd[0]; $rest = @(); if ($Cmd.Count -gt 1) { $rest = $Cmd[1..($Cmd.Count - 1)] }
    & $exe @rest
    $code = $LASTEXITCODE
}
finally {
    Remove-Item Env:\PICPOS_REQUIRE_SQLCIPHER -ErrorAction SilentlyContinue
    foreach ($t in $swapped) { if (Test-Path "$t.plain-bak") { Move-Item "$t.plain-bak" $t -Force } }
    Write-Host 'plain sqlite3.dll restored'
}
exit $code
