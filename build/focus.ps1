# Bring a process's main window to the foreground (and maximize it). Usage: focus.ps1 [ProcessName]
# Leaves the window alone if it is already in front: re-activating the fullscreen game toggles it
# out of focus. Otherwise retries until the window really is in front.
param([string]$Name = 'Geck')
Add-Type @'
using System; using System.Runtime.InteropServices;
public class WinFocus {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
}
'@ -ErrorAction SilentlyContinue
$p = Get-Process $Name -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if (-not $p) { Write-Output "no $Name window"; exit 1 }
$h = $p.MainWindowHandle
for ($i = 0; $i -lt 4; $i++) {
  if ([WinFocus]::GetForegroundWindow() -eq $h) { Write-Output "focused $Name"; exit 0 }
  (New-Object -ComObject WScript.Shell).AppActivate($p.Id) | Out-Null
  [WinFocus]::ShowWindow($h, 3) | Out-Null
  [WinFocus]::SetForegroundWindow($h) | Out-Null
  Start-Sleep -Milliseconds 700
}
if ([WinFocus]::GetForegroundWindow() -eq $h) { Write-Output "focused $Name" } else { Write-Output "could not focus $Name"; exit 1 }
