<#
.SYNOPSIS
Builds the character models of the project into glTF binary files.

.DESCRIPTION
The script builds the character models with the code of the project itself
(tools/character_export/export_character.gd uses the same builder as the
client) and writes them into assets/characters:

- assets/characters/base_character.glb for the players;
- assets/characters/boss_character.glb for the mini-boss.

The same pipeline builds the models of the mobs: the exporter
(tools/character_export/export_mobs.gd) writes one model per kind of the mob
into assets/mobs, with the size of the kind taken from the registry of the
mobs. The models of the player and of the mini-boss stay as they are.

Nothing is downloaded and no external model is used, so the models carry no
license questions. After the export the script refreshes the import cache of
Godot, because the client loads the models as imported resources.

.PARAMETER GodotPath
The Godot executable. The default is the GODOT_BIN environment variable, then
the first Godot 4.7 executable that the script finds.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/export_character.ps1
#>
param(
    [string]$GodotPath = ""
)

$ErrorActionPreference = "Stop"

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path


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

Write-Host "Godot: $godotExecutable"

# The export itself. The script prints CHARACTER_EXPORT_OK when both models
# are written.
& $godotExecutable --headless --path $projectPath --script "res://tools/character_export/export_character.gd"
if ($LASTEXITCODE -ne 0) {
    throw "The export of the character models failed with the code $LASTEXITCODE."
}

# The models of the mobs come from the same pipeline. The script prints
# MOB_EXPORT_OK when every model of a kind of the mob is written.
& $godotExecutable --headless --path $projectPath --script "res://tools/character_export/export_mobs.gd"
if ($LASTEXITCODE -ne 0) {
    throw "The export of the mob models failed with the code $LASTEXITCODE."
}

# The client loads the models as imported resources, so the import cache of
# Godot has to know the new files.
& $godotExecutable --headless --path $projectPath --import | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "The import of the character models failed with the code $LASTEXITCODE."
}

$modelFiles = @(
    "assets/characters/base_character.glb",
    "assets/characters/boss_character.glb",
    "assets/mobs/training_slime.glb",
    "assets/mobs/training_wolf.glb",
    "assets/mobs/cave_rat.glb",
    "assets/mobs/bog_lurker.glb",
    "assets/mobs/venom_spider.glb",
    "assets/mobs/ruin_sentinel.glb"
)
foreach ($modelFile in $modelFiles) {
    $modelPath = Join-Path $projectPath $modelFile
    if (-not (Test-Path $modelPath)) {
        throw "The model $modelFile was not built."
    }
    $modelSize = (Get-Item $modelPath).Length
    Write-Host ("Model:  {0} ({1} bytes)" -f $modelFile, $modelSize)
}

Write-Host "CHARACTER_EXPORT_PIPELINE_OK"
exit 0
