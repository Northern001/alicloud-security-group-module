# Captures a real terminal window screenshot of the failed-plan validation run.
# On Windows 11 the console opens as a Windows Terminal tab; the window title is the
# active tab title. FindWindow does not match WinUI windows reliably, so we enumerate
# top-level windows and match the title instead.
# Usage: powershell -ExecutionPolicy Bypass -File scripts\screenshot_validation.ps1
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$title = "ClawHunt-3122-validation"
$cmdFile = Join-Path $repo "scripts\run_validation_block.cmd"
$outPng = Join-Path $repo "evidence\validation_block.png"

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class WinCap2 {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
}
"@
# Match physical pixels with CopyFromScreen; PrintWindow returns black for WinUI (Windows Terminal).
[WinCap2]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null

function Find-WindowByTitle([string]$wanted) {
  $script:found = [IntPtr]::Zero
  $cb = [WinCap2+EnumWindowsProc]{
    param($h, $l)
    if (-not [WinCap2]::IsWindowVisible($h)) { return $true }
    $sb = New-Object System.Text.StringBuilder 300
    [WinCap2]::GetWindowText($h, $sb, 300) | Out-Null
    if ($sb.ToString() -eq $wanted) { $script:found = $h; return $false }
    return $true
  }
  [WinCap2]::EnumWindows($cb, [IntPtr]::Zero) | Out-Null
  return $script:found
}

$p = Start-Process wt.exe -ArgumentList "-w", "-1", "cmd.exe", "/k", $cmdFile -PassThru
$hwnd = [IntPtr]::Zero
for ($i = 0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 500
  $hwnd = Find-WindowByTitle $title
  if ($hwnd -ne [IntPtr]::Zero) { break }
}
if ($hwnd -eq [IntPtr]::Zero) { throw "window not found" }
Start-Sleep -Seconds 22   # let terraform finish (provider load + plan) and print the validation error
# Enlarge the fresh window, keep it above other windows, then capture.
[WinCap2]::ShowWindow($hwnd, 3) | Out-Null                      # SW_MAXIMIZE
[WinCap2]::SetWindowPos($hwnd, [IntPtr](-1), 10, 10, 1500, 900, 0x0040) | Out-Null  # TOPMOST + resize
[WinCap2]::SetForegroundWindow($hwnd) | Out-Null
Start-Sleep -Milliseconds 1200

$rect = New-Object WinCap2+RECT
[WinCap2]::GetWindowRect($hwnd, [ref]$rect) | Out-Null
$w = $rect.Right - $rect.Left
$h = $rect.Bottom - $rect.Top
$bmp = New-Object System.Drawing.Bitmap($w, $h)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($rect.Left, $rect.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
$g.Dispose()
$bmp.Save($outPng, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
[WinCap2]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, 0x0040 -bor 0x0002) | Out-Null  # NOTOPMOST
# Close only our own tab: stop the cmd process running the validation script.
$cmds = Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" | Where-Object { $_.CommandLine -like '*run_validation_block.cmd*' }
foreach ($cp in $cmds) { Stop-Process -Id $cp.ProcessId -Force -ErrorAction SilentlyContinue }
Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
Write-Output "saved $outPng ($w x $h)"
