<#
.SYNOPSIS
Builds the native crypto module of the project.

.DESCRIPTION
The module of the cryptography is a GDExtension of C++, and it is built in
two targets:

- template_debug, for the runs of the project from the editor;
- template_release, for the exported server.

The build needs the compiler of Visual Studio. The script finds the shell of
the developer prompt of Visual Studio itself, so it runs from an ordinary
PowerShell. The script checks the library that was built against the path of
the .gdextension of the project, so a build that did not write the library
of its target fails here and not later in the export.

The library is a build artifact and is not in the repository, so the script
has to run before the export of the server. The export preset of the server
keeps the folder native/crypto, so the module goes into the export as it is.

.PARAMETER Target
The target of the build: template_debug, template_release, or all of them.
The default is all of them.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File native/crypto/build_all.ps1

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File native/crypto/build_all.ps1 -Target template_release
#>
param(
    [ValidateSet("template_debug", "template_release", "all")]
    [string]$Target = "all"
)

$ErrorActionPreference = "Stop"

$modulePath = (Resolve-Path (Join-Path $PSScriptRoot ".")).Path
$extensionPath = Join-Path $modulePath "crypto.gdextension"


## Returns the command that runs SCons.
##
## The Python of the machine is looked for in the places where it lives,
## because the name python can also be the shortcut of the store of Windows.
function Resolve-SconsCommand {
    $python = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($null -ne $python -and $python.Source -notlike "*WindowsApps*") {
        return '"{0}" -m SCons' -f $python.Source
    }

    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python312\python.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python311\python.exe"),
        "C:\Python312\python.exe",
        "C:\Python311\python.exe"
    )
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) {
            return '"{0}" -m SCons' -f $candidate
        }
    }

    $launcher = Get-Command py.exe -ErrorAction SilentlyContinue
    if ($null -ne $launcher) {
        return '"{0}" -3 -m SCons' -f $launcher.Source
    }
    return "scons"
}


## Returns the path of the shell of the developer prompt of Visual Studio.
##
## The path is empty when the compiler is already in the path of the shell.
function Resolve-DeveloperPrompt {
    $compiler = Get-Command cl.exe -ErrorAction SilentlyContinue
    if ($null -ne $compiler) {
        return ""
    }

    $programFilesX86 = [Environment]::GetEnvironmentVariable("ProgramFiles(x86)")
    $vswhere = Join-Path $programFilesX86 "Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $installation = & $vswhere -latest -products * -property installationPath
        if ($installation) {
            $prompt = Join-Path $installation "VC\Auxiliary\Build\vcvars64.bat"
            if (Test-Path $prompt) {
                return $prompt
            }
        }
    }

    $candidates = @(
        "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat",
        "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat",
        "C:\Program Files\Microsoft Visual Studio\2022\Professional\VC\Auxiliary\Build\vcvars64.bat",
        "C:\Program Files\Microsoft Visual Studio\2022\Enterprise\VC\Auxiliary\Build\vcvars64.bat"
    )
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) {
            return $candidate
        }
    }
    return ""
}


## Builds the module for one target.
function Build-Target {
    param([string]$BuildTarget)

    Write-Host "Native: building the crypto module for $BuildTarget"
    $command = '{0} -C "{1}" platform=windows target={2} arch=x86_64' -f (Resolve-SconsCommand), $modulePath, $BuildTarget

    $prompt = Resolve-DeveloperPrompt
    if ([string]::IsNullOrWhiteSpace($prompt)) {
        Write-Host "Native: the compiler of Visual Studio is not in the path"
        cmd /c $command
    }
    else {
        Write-Host "Native: the compiler of Visual Studio comes from $prompt"
        cmd /c ('call "{0}" && {1}' -f $prompt, $command)
    }
    if ($LASTEXITCODE -ne 0) {
        throw "The build of the crypto module for $BuildTarget failed."
    }
}


## Returns the name of the feature of a target, as the .gdextension names it.
##
## The target of the build is called template_debug and template_release, and
## the .gdextension names the same libraries debug and release.
function Get-FeatureName {
    param([string]$BuildTarget)

    if ($BuildTarget -eq "template_debug") {
        return "debug"
    }
    if ($BuildTarget -eq "template_release") {
        return "release"
    }
    return $BuildTarget
}


## Returns the path of the library of a target, as the .gdextension names it.
function Read-LibraryPath {
    param([string]$BuildTarget)

    $key = "windows.$(Get-FeatureName -BuildTarget $BuildTarget).x86_64"
    foreach ($line in Get-Content $extensionPath) {
        if ($line.StartsWith("$key ")) {
            $parts = $line.Split("=")
            if ($parts.Count -ge 2) {
                return $parts[1].Trim().Trim('"')
            }
        }
    }
    return ""
}


## Checks that the library of the .gdextension of the project is on disk.
##
## The .gdextension names the library of every target, so a build that did
## not write the library of its target is caught here and not in the export.
function Test-Library {
    param([string]$BuildTarget)

    $libraryPath = Read-LibraryPath -BuildTarget $BuildTarget
    if ([string]::IsNullOrWhiteSpace($libraryPath)) {
        throw "The .gdextension does not name a library for $BuildTarget."
    }
    $projectPath = (Resolve-Path (Join-Path $modulePath "..\..")).Path
    $filePath = Join-Path $projectPath $libraryPath.Replace("res://", "")
    if (-not (Test-Path $filePath)) {
        throw "The library of the .gdextension is not on disk: $libraryPath"
    }
    Write-Host "Native: $libraryPath is ready"
}


$targets = @()
if ($Target -eq "all") {
    $targets = @("template_debug", "template_release")
}
else {
    $targets = @($Target)
}

foreach ($buildTarget in $targets) {
    Build-Target -BuildTarget $buildTarget
    Test-Library -BuildTarget $buildTarget
}

Write-Host "Native: the crypto module is built"
