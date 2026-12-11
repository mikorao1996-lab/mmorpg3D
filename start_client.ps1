<#
.SYNOPSIS
Starts the game client from the root of the project.

.DESCRIPTION
This is the root-level entry point of the client. It delegates the real
launch to tools/run_client.ps1, so the address, the port, the Godot lookup
and the log stay in one place.

With -Detached the script starts a separate PowerShell process and returns
its pid. The client then lives independently of the shell that called this
script. Without -Detached the client runs in the foreground and Ctrl+C stops
it.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\start_client.ps1

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\start_client.ps1 -Address 127.0.0.1 -Port 7788 -Detached
#>
param(
    [string]$Address = "127.0.0.1",
    [int]$Port = 7788,
    [string]$GodotPath = "",
    [switch]$Headless,
    [switch]$ScriptedDemo,
    [switch]$AutoLogin,
    [switch]$Detached
)

$ErrorActionPreference = "Stop"
$projectPath = $PSScriptRoot
$runner = Join-Path $projectPath "tools\run_client.ps1"

if ($Detached) {
    # A detached child keeps the client alive when this shell exits. The child
    # runs the same script without -Detached, so there is no recursion.
    $arguments = @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        ('"{0}"' -f $runner),
        "-Address", $Address,
        "-Port", "$Port"
    )
    if ($Headless) { $arguments += "-Headless" }
    if ($ScriptedDemo) { $arguments += "-ScriptedDemo" }
    if ($AutoLogin) { $arguments += "-AutoLogin" }
    if (-not [string]::IsNullOrWhiteSpace($GodotPath)) {
        $arguments += @("-GodotPath", ('"{0}"' -f $GodotPath))
    }
    $style = if ($Headless) { "Hidden" } else { "Normal" }
    $process = Start-Process -FilePath "powershell" -ArgumentList $arguments `
        -WorkingDirectory $projectPath -WindowStyle $style -PassThru
    Write-Host ("CLIENT_STARTED pid={0} server={1}:{2}" -f `
        $process.Id, $Address, $Port)
    exit 0
}

$parameters = @{
    Address      = $Address
    Port         = $Port
    Headless     = $Headless
    ScriptedDemo = $ScriptedDemo
    AutoLogin    = $AutoLogin
}
if (-not [string]::IsNullOrWhiteSpace($GodotPath)) {
    $parameters["GodotPath"] = $GodotPath
}
& $runner @parameters
exit $LASTEXITCODE
