# Starts The Zone for the line review (test/review_session.gd as an extra autoload) and leaves it running for the owner.
# The autoload is only needed at start-up: as soon as the log shows it loaded, override.cfg is put back and the copied
# script removed, so later normal launches are untouched.
$ErrorActionPreference='Stop'
if (Get-Process -Name 'thezone' -ErrorAction SilentlyContinue) { throw 'The Zone FPV is running; close it first.' }
$game='D:\SteamLibrary\steamapps\common\The Zone FPV'
$ov=Join-Path $game 'override.cfg'
$probe=Join-Path $game 'mods\zr_probe.gd'
$log=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\test\review_session.log'))
$orig=[IO.File]::ReadAllBytes($ov)
try {
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\test\review_session.gd') -Destination $probe -Force
  $text=[Text.Encoding]::UTF8.GetString($orig)
  if ($text -match '\[autoload\]') { $text=$text -replace '\[autoload\]', "[autoload]`n`nZRProbe=`"*res://mods/zr_probe.gd`"" }
  else { $text += "`n[autoload]`n`nZRProbe=`"*res://mods/zr_probe.gd`"`n" }
  [IO.File]::WriteAllText($ov,$text)
  if (Test-Path $log) { Remove-Item -LiteralPath $log -Force }
  Start-Process -FilePath (Join-Path $game 'thezone.exe') -ArgumentList @('--log-file',$log) -WorkingDirectory $game | Out-Null
  $t=0
  while ($t -lt 180) {
    Start-Sleep -Seconds 1; $t++
    if ((Test-Path $log) -and (Select-String -LiteralPath $log -Pattern '\[review\] session loaded' -Quiet)) { break }
  }
  Write-Output "session script loaded after ${t}s"
} finally {
  Start-Sleep -Seconds 2
  [IO.File]::WriteAllBytes($ov,$orig)
  Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
  Write-Output 'override.cfg restored'
}
