# Binary-safe cache export: no clipboard, shell staging or app-data wipe.
function Save-NativeBytes {
  param([Parameter(Mandatory)][Diagnostics.ProcessStartInfo]$Start,
    [Parameter(Mandatory)][string]$Path)
  $Start.UseShellExecute=$false
  $Start.RedirectStandardOutput=$true
  $Start.RedirectStandardError=$true
  $process=[Diagnostics.Process]::new()
  $process.StartInfo=$Start
  $stream=[IO.File]::Create($Path)
  try {
    if (!$process.Start()) { throw 'Could not start artifact export' }
    $stderr=$process.StandardError.ReadToEndAsync()
    $process.StandardOutput.BaseStream.CopyTo($stream)
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "Artifact export [exit code: $($process.ExitCode)]: $($stderr.Result)" }
  } finally { $stream.Dispose(); $process.Dispose() }
}
function Export-PhoneAppArtifacts {
  param([Parameter(Mandatory)][string]$Package,[Parameter(Mandatory)][string]$Destination)
  if ($Package -notin @('com.picpos.pos','com.picpos.warehouse','com.picpos.picpos_van')) { throw 'Unsupported QA package' }
  $archive="$Destination.tar"
  $start=[Diagnostics.ProcessStartInfo]::new()
  $start.FileName=$script:PhoneUi.Adb
  $start.Arguments="-s $($script:PhoneUi.Serial) exec-out run-as $Package tar -C cache/phone_auto -cf - ."
  Save-NativeBytes -Start $start -Path $archive
  New-Item -ItemType Directory -Force -Path $Destination | Out-Null
  & tar.exe -xf $archive -C $Destination
  if ($LASTEXITCODE -ne 0) { throw "tar extract [exit code: $LASTEXITCODE]" }
}
