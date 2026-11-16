function Invoke-SerializedFlutterCommand {
  param([Parameter(Mandatory)][string[]]$Arguments,
    [Parameter(Mandatory)][string]$LogPath)
  # Windows PowerShell 5 turns native stderr into ErrorRecord objects even for
  # successful builds. Preserve stderr in the log and judge the process exit.
  $previousPreference=$ErrorActionPreference
  $ErrorActionPreference='Continue'
  try {
    & D:\qa\tools\flutter_serial.ps1 @Arguments 2>&1 | Out-File -Encoding utf8 -FilePath $LogPath -ErrorAction Stop
    return [int]$LASTEXITCODE
  } finally { $ErrorActionPreference=$previousPreference }
}
