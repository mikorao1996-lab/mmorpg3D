<#
.SYNOPSIS
Builds the headless server of the project as a separate executable.

.DESCRIPTION
The script exports the server of the project with the preset "Headless Server",
so the server runs as its own executable without the editor. The export uses
the export templates of Godot 4.7.2 that are installed on the machine.

The build has four parts:

- the native driver of PostgreSQL is built for the release template, so the
  exported server can reach the database (the driver is optional: without it
  the server keeps the characters in the memory);
- the native module of the cryptography is built for the release template, so
  the handshake of the server runs in C++ and not in GDScript (the module is
  optional as well: without it the server keeps the GDScript and says so in
  the log of the start);
- the project is exported with the preset "Headless Server";
- the file override.cfg is written next to the executable, so the server
  starts the scene of the server instead of the scene of the client.

The server and the client are two processes in two directories: the server
runs from the directory of the build, and the client runs from the project.

.PARAMETER GodotPath
The Godot executable. The default is the GODOT_BIN environment variable, then
the first Godot 4.7 executable that the script finds.

.PARAMETER OutputDirectory
The directory of the build. The default is build/server inside the project.

.PARAMETER SkipNativeBuild
Skips the build of the native modules (the driver of PostgreSQL and the
module of the cryptography), so the script only exports the project. The
exported server then keeps the characters in the memory and the handshake
of the GDScript.

.PARAMETER Debug
Exports the debug template instead of the release template.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_server.ps1
#>
param(
    [string]$GodotPath = "",
    [string]$OutputDirectory = "",
    [switch]$SkipNativeBuild,
    [switch]$Debug
)

$ErrorActionPreference = "Stop"

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $projectPath "build\server"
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


## Builds the native driver of PostgreSQL for the release template.
##
## The driver is a GDExtension, and the exported server loads the build of
## the release template. The build needs the development files of
## PostgreSQL and the toolchain of the project.
function Build-NativeDriver {
    $nativePath = Join-Path $projectPath "native\postgres"
    $libraryName = "mmorpg3d_postgres.windows.template_release.x86_64.dll"
    $libraryPath = Join-Path $nativePath ("bin\windows\" + $libraryName)
    if (Test-Path $libraryPath) {
        Write-Host "Native:  $libraryName is already built"
        return
    }

    $postgresPath = $env:POSTGRESQL_PATH
    if ([string]::IsNullOrWhiteSpace($postgresPath)) {
        $postgresPath = "C:\Program Files\PostgreSQL\18"
    }
    if (-not (Test-Path (Join-Path $postgresPath "include\libpq-fe.h"))) {
        Write-Host "Native: skipped (the development files of PostgreSQL are not in $postgresPath)"
        return
    }

    Write-Host "Native: building the driver for the release template"
    $environment = "POSTGRESQL_PATH=$postgresPath"
    # The build needs the compiler of Visual Studio, so it runs inside the
    # shell of the developer prompt of Visual Studio.
    $scons = "scons"
    $python = Get-Command python -ErrorAction SilentlyContinue
    if ($null -ne $python) {
        $scons = "`"$($python.Source)`" -m SCons"
    }
    $command = $scons + " -C native/postgres platform=windows target=template_release arch=x86_64"
    cmd /c ("set " + $environment + " && " + $command)
    if ($LASTEXITCODE -ne 0) {
        throw "The build of the native driver failed."
    }
}


## Builds the native module of the cryptography for the release template.
##
## The module is a GDExtension of C++, and the exported server loads the
## build of the release template. The script of the module finds the shell of
## the developer prompt of Visual Studio and the Python of the machine by
## itself, and it checks that the library named in the .gdextension is on
## disk, so a build that did not write the library fails here and not later
## in the export.
function Build-NativeCrypto {
    $script = Join-Path $projectPath "native\crypto\build_all.ps1"
    if (-not (Test-Path $script)) {
        Write-Host "Native: skipped (the module of the cryptography is not in the project)"
        return
    }

    Write-Host "Native: building the module of the cryptography for the release template"
    & powershell -NoProfile -ExecutionPolicy Bypass -File $script -Target template_release
    if ($LASTEXITCODE -ne 0) {
        throw "The build of the module of the cryptography failed."
    }
}


## Checks that the library of the cryptography is in the export.
##
## The exported server falls back to the GDScript when the module is missing,
## and the fallback is only visible in the log of the start, so the build
## checks the file of the export itself and names it.
function Test-ExportedCrypto {
    $extensionPath = Join-Path $projectPath "native\crypto\crypto.gdextension"
    if (-not (Test-Path $extensionPath)) {
        return ""
    }
    foreach ($line in Get-Content $extensionPath) {
        if (-not $line.StartsWith("windows.release.x86_64 ")) {
            continue
        }
        $parts = $line.Split("=")
        if ($parts.Count -lt 2) {
            continue
        }
        $library = $parts[1].Trim().Trim('"')
        $name = Split-Path $library -Leaf
        $exported = Join-Path $OutputDirectory $name
        if (Test-Path $exported) {
            Write-Host "Native: the module of the cryptography is in the export ($name)"
            return $exported
        }
        Write-Host "Native: the module of the cryptography is NOT in the export ($name)"
        Write-Host "Native: the server of this export runs the handshake in GDScript"
        return ""
    }
    return ""
}


$godotExecutable = Resolve-GodotPath -RequestedPath $GodotPath
$executablePath = Join-Path $OutputDirectory "mmorpg3d-server.exe"

Write-Host "Godot:  $godotExecutable"
Write-Host "Output: $OutputDirectory"

if (-not $SkipNativeBuild) {
    Build-NativeDriver
    Build-NativeCrypto
}

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

# The export writes the executable and the package of the project next to
# each other, so the server runs without the editor.
$exportFlag = "--export-release"
if ($Debug) {
    $exportFlag = "--export-debug"
}

Write-Host "Export: $exportFlag"
& $godotExecutable --headless --path $projectPath $exportFlag "Headless Server" $executablePath
if ($LASTEXITCODE -ne 0) {
    throw "The export of the headless server failed."
}

# The exported project starts the scene of the client, so the file
# override.cfg next to the executable names the scene of the server.
$overridePath = Join-Path $OutputDirectory "override.cfg"
$overrideContent = "[application]" + [Environment]::NewLine + [Environment]::NewLine +
'run/main_scene="res://server/main/server_main.tscn"' + [Environment]::NewLine
[System.IO.File]::WriteAllText($overridePath, $overrideContent, (New-Object System.Text.UTF8Encoding($false)))

$cryptoLibrary = Test-ExportedCrypto

Write-Host "Server: $executablePath"
Write-Host "Run:    $executablePath --headless"
