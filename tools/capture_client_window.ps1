<#
.SYNOPSIS
Saves a picture of the window of the client.

.DESCRIPTION
The script waits for the window of the client, takes a picture of it, and
writes the picture to a file. It is the check of the art pipeline: the picture
of the window shows the character of the model of the project.

The picture is taken from the screen, so the client has to be visible and not
covered by another window.

.PARAMETER OutputPath
The file of the picture. The default is docs/images/character-model-client.png.

.PARAMETER WindowTitle
The part of the title of the window of the client. The default is mmorpg3D.

.PARAMETER DelaySeconds
The time to wait before the picture, so the client has time to show the world
and to load the model. The default is 20 seconds.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/capture_client_window.ps1
#>
param(
    [string]$OutputPath = "",
    [string]$WindowTitle = "mmorpg3D",
    [int]$DelaySeconds = 20
)

$ErrorActionPreference = "Stop"

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path $projectPath "docs/images/character-model-client.png"
}
$outputDirectory = Split-Path -Parent $OutputPath
if (-not (Test-Path $outputDirectory)) {
    New-Item -ItemType Directory -Path $outputDirectory | Out-Null
}

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;

public class MmorpgWindow {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr handle, out Rect rect);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr handle);

    [DllImport("user32.dll")]
    public static extern bool BringWindowToTop(IntPtr handle);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr handle, int command);

    [DllImport("user32.dll")]
    public static extern bool PrintWindow(IntPtr handle, IntPtr deviceContext, uint flags);
}
"@

$window = $null
$deadline = (Get-Date).AddSeconds(120)
while ((Get-Date) -lt $deadline) {
    $window = Get-Process | Where-Object {
        $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -like "*$WindowTitle*"
    } | Select-Object -First 1
    if ($null -ne $window) {
        break
    }
    Start-Sleep -Milliseconds 500
}
if ($null -eq $window) {
    throw "The window of the client with the title $WindowTitle was not found."
}

Write-Host ("Window: {0} ({1})" -f $window.MainWindowTitle, $window.Id)

# The client needs time to join the server, to build the world, and to load
# the model of the character.
Start-Sleep -Seconds $DelaySeconds

# The window is brought to the front, so the picture of the screen shows
# the client and not another program.
[MmorpgWindow]::ShowWindow($window.MainWindowHandle, 9) | Out-Null
[MmorpgWindow]::BringWindowToTop($window.MainWindowHandle) | Out-Null
[MmorpgWindow]::SetForegroundWindow($window.MainWindowHandle) | Out-Null
Start-Sleep -Milliseconds 800

$rect = New-Object MmorpgWindow+Rect
if (-not [MmorpgWindow]::GetWindowRect($window.MainWindowHandle, [ref]$rect)) {
    throw "The window of the client did not give its rectangle."
}
$width = $rect.Right - $rect.Left
$height = $rect.Bottom - $rect.Top
if ($width -le 0 -or $height -le 0) {
    throw "The window of the client has an empty rectangle."
}

$bitmap = New-Object System.Drawing.Bitmap($width, $height)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$deviceContext = $graphics.GetHdc()
# The window is drawn by itself, so the picture shows the client even when
# another window lies over it.
$printed = [MmorpgWindow]::PrintWindow($window.MainWindowHandle, $deviceContext, 2)
$graphics.ReleaseHdc($deviceContext)
if (-not $printed) {
    $graphics.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bitmap.Size)
}
$graphics.Dispose()
$bitmap.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
$bitmap.Dispose()

Write-Host ("Screenshot: {0} ({1}x{2})" -f $OutputPath, $width, $height)
Write-Host "CLIENT_SCREENSHOT_OK"
exit 0
