<#
.SYNOPSIS
Starts the headless game server from the root of the project.

.DESCRIPTION
This is the root-level entry point of the server. It delegates the real
launch to tools/run_server.ps1, so the port, the database mode, the crypto
mode, the environment file and the Godot lookup stay in one place.

With -Detached the script starts a separate PowerShell process and returns
its pid. The server then lives independently of the shell that called this
script. Without -Detached the server runs in the foreground and Ctrl+C stops
it.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\start_server.ps1

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\start_server.ps1 -Port 7788 -DatabaseMode postgres -Detached
#>
param(
    [int]$Port = 7788,
    [ValidateSet("auto", "postgres", "memory")]
    [string]$DatabaseMode = "auto",
    [ValidateSet("auto", "native", "gdscript")]
    [string]$CryptoMode = "auto",
    [string]$GodotPath = "",
    [switch]$Detached
)

$ErrorActionPreference = "Stop"
$projectPath = $PSScriptRoot
$runner = Join-Path $projectPath "tools\run_server.ps1"

if ($Detached) {
    # A detached child keeps the server alive when this shell exits. The child
    # runs the same script without -Detached, so there is no recursion.
    $arguments = @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        ('"{0}"' -f $runner),
        "-Port", "$Port",
        "-DatabaseMode", $DatabaseMode,
        "-CryptoMode", $CryptoMode
    )
    if (-not [string]::IsNullOrWhiteSpace($GodotPath)) {
        $arguments += @("-GodotPath", ('"{0}"' -f $GodotPath))
    }
    $process = Start-Process -FilePath "powershell" -ArgumentList $arguments `
        -WorkingDirectory $projectPath -WindowStyle Minimized -PassThru
    Write-Host ("SERVER_STARTED pid={0} port={1} db={2} crypto={3}" -f `
        $process.Id, $Port, $DatabaseMode, $CryptoMode)
    exit 0
}

$parameters = @{
    Port         = $Port
    DatabaseMode = $DatabaseMode
    CryptoMode   = $CryptoMode
}
if (-not [string]::IsNullOrWhiteSpace($GodotPath)) {
    $parameters["GodotPath"] = $GodotPath
}
& $runner @parameters
exit $LASTEXITCODE
