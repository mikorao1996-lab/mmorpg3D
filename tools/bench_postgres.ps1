<#
.SYNOPSIS
Measures the login and the load of the server on PostgreSQL and in memory.

.DESCRIPTION
The script runs the same measurement twice: once with the mode postgres and
once with the mode memory, so the numbers of the two storages can be
compared.

The script has two parts:

- the login: the scenario tests/integration/postgres_persistence_probe.gd
  connects to the server in a new process and logs a character in. The
  script repeats the login a number of times and writes the time of every
  login, so the number is the median of a series and not a single sample;
- the load: the script runs the load test of the project
  (tools/run_load_test.ps1) with the bots of the production client net
  layer, so the numbers of the run are the numbers of the game.

The summary of every run goes into the directory of the run, so the numbers
can be read later.

.PARAMETER LoginRuns
The number of the logins of every mode. The default is 5.

.PARAMETER BotCount
The number of the bots of the load test. The default is 50.

.PARAMETER DurationSeconds
The time of the load phase of the load test. The default is 30 seconds.

.PARAMETER Port
The UDP port of the ENet listener. The default is 7788.

.PARAMETER GodotPath
The Godot executable. The default is the GODOT_BIN environment variable, then
the first Godot 4.7 executable that the script finds.

.PARAMETER OutputDirectory
The directory of the measurements. The default is logs/benchmarks/<date and
time> inside the project.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/bench_postgres.ps1
#>
param(
    [int]$LoginRuns = 5,
    [int]$BotCount = 50,
    [int]$DurationSeconds = 30,
    [int]$Port = 7788,
    [string]$GodotPath = "",
    [string]$OutputDirectory = ""
)

$ErrorActionPreference = "Stop"

[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$runId = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $projectPath "logs\benchmarks\$runId"
}
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null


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


## Returns the median of a list of numbers.
function Get-Median {
    param([double[]]$Values)

    if ($null -eq $Values -or $Values.Count -eq 0) {
        return -1
    }
    $sorted = @($Values | Sort-Object)
    $middle = [int][math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 1) {
        return [double]$sorted[$middle]
    }
    return ([double]$sorted[$middle - 1] + [double]$sorted[$middle]) / 2.0
}


## Returns the average of a list of numbers.
function Get-Average {
    param([double[]]$Values)

    if ($null -eq $Values -or $Values.Count -eq 0) {
        return -1
    }
    $sum = 0.0
    foreach ($value in $Values) {
        $sum += $value
    }
    return $sum / $Values.Count
}


## Returns the percentile of a list of numbers.
function Get-Percentile {
    param([double[]]$Values, [double]$Percentile)

    if ($null -eq $Values -or $Values.Count -eq 0) {
        return -1
    }
    $sorted = @($Values | Sort-Object)
    $index = [int][math]::Ceiling($Percentile / 100.0 * $sorted.Count) - 1
    if ($index -lt 0) { $index = 0 }
    if ($index -ge $sorted.Count) { $index = $sorted.Count - 1 }
    return [double]$sorted[$index]
}


## Stops the servers of the previous runs.
function Stop-Servers {
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like "*server_main.tscn*" -or $_.Name -like "mmorpg3d-server*" } |
        ForEach-Object {
            Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        }
    Start-Sleep -Seconds 2
}


## Starts the server in a mode and waits until it listens.
function Start-Server {
    param([string]$Mode, [string]$LogPath)

    $script = Join-Path $projectPath "tools\run_server.ps1"
    $arguments = @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $script,
        "-Port", "$Port", "-DatabaseMode", $Mode,
        "-GodotPath", $godotExecutable, "-LogPath", $LogPath
    )
    $process = Start-Process -FilePath "powershell" -ArgumentList $arguments -PassThru -WindowStyle Hidden -RedirectStandardOutput "$LogPath.out" -RedirectStandardError "$LogPath.err"
    $deadline = (Get-Date).AddSeconds(90)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path $LogPath) {
            $content = Get-Content $LogPath -Raw -ErrorAction SilentlyContinue
            if ($content -and $content -like "*ENet server listening*") {
                return $process
            }
        }
        if ($process.HasExited) {
            throw "The server in the mode $Mode stopped before it started listening."
        }
        Start-Sleep -Milliseconds 500
    }
    throw "The server in the mode $Mode did not start listening in 90 seconds."
}


## Runs the logins against a running server and returns the times.
function Measure-Logins {
    param([string]$Mode, [int]$Runs)

    $probe = "res://tests/integration/postgres_persistence_probe.gd"
    $times = @()
    for ($run = 0; $run -lt $Runs; $run++) {
        $identity = "user://bench_{0}_{1}.json" -f $Mode, $run
        $arguments = @(
            "--headless", "--path", "`"$projectPath`"",
            "--script", $probe, "--",
            "--server-address=127.0.0.1", "--server-port=$Port",
            "--phase=register", "--identity=$identity"
        )
        # Godot writes its warnings to the standard error, and PowerShell
        # turns the output of a native command into an error record. The
        # warnings of the game are not a failure of the measurement, so
        # the strict mode is switched off for the call.
        $ErrorActionPreference = "Continue"
        $output = & $godotExecutable @arguments 2>&1
        $ErrorActionPreference = "Stop"
        foreach ($line in $output) {
            if ("$line" -like "*login_ms=*") {
                $text = "$line"
                $start = $text.IndexOf("login_ms=") + 9
                $value = $text.Substring($start).Trim()
                if ($value -is [int] -or ($value -match "^-?\d+$")) {
                    $times += [double]$value
                }
            }
        }
    }
    return $times
}


$godotExecutable = Resolve-GodotPath -RequestedPath $GodotPath

Write-Host ("Benchmarks: {0} logins and {1} bots per mode" -f $LoginRuns, $BotCount)
Write-Host "Godot:  $godotExecutable"
Write-Host "Output: $OutputDirectory"

$results = @{}

foreach ($mode in @("postgres", "memory")) {
    Write-Host ""
    Write-Host "=== $mode ==="
    Stop-Servers

    $serverLog = Join-Path $OutputDirectory "server_$mode.log"
    $serverProcess = Start-Server -Mode $mode -LogPath $serverLog

    # The login of the measurement.
    $loginTimes = Measure-Logins -Mode $mode -Runs $LoginRuns
    $loginMedian = Get-Median $loginTimes
    $loginAverage = Get-Average $loginTimes
    $loginP95 = Get-Percentile $loginTimes 95
    Write-Host ("Login:  {0} logins, median {1} ms, mean {2} ms, p95 {3} ms" -f $loginTimes.Count, [math]::Round($loginMedian, 1), [math]::Round($loginAverage, 1), [math]::Round($loginP95, 1))

    # The load of the measurement.
    $loadDirectory = Join-Path $OutputDirectory "load_$mode"
    $loadScript = Join-Path $projectPath "tools\run_load_test.ps1"
    $loadArguments = @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $loadScript,
        "-BotCount", "$BotCount", "-Port", "$Port",
        "-DurationSeconds", "$DurationSeconds",
        "-DatabaseMode", $mode,
        "-GodotPath", $godotExecutable,
        "-OutputDirectory", "`"$loadDirectory`""
    )
    # The load test starts its own server, so the server of the login
    # measurement has to step aside before the load test runs.
    Stop-Servers

    & powershell @loadArguments 2>&1 | Tee-Object -FilePath (Join-Path $OutputDirectory "load_$mode.runner.log") | Out-Null

    $summaryPath = Join-Path $loadDirectory "summary.json"
    $loadSummary = $null
    if (Test-Path $summaryPath) {
        $loadSummary = Get-Content $summaryPath -Raw | ConvertFrom-Json
    }

    $results[$mode] = @{
        login = @{
            runs = $loginTimes.Count
            samples = $loginTimes
            median_ms = [math]::Round($loginMedian, 1)
            mean_ms = [math]::Round($loginAverage, 1)
            p95_ms = [math]::Round($loginP95, 1)
        }
        load = $loadSummary
    }

    Stop-Servers
}

$summary = @{
    generated_at = (Get-Date).ToString("o")
    login_runs = $LoginRuns
    bot_count = $BotCount
    duration_seconds = $DurationSeconds
    modes = $results
}

$summaryPath = Join-Path $OutputDirectory "benchmarks.json"
$summary | ConvertTo-Json -Depth 8 | Set-Content -Path $summaryPath -Encoding UTF8

Write-Host ""
Write-Host "=== summary ==="
foreach ($mode in @("postgres", "memory")) {
    $entry = $results[$mode]
    if ($null -eq $entry) { continue }
    Write-Host ("{0,-9} login median {1} ms, mean {2} ms" -f $mode, $entry.login.median_ms, $entry.login.mean_ms)
    if ($null -ne $entry.load) {
        Write-Host ("{0,-9} load: {1}" -f $mode, ($entry.load | ConvertTo-Json -Depth 4 -Compress))
    }
}
Write-Host ""
Write-Host "Summary: $summaryPath"
