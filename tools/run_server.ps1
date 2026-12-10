<#
.SYNOPSIS
Starts the headless game server of the project.

.DESCRIPTION
The script starts the server with a predictable port and a predictable
database mode, so the server and the client can be started without a rebuild
and without a database on the machine.

The port comes from the -Port parameter, and the database mode from the
-DatabaseMode parameter:

- auto    (default) asks for PostgreSQL and falls back to the in-memory
          repository when the native driver or the database is not there;
- postgres asks for PostgreSQL and stops the server when it is not there;
- memory  keeps the characters in the memory of the server process.

The values are also readable from the command line of the server itself
(--server-port= and --db-mode=) and from the environment
(MMORPG3D_SERVER_PORT and MMORPG3D_DB_MODE).

.PARAMETER Port
The UDP port of the ENet listener. The default is 7788.

.PARAMETER DatabaseMode
The storage of the characters: auto, postgres, or memory.

.PARAMETER CryptoMode
The arithmetic of the handshake: auto (the native module when it is there),
native (the native module, the GDScript of the project when it is not there),
or gdscript (the GDScript of the project).

.PARAMETER GodotPath
The Godot executable. The default is the GODOT_BIN environment variable, then
the first Godot 4.7 executable that the script finds.

.PARAMETER LogPath
The file of the log of the server. The default is server.log next to the
project.

.PARAMETER EnvFile
The file of the environment of the local machine. The default is
.env.local next to the project, when the file is there. The file holds the
keys of the database of the local machine (MMORPG3D_DB_HOST and the other
ones), and the values go into the environment of the server, so the mode
postgres finds the database without a manual setup. The file is outside
git, so the password of the machine never reaches the history.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_server.ps1 -Port 7788 -DatabaseMode auto
#>
param(
    [int]$Port = 7788,
    [ValidateSet("auto", "postgres", "memory")]
    [string]$DatabaseMode = "auto",
    [ValidateSet("auto", "native", "gdscript")]
    [string]$CryptoMode = "auto",
    [string]$GodotPath = "",
    [string]$LogPath = "",
    [string]$EnvFile = ""
)

$ErrorActionPreference = "Stop"

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $LogPath = Join-Path $projectPath "server.log"
}
if ([string]::IsNullOrWhiteSpace($EnvFile)) {
    $EnvFile = Join-Path $projectPath ".env.local"
}


## Puts the values of a file of the environment into the environment.
##
## The file holds one KEY=VALUE pair per line. A line that starts with a
## hash is a comment, and a line without an equals sign is ignored. The
## values of the file do not overwrite the values that are already in the
## environment, so the environment of the shell always wins.
function Import-EnvironmentFile {
    param([string]$Path)

    if (-not (Test-Path $Path)) {
        return
    }
    foreach ($line in Get-Content $Path) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith("#")) {
            continue
        }
        $separator = $trimmed.IndexOf("=")
        if ($separator -lt 1) {
            continue
        }
        $name = $trimmed.Substring(0, $separator).Trim()
        $value = $trimmed.Substring($separator + 1).Trim()
        if ([string]::IsNullOrWhiteSpace($name)) {
            continue
        }
        $current = [Environment]::GetEnvironmentVariable($name)
        if (-not [string]::IsNullOrWhiteSpace($current)) {
            continue
        }
        Set-Item -Path ("env:" + $name) -Value $value
    }
}

Import-EnvironmentFile -Path $EnvFile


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

# The values go into the environment of the server, so the server and the
# client agree on the port and on the mode without a rebuild.
$env:MMORPG3D_SERVER_PORT = "$Port"
$env:MMORPG3D_DB_MODE = $DatabaseMode
$env:MMORPG3D_CRYPTO_MODE = $CryptoMode

Write-Host "Server: port $Port, database mode $DatabaseMode, crypto mode $CryptoMode"
Write-Host "Godot:  $godotExecutable"
Write-Host "Log:    $LogPath"

# Godot writes its warnings to the standard error, and PowerShell turns the
# output of a native command into an error record. The warnings of the game
# are not a failure of the script, so the strict mode is switched off for the
# call. The exit code of the server is still checked.
$ErrorActionPreference = "Continue"
& $godotExecutable --headless --path $projectPath --scene "res://server/main/server_main.tscn" 2>&1 |
    Tee-Object -FilePath $LogPath
exit $LASTEXITCODE
