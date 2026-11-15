# Prints the failing tests of an `flutter test -r expanded` log with context.
param([Parameter(Mandatory)][string]$Log, [int]$Context = 9)
$l = Get-Content $Log
$seen = @{}
for ($i = 0; $i -lt $l.Count; $i++) {
    if ($l[$i] -match '\[E\]$|^\S*\.dart:\d+:\d+: Error: ') {
        if ($seen[$l[$i]]) { continue }; $seen[$l[$i]] = 1
        $l[$i]
        $l[($i + 1)..([Math]::Min($i + $Context, $l.Count - 1))] | ForEach-Object { '   ' + $_.Substring(0, [Math]::Min(320, $_.Length)) }
    }
}
$l | Select-String -Pattern '^\d\d:\d\d \+\d+.*(All tests passed|Some tests failed)|EXIT=' | Select-Object -Last 2 | ForEach-Object Line

