<#
.SYNOPSIS
Starts the client of the project against a running server.

.DESCRIPTION
The script starts the client with a predictable address and a predictable
port, so the client can join a server on the same machine or on another one
without a rebuild.

The address and the port come from the -Address and the -Port parameters, and
they are also readable from the command line of the client itself
(--server-address= and --server-port=) and from the environment
(MMORPG3D_SERVER_ADDRESS and MMORPG3D_SERVER_PORT).

.PARAMETER Address
The address of the server. The default is 127.0.0.1.

.PARAMETER Port
The UDP port of the server. The default is 7788.

.PARAMETER GodotPath
The Godot executable. The default is the GODOT_BIN environment variable, then
the first Godot 4.7 executable that the script finds.

.PARAMETER Headless
Starts the client without a window. The client then runs the same code as the
windowed client, but nothing is drawn, so the check works on a machine
without a graphics adapter.

.PARAMETER ScriptedDemo
Starts the client in the scripted demo. The demo plays the game on its own:
it walks to the quest giver, takes a quest, defeats the mobs of the quest,
and hands the quest in. The run of the demo shows the mobs and the quests
without a player at the keys.

.PARAMETER AutoLogin
Skips the screens of the account and of the choice of a character. The client
opens a session of the world with a new character. This is the switch of the
checks and of the demo, not the way of an ordinary player.

.PARAMETER LogPath
The file of the log of the client. The default is client.log next to the
project.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_client.ps1 -Address 127.0.0.1 -Port 7788
#>
param(
    [string]$Address = "127.0.0.1",
    [int]$Port = 7788,
    [string]$GodotPath = "",
    [switch]$Headless,
    [switch]$ScriptedDemo,
    [switch]$AutoLogin,
    [string]$LogPath = ""
)

$ErrorActionPreference = "Stop"

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $LogPath = Join-Path $projectPath "client.log"
}


## Returns the Godot executable to run.
function Resolve-GodotPath {
    param([string]$RequestedPath)

    if (-not [string]::IsNullOrWhiteSpace($RequestedPath)) {
        if (Test-Path $RequestedPath) {
            return (Resolve-Path $RequestedPath).Path
        }
        throw "The Godot executable $RequestedPath does not exist."
    }

    if (-not [string]::IsNullOrWhiteSpace($env:GODOT_BIN)) {
        if (Test-Path $env:GODOT_BIN) {
            return (Resolve-Path $env:GODOT_BIN).Path
        }
        throw "The Godot executable of GODOT_BIN ($env:GODOT_BIN) does not exist."
    }

    $command = Get-Command godot -ErrorAction SilentlyContinue
    if ($null -ne $command) {
        return $command.Source
    }

    $candidates = Get-ChildItem -Path "D:\Dev" -Filter "Godot_v4.7*_console.exe" -ErrorAction SilentlyContinue
    if ($null -eq $candidates) {
        $candidates = Get-ChildItem -Path "D:\Dev" -Filter "Godot_v4.7*.exe" -ErrorAction SilentlyContinue
    }
    if ($null -ne $candidates) {
        return $candidates[0].FullName
    }

    throw "Godot was not found. Set GODOT_BIN or pass -GodotPath."
}


$godotExecutable = Resolve-GodotPath -RequestedPath $GodotPath

# The values go into the environment of the client, so the client reaches the
# server of the parameters without a rebuild.
$env:MMORPG3D_SERVER_ADDRESS = $Address
$env:MMORPG3D_SERVER_PORT = "$Port"

Write-Host ("Client: server {0}:{1}" -f $Address, $Port)
Write-Host "Godot:  $godotExecutable"
Write-Host "Log:    $LogPath"

$godotArguments = @("--path", $projectPath)
if ($Headless) {
    # The headless client runs the same scene without a window, so the check
    # works on a machine without a graphics adapter.
    $godotArguments = @("--headless", "--path", $projectPath)
}
if ($ScriptedDemo -or $AutoLogin) {
    # The arguments of the project go after the separator, so the scene reads
    # them from the user arguments of Godot.
    $godotArguments += "--"
    if ($ScriptedDemo) { $godotArguments += "--scripted-demo" }
    if ($AutoLogin) { $godotArguments += "--auto-login" }
}

# Godot writes its warnings to the standard error, and PowerShell turns the
# output of a native command into an error record. The warnings of the game
# are not a failure of the script, so the strict mode is switched off for the
# call. The exit code of the client is still passed through.
$ErrorActionPreference = "Continue"
& $godotExecutable @godotArguments 2>&1 | Tee-Object -FilePath $LogPath
exit $LASTEXITCODE
