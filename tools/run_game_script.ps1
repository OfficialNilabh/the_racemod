# Runs the real game once with an extra autoload script (copied to <game>\mods\zr_probe.gd), then restores override.cfg.
# The game runs on a Windows desktop of its own, so nothing shows on the owner's screens and it can't take the mouse
# -Game: another copy of the game (tools/install_test.py).
# (same way as hillpark/blender/game/run_zone.ps1, 2026-12-24). -Show: on the normal desktop, when the owner wants to watch.
param([Parameter(Mandatory=$true)][string]$Script, [switch]$Graphics, [int]$QuitAfter=600, [string]$Log='', [string[]]$UserArgs=@(), [switch]$Show, [string]$Game='D:\SteamLibrary\steamapps\common\The Zone FPV',
# -Gpu: which graphics card (Vulkan order; 0 = the fast one, 2 = the built-in one of the Ryzen = a weak card, 1 = the fast one again). -Cores: only this many
# threads of the processor.
  [int]$Gpu=-1, [int]$Cores=0)
$ErrorActionPreference='Stop'
if (Get-Process -Name 'thezone' -ErrorAction SilentlyContinue) { throw 'The Zone FPV is running; close it first.' }
$ov=Join-Path $game 'override.cfg'
$probe=Join-Path $game 'mods\zr_probe.gd'
if (-not $Log) { $Log = Join-Path $PSScriptRoot '..\test\probe.log' }
$Log=[IO.Path]::GetFullPath($Log)
# No run of a tool may put a time on the game's online leaderboards (godot/racemod/online.gd).
$env:ZR_NO_ONLINE='1'
$orig=[IO.File]::ReadAllBytes($ov)
try {
  Copy-Item -LiteralPath $Script -Destination $probe -Force
  $text=[Text.Encoding]::UTF8.GetString($orig)
  if ($text -match '\[autoload\]') { $text=$text -replace '\[autoload\]', "[autoload]`n`nZRProbe=`"*res://mods/zr_probe.gd`"" }
  else { $text += "`n[autoload]`n`nZRProbe=`"*res://mods/zr_probe.gd`"`n" }
  [IO.File]::WriteAllText($ov,$text)
  $a=@('--log-file',$Log)
  if (-not $Graphics) { $a += '--headless' }
  if ($QuitAfter -gt 0) { $a += @('--quit-after',"$QuitAfter") }
  if ($Gpu -ge 0) { $a += @('--gpu-index',"$Gpu") }
  # More engine options, '|' between them (tools/clean_run.py --movie).
  if ($env:ZR_ENGINE_ARGS) { $a += $env:ZR_ENGINE_ARGS.Split('|') }
  if ($UserArgs.Count) { $a += '--'; $a += $UserArgs }
  if ($Show -or -not $Graphics) {
    $run=Start-Process -FilePath (Join-Path $game 'thezone.exe') -ArgumentList $a -WorkingDirectory $game -PassThru -Wait
  } else {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class ZRDesk {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct SI { public int cb; public string r; public string lpDesktop; public string t; public int x, y, w, h, cw, ch, fa, fl; public short sw, r2; public IntPtr r3, i, o, e; }
  [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr hProcess, hThread; public int pid, tid; }
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr CreateDesktopW(string name, IntPtr dev, IntPtr mode, int flags, uint access, IntPtr sa);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string dir, ref SI si, out PI pi);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  public static int Start(string exe, string args, string dir) {
    if (CreateDesktopW("zr_probe", IntPtr.Zero, IntPtr.Zero, 0, 0x10000000u, IntPtr.Zero) == IntPtr.Zero) throw new Exception("CreateDesktop failed " + Marshal.GetLastWin32Error());
    SI si = new SI(); si.cb = Marshal.SizeOf(typeof(SI)); si.lpDesktop = "WinSta0\\zr_probe"; PI pi;
    if (!CreateProcessW(exe, new StringBuilder("\"" + exe + "\" " + args), IntPtr.Zero, IntPtr.Zero, false, 0u, IntPtr.Zero, dir, ref si, out pi)) throw new Exception("CreateProcess failed " + Marshal.GetLastWin32Error());
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess); return pi.pid;
  }
}
'@
    $quoted=($a | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $run=Get-Process -Id ([ZRDesk]::Start((Join-Path $game 'thezone.exe'), $quoted, $game))
    $null=$run.Handle
    if ($Cores -gt 0) { $run.ProcessorAffinity=[IntPtr]([int64][Math]::Pow(2,$Cores)-1) }
    $run.WaitForExit()
  }
  Write-Output "exit=$($run.ExitCode)"
} finally {
  [IO.File]::WriteAllBytes($ov,$orig)
  Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
}
