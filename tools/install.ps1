# Installs or removes The Zone race mod in the Steam game folder.
#   install.ps1 -Action install | uninstall | status [-GamePath "<folder with thezone.exe>"]
# Install copies:  mods\thezone_racemod.pck, mods\thezone_racemod_update.pck (if there is one), mods\zracemod_boot.gd, custom_maps\the_racemod\  and adds one
# autoload line to override.cfg (a copy of the file as it was is kept as override.cfg.before_racemod).
# Uninstall removes exactly those again. The player's own tracks and times live in the game's user folder
# (%APPDATA%\Godot\app_userdata\The Zone\racemod) and are never touched.
param([ValidateSet('install','uninstall','status')][string]$Action='status', [string]$GamePath='D:\SteamLibrary\steamapps\common\The Zone FPV')
$ErrorActionPreference='Stop'
$dist=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\dist'))
$line='ZRaceMod="*res://mods/zracemod_boot.gd"'
if (-not (Test-Path -LiteralPath (Join-Path $GamePath 'thezone.exe'))) { throw "thezone.exe not found in $GamePath" }
if ($Action -ne 'status' -and (Get-Process -Name 'thezone' -ErrorAction SilentlyContinue)) { throw 'Close The Zone FPV first.' }
$ov=Join-Path $GamePath 'override.cfg'
$mods=Join-Path $GamePath 'mods'
$map=Join-Path $GamePath 'custom_maps\the_racemod'
function Read-Override { if (Test-Path -LiteralPath $ov) { [IO.File]::ReadAllText($ov) } else { "config_version=5`n" } }
switch ($Action) {
 'install' {
  New-Item -ItemType Directory -Force -Path $mods | Out-Null
  Copy-Item -LiteralPath (Join-Path $dist 'mods\thezone_racemod.pck') -Destination $mods -Force
  $up=Join-Path $dist 'mods\thezone_racemod_update.pck'
  if (Test-Path -LiteralPath $up) { Copy-Item -LiteralPath $up -Destination $mods -Force }
  else { Remove-Item -LiteralPath (Join-Path $mods 'thezone_racemod_update.pck') -Force -ErrorAction SilentlyContinue }
  Copy-Item -LiteralPath (Join-Path $dist 'mods\zracemod_boot.gd') -Destination $mods -Force
  New-Item -ItemType Directory -Force -Path $map | Out-Null
  Copy-Item -Path (Join-Path $dist 'custom_maps\the_racemod\*') -Destination $map -Recurse -Force
  $text=Read-Override
  if ($text -notmatch [regex]::Escape($line)) {
   if ((Test-Path -LiteralPath $ov) -and -not (Test-Path -LiteralPath "$ov.before_racemod")) { Copy-Item -LiteralPath $ov -Destination "$ov.before_racemod" }
   if ($text -match '(?m)^\[autoload\]\s*$') { $text=[regex]::Replace($text,'(?m)^\[autoload\]\s*$',"[autoload]`n`n$line",1) }
   else { $text=$text.TrimEnd()+"`n`n[autoload]`n`n$line`n" }
   [IO.File]::WriteAllText($ov,$text)
  }
  Write-Output 'installed'
 }
 'uninstall' {
  foreach ($f in 'thezone_racemod.pck','thezone_racemod_update.pck','zracemod_boot.gd','RACEMOD_DISABLED') { Remove-Item -LiteralPath (Join-Path $mods $f) -Force -ErrorAction SilentlyContinue }
  if (Test-Path -LiteralPath $map) { Remove-Item -LiteralPath $map -Recurse -Force }
  if (Test-Path -LiteralPath $ov) {
   $text=[IO.File]::ReadAllText($ov)
   $text=[regex]::Replace($text,'(?m)^'+[regex]::Escape($line)+'\r?\n?','')
   [IO.File]::WriteAllText($ov,$text)
  }
  Write-Output 'uninstalled'
 }
 'status' {
  $text=Read-Override
  Write-Output ("override.cfg line: " + ($text -match [regex]::Escape($line)))
  foreach ($f in (Join-Path $mods 'thezone_racemod.pck'),(Join-Path $mods 'zracemod_boot.gd'),(Join-Path $map 'the_racemod.glb'),(Join-Path $map 'racemod_zones.json')) {
   if (Test-Path -LiteralPath $f) { Write-Output ("{0}  {1:N1} MB" -f $f, ((Get-Item -LiteralPath $f).Length/1MB)) } else { Write-Output "$f  MISSING" }
  }
 }
}
