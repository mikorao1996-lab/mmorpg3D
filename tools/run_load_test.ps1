<#
.SYNOPSIS
Runs the load test of the project with headless bots.

.DESCRIPTION
The script starts the headless server of the project through
tools/run_server.ps1, starts a number of headless bots against it, and
collects the numbers of the run.

Every bot is a Godot process with the production client net layer inside, so
a bot speaks the protocol of version 13 to the server exactly like the
windowed client does: the key exchange of X25519, the password of the
character, the world snapshots of the zone, and the simple actions of a
player. Every bot keeps its identity in its own directory of user://, so the
bots never overwrite the identity of each other.

The run has two phases:

- the login phase: the bots are started with a pause between them, so the
  login of one bot does not push the login of the next one out of the
  handshake timeout of the server. The server hashes a password and runs the
  key exchange of X25519 in its own thread, so the logins are serialized;
- the load phase: the runner waits until every bot is in the world, writes
  the signal file, and all the bots play at the same time for the time of the
  run.

The script writes the log of the server, the log of every bot, the report of
every bot, the metrics of the server process, and the summary of the run into
the directory of the run.

.PARAMETER BotCount
The number of the bots of the run. The default is 50.

.PARAMETER Port
The UDP port of the ENet listener. The default is 7788.

.PARAMETER Address
The address of the server. The default is 127.0.0.1.

.PARAMETER DurationSeconds
The time of the load phase, so the time every bot plays in the world. The
default is 30 seconds.

.PARAMETER ConnectTimeoutSeconds
The time the runner waits for the bots to log in. The default is 300.

.PARAMETER StaggerMilliseconds
The pause between the starts of two bots. The default is 3000 milliseconds,
which is a little more than the cost of one login on the server.

.PARAMETER DatabaseMode
The storage of the characters of the server: auto, postgres, or memory. The
default is memory, so the run does not need a database.

.PARAMETER CryptoMode
The arithmetic of the handshake of the server: auto, native, or gdscript.
The default is auto, so the server takes the native module when it is there
and the GDScript of the project otherwise.

.PARAMETER GodotPath
The Godot executable. The default is the GODOT_BIN environment variable, then
the first Godot 4.7 executable that the script finds.

.PARAMETER OutputDirectory
The directory of the run. The default is logs/load_test/<date and time>
inside the project.

.PARAMETER ReconnectBotCount
The number of the bots that lose their connection in the middle of the run
and come back. The default is 0, so the run has no reconnect at all.

.PARAMETER ReconnectAtSeconds
The time of the load phase when the bots lose their connection. The default
is -1, so the signal goes in the middle of the load phase.

.PARAMETER ReconnectTimeoutSeconds
The time a bot waits for its new session before it gives up. The default is
60 seconds.

.PARAMETER ReconnectDelaySeconds
The time between the loss of the connection and the new connection of a bot.
The default is 0.5 seconds.

.PARAMETER RecomputeOnly
Rebuilds the summary of a run that is already on disk, without a new load.
The parameter is used with -OutputDirectory of a finished run, so the numbers
of the summary can be recalculated after the logs of the run are read again.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_load_test.ps1 -BotCount 50
#>
param(
    [int]$BotCount = 50,
    [int]$Port = 7788,
    [string]$Address = "127.0.0.1",
    [int]$DurationSeconds = 30,
    [int]$ConnectTimeoutSeconds = 300,
    [int]$StaggerMilliseconds = 3000,
    [ValidateSet("auto", "postgres", "memory")]
    [string]$DatabaseMode = "memory",
    [ValidateSet("auto", "native", "gdscript")]
    [string]$CryptoMode = "auto",
    [string]$GodotPath = "",
    [string]$OutputDirectory = "",
    [int]$ReconnectBotCount = 0,
    [int]$ReconnectAtSeconds = -1,
    [int]$ReconnectTimeoutSeconds = 60,
    [double]$ReconnectDelaySeconds = 0.5,
    [switch]$RecomputeOnly
)

$ErrorActionPreference = "Stop"

# The numbers of the run go into a CSV file, so the culture of the machine
# must not put a comma into a decimal number.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$projectPath = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$runId = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $projectPath "logs\load_test\$runId"
}
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$reportDirectory = Join-Path $OutputDirectory "reports"
$botLogDirectory = Join-Path $OutputDirectory "bots"
$readyDirectory = Join-Path $OutputDirectory "ready"
New-Item -ItemType Directory -Force -Path $reportDirectory | Out-Null
New-Item -ItemType Directory -Force -Path $botLogDirectory | Out-Null
New-Item -ItemType Directory -Force -Path $readyDirectory | Out-Null
$goFile = Join-Path $OutputDirectory "GO"
$reconnectFile = Join-Path $OutputDirectory "RECONNECT"
$serverLog = Join-Path $OutputDirectory "server.log"
$serverStdout = Join-Path $OutputDirectory "server_stdout.log"
$metricsFile = Join-Path $OutputDirectory "server_metrics.csv"
$summaryFile = Join-Path $OutputDirectory "summary.md"
$summaryJsonFile = Join-Path $OutputDirectory "summary.json"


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

    $candidates = Get-ChildItem -Path "D:Dev" -Filter "Godot_v4.7*_console.exe" -ErrorAction SilentlyContinue
    if ($null -eq $candidates) {
        $candidates = Get-ChildItem -Path "D:Dev" -Filter "Godot_v4.7*.exe" -ErrorAction SilentlyContinue
    }
    if ($null -ne $candidates) {
        return $candidates[0].FullName
    }

    throw "Godot was not found. Set GODOT_BIN or pass -GodotPath."
}


## Returns the process of the engine that a wrapper process started.
##
## The server runs inside tools/run_server.ps1, so the engine is a child of
## the PowerShell process of the script. The console build of Godot starts the
## real engine as a child of its own, so the engine of the run is the deepest
## process of the tree. The metrics of the run belong to the engine, so the
## runner needs its process.
function Get-EngineChildProcess {
    param([int]$ParentProcessId)

    $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$ParentProcessId" -ErrorAction SilentlyContinue)
    foreach ($child in $children) {
        if ($child.Name -like "Godot*") {
            $engineProcessId = Get-EngineChildProcess -ParentProcessId $child.ProcessId
            if ($engineProcessId -ne 0) {
                return $engineProcessId
            }
            return $child.ProcessId
        }
    }
    return 0
}


## Returns the value of a percentile of a list of numbers.
function Get-Percentile {
    param([double[]]$Values, [double]$Percentile)

    if ($null -eq $Values -or $Values.Count -eq 0) {
        return -1
    }
    $sorted = @($Values | Sort-Object)
    $index = [int][math]::Ceiling($Percentile / 100.0 * $sorted.Count) - 1
    if ($index -lt 0) {
        $index = 0
    }
    if ($index -ge $sorted.Count) {
        $index = $sorted.Count - 1
    }
    return [double]$sorted[$index]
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


$godotExecutable = Resolve-GodotPath -RequestedPath $GodotPath
$serverScript = Join-Path $projectPath "tools\run_server.ps1"
$serverProcess = $null
$serverEngineProcessId = 0

# The bots that take part in the check of the reconnect are the bots
# whose number fits the step, so the runner chooses how many bots of the run
# lose their connection.
$reconnectStride = 0
if ($ReconnectBotCount -gt 0) {
    $reconnectStride = [math]::Max(1, [int][math]::Ceiling($BotCount / $ReconnectBotCount))
}
$reconnectAtSeconds = $ReconnectAtSeconds
if ($reconnectAtSeconds -lt 0) {
    $reconnectAtSeconds = [int][math]::Max(1, [math]::Floor($DurationSeconds / 2))
}

Write-Host ("Load test: {0} bots, server {1}:{2}, database {3}, crypto {4}" -f $BotCount, $Address, $Port, $DatabaseMode, $CryptoMode)
if ($reconnectStride -gt 0) {
    Write-Host ("Reconnect: every {0} bot drops its connection at {1} s of the load" -f $reconnectStride, $reconnectAtSeconds)
}
Write-Host "Godot:  $godotExecutable"
Write-Host "Output: $OutputDirectory"

# The recompute mode rebuilds the summary of a run that is already on disk.
# The load of the run is not repeated, so the numbers of the summary can be
# corrected after the logs of the run are read again.
if ($RecomputeOnly) {
    $previousSummaryPath = Join-Path $OutputDirectory "summary.json"
    if (-not (Test-Path $previousSummaryPath)) {
        throw "The summary $previousSummaryPath does not exist, so there is nothing to recompute."
    }
    $previousSummary = Get-Content $previousSummaryPath -Raw | ConvertFrom-Json
    $runId = [string]$previousSummary.run_id
    $botLaunchTimes = @([datetimeoffset]::Parse([string]$previousSummary.started_at))
    $loginSeconds = [double]$previousSummary.login_seconds
    $loadStart = $botLaunchTimes[0]
    $serverStartTime = $botLaunchTimes[0]
    Write-Host "Recompute: the summary of the run $runId is rebuilt from the files of the run"
}

# The server is started through the script of the project, so the run uses
# the same start path as a manual run.
try {
if (-not $RecomputeOnly) {
$serverArguments = @(
    "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $serverScript,
    "-Port", "$Port", "-DatabaseMode", $DatabaseMode,
    "-CryptoMode", $CryptoMode,
    "-GodotPath", $godotExecutable, "-LogPath", $serverLog
)
$serverProcess = Start-Process -FilePath "powershell" -ArgumentList $serverArguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $serverStdout -RedirectStandardError (Join-Path $OutputDirectory "server_stderr.log")

# The engine is a child of the PowerShell process of the script, so the
# runner waits for it before it measures anything.
$serverDeadline = (Get-Date).AddSeconds(60)
while ((Get-Date) -lt $serverDeadline) {
    if ($serverProcess.HasExited) {
        throw "The server stopped before it started listening. See $serverLog"
    }
    $serverEngineProcessId = Get-EngineChildProcess -ParentProcessId $serverProcess.Id
    if ($serverEngineProcessId -ne 0) {
        break
    }
    Start-Sleep -Milliseconds 250
}
if ($serverEngineProcessId -eq 0) {
    throw "The engine of the server was not found. See $serverLog"
}

# The server is ready when it writes the line about the listener.
$serverDeadline = (Get-Date).AddSeconds(60)
$serverReady = $false
while ((Get-Date) -lt $serverDeadline) {
    if (Test-Path $serverLog) {
        $content = Get-Content $serverLog -Raw -ErrorAction SilentlyContinue
        if ($content -and $content -match "ENet server listening on port $Port") {
            $serverReady = $true
            break
        }
    }
    Start-Sleep -Milliseconds 250
}
if (-not $serverReady) {
    throw "The server did not start listening on the port $Port. See $serverLog"
}
Write-Host "Server: ready (engine process $serverEngineProcessId)"
$serverStartTime = Get-Date

$botProcesses = @()
$botLaunchTimes = @()

for ($botId = 0; $botId -lt $BotCount; $botId++) {
    $botArguments = '--headless --path "{0}" --scene res://tests/bots/load_bot.tscn -- --bot-id={1} --bot-count=1 --run-id="{2}" --duration={3} --connect-timeout={4} --report-dir="{5}" --ready-dir="{6}" --go-file="{7}" --server-address={8} --server-port={9} --reconnect-file="{10}" --reconnect-stride={11} --reconnect-offset=0 --reconnect-delay={12} --reconnect-timeout={13}' -f $projectPath, $botId, $runId, $DurationSeconds, $ConnectTimeoutSeconds, $reportDirectory, $readyDirectory, $goFile, $Address, $Port, $reconnectFile, $reconnectStride, $ReconnectDelaySeconds, $ReconnectTimeoutSeconds
    $botStdout = Join-Path $botLogDirectory ("bot_{0:d4}.out.log" -f $botId)
    $botStderr = Join-Path $botLogDirectory ("bot_{0:d4}.err.log" -f $botId)
    $botProcess = Start-Process -FilePath $godotExecutable -ArgumentList $botArguments -PassThru -WindowStyle Hidden -RedirectStandardOutput $botStdout -RedirectStandardError $botStderr
    $botProcesses += $botProcess
    $botLaunchTimes += (Get-Date)
    if ($StaggerMilliseconds -gt 0 -and $botId -lt ($BotCount - 1)) {
        Start-Sleep -Milliseconds $StaggerMilliseconds
    }
}
Write-Host "Bots:   $BotCount processes started"

# The runner waits for the bots to log in. The server hashes the password and
# runs the key exchange in its own thread, so the logins are serialized and
# the wait can take a while.
$loginDeadline = (Get-Date).AddSeconds($ConnectTimeoutSeconds)
$readyCount = 0
while ((Get-Date) -lt $loginDeadline) {
    $readyFiles = @(Get-ChildItem -Path $readyDirectory -Filter "*.ready" -ErrorAction SilentlyContinue)
    $readyCount = $readyFiles.Count
    if ($readyCount -ge $BotCount) {
        break
    }
    $alive = 0
    $exited = 0
    foreach ($botProcess in $botProcesses) {
        if (-not $botProcess.HasExited) {
            $alive += 1
        }
        else {
            $exited += 1
        }
    }
    # A bot that stopped will never log in, so the runner stops the wait
    # when no bot is left.
    if ($alive -eq 0) {
        break
    }
    Start-Sleep -Milliseconds 500
}
$loginSeconds = [math]::Round(((Get-Date) - $botLaunchTimes[0]).TotalSeconds, 1)
Write-Host "Logins: $readyCount of $BotCount bots are in the world after $loginSeconds s"

# The signal starts the load phase. Every bot that is in the world plays
# from this moment, so the load of the run is the load of the whole set.
$loadStart = Get-Date
Set-Content -Path $goFile -Value $loadStart.ToString("o") -Encoding UTF8
Write-Host "Load:   started at $loadStart"

# The metrics of the server process are sampled every second, so the report
# can show the load of the server and a possible degradation over the time.
"t_seconds,cpu_seconds,cpu_percent,working_set_mb,private_mb" | Set-Content -Path $metricsFile -Encoding UTF8
$previousCpu = 0.0
$previousSampleTime = Get-Date
$sampleSeconds = 0
while ($true) {
    $alive = 0
    foreach ($botProcess in $botProcesses) {
        if (-not $botProcess.HasExited) {
            $alive += 1
        }
    }
    $serverProcessInfo = Get-Process -Id $serverEngineProcessId -ErrorAction SilentlyContinue
    if ($null -ne $serverProcessInfo) {
        $now = Get-Date
        $elapsed = ($now - $previousSampleTime).TotalSeconds
        $cpuSeconds = $serverProcessInfo.CPU
        $cpuPercent = 0.0
        if ($sampleSeconds -eq 0) {
            # The first row holds the average of the server since it started,
            # so the login phase of the run is part of the numbers.
            $sinceStart = ($now - $serverStartTime).TotalSeconds
            if ($sinceStart -gt 0) {
                $cpuPercent = [math]::Round(($cpuSeconds / $sinceStart) * 100.0, 1)
            }
        }
        elseif ($elapsed -gt 0) {
            $cpuPercent = [math]::Round((($cpuSeconds - $previousCpu) / $elapsed) * 100.0, 1)
        }
        $previousCpu = $cpuSeconds
        $previousSampleTime = $now
        $sampleSeconds += 1
        $row = "{0},{1},{2},{3},{4}" -f $sampleSeconds, [math]::Round($cpuSeconds, 2), $cpuPercent, [math]::Round($serverProcessInfo.WorkingSet64 / 1MB, 1), [math]::Round($serverProcessInfo.PrivateMemorySize64 / 1MB, 1)
        Add-Content -Path $metricsFile -Value $row -Encoding UTF8
    }
    if ($alive -eq 0) {
        break
    }
    # The signal of the reconnect goes in the middle of the load phase, so
    # the bots that lose their connection do it under the load of the run.
    if ($reconnectStride -gt 0 -and -not (Test-Path $reconnectFile)) {
        if (((Get-Date) - $loadStart).TotalSeconds -ge $reconnectAtSeconds) {
            Set-Content -Path $reconnectFile -Value (Get-Date).ToString("o") -Encoding UTF8
            Write-Host ("Reconnect: the signal went at {0} s of the load" -f [math]::Round(((Get-Date) - $loadStart).TotalSeconds, 1))
        }
    }
    Start-Sleep -Seconds 1
}
Write-Host "Load:   finished"
}

# The reports of the bots are the source of the numbers of the run.
$reports = @()
Get-ChildItem -Path $reportDirectory -Filter "bot_*.json" -ErrorAction SilentlyContinue | ForEach-Object {
    $parsed = Get-Content $_.FullName -Raw | ConvertFrom-Json
    $reports += $parsed
}
$reports = @($reports | Sort-Object { $_.bot_id })

$connectedReports = @($reports | Where-Object { $_.connected })
$failedReports = @($reports | Where-Object { -not $_.connected })

$handshakeTimes = @($connectedReports | ForEach-Object { [double]$_.handshake_ms })
$keyExchangeTimes = @($connectedReports | ForEach-Object { [double]$_.key_exchange_ms })
$helloTimes = @($connectedReports | ForEach-Object { [double]$_.hello_ms })
$snapshotRates = @($connectedReports | ForEach-Object { [double]$_.snapshot_rate_hz })
$eventRates = @($connectedReports | ForEach-Object { [double]$_.event_rate_hz })
$snapshotSizes = @($connectedReports | ForEach-Object { [double]$_.avg_snapshot_bytes })
$maxSnapshotSizes = @($connectedReports | ForEach-Object { [double]$_.max_snapshot_bytes })
$totalSnapshotPackets = 0
$totalSnapshotBytes = 0
$totalEventPackets = 0
$loadSnapshotPackets = 0
$loadSnapshotBytes = 0
$movementRequests = 0
$attackRequests = 0
$attackAccepted = 0
$attackRejected = 0
$inventoryRequests = 0
$inventoryAccepted = 0
$inventoryRejected = 0
foreach ($report in $connectedReports) {
    $totalSnapshotPackets += [int]$report.snapshot_packets
    $totalSnapshotBytes += [int64]$report.snapshot_bytes
    $totalEventPackets += [int]$report.event_packets
    # The counters of the load phase hold the traffic of the phase, so they
    # show the load of the run and not the traffic of the login.
    $loadSnapshotPackets += [int]$report.load_snapshot_packets
    $loadSnapshotBytes += [int64]$report.load_snapshot_bytes
    $movementRequests += [int]$report.movement_requests
    $attackRequests += [int]$report.attack_requests
    $attackAccepted += [int]$report.attack_accepted
    $attackRejected += [int]$report.attack_rejected
    $inventoryRequests += [int]$report.inventory_requests
    $inventoryAccepted += [int]$report.inventory_accepted
    $inventoryRejected += [int]$report.inventory_rejected
}
$loadSeconds = 0.0
if ($connectedReports.Count -gt 0) {
    $loadSeconds = [math]::Max(($connectedReports | Measure-Object -Property load_seconds -Maximum).Maximum, 0.001)
}

# The degradation of the load: the rate of the snapshots of the first five
# seconds of the load against the rate of the last five seconds.
$firstWindowSnapshots = 0
$firstWindowSeconds = 0
$lastWindowSnapshots = 0
$lastWindowSeconds = 0
foreach ($report in $connectedReports) {
    $buckets = @($report.buckets)
    if ($buckets.Count -eq 0) {
        continue
    }
    foreach ($bucket in $buckets) {
        if ($bucket.t_seconds -lt 5) {
            $firstWindowSnapshots += [int]$bucket.snapshots
            $firstWindowSeconds += 1
        }
    }
    foreach ($bucket in $buckets) {
        if ($bucket.t_seconds -ge ($buckets.Count - 5)) {
            $lastWindowSnapshots += [int]$bucket.snapshots
            $lastWindowSeconds += 1
        }
    }
}
$firstWindowRate = 0.0
if ($firstWindowSeconds -gt 0) {
    $firstWindowRate = [math]::Round($firstWindowSnapshots / $firstWindowSeconds, 2)
}
$lastWindowRate = 0.0
if ($lastWindowSeconds -gt 0) {
    $lastWindowRate = [math]::Round($lastWindowSnapshots / $lastWindowSeconds, 2)
}

# The metrics of the server process during the load phase.
$metrics = @()
if (Test-Path $metricsFile) {
    Import-Csv $metricsFile | Where-Object { $_.t_seconds -ne "" } | ForEach-Object {
        $metrics += [pscustomobject]@{
            t = [double]$_.t_seconds
            cpu_percent = [double]$_.cpu_percent
            working_set_mb = [double]$_.working_set_mb
            private_mb = [double]$_.private_mb
        }
    }
}
# The sampling of the server starts with the load phase, so every row of the
# metrics belongs to the load.
$loadPhaseStart = [math]::Round(($loadStart - $botLaunchTimes[0]).TotalSeconds, 1)
$loadMetrics = @($metrics)
# The first row of the metrics holds the average of the server since it
# started, so it carries the load of the login phase. The rows after it
# belong to the load phase alone.
$loginCpuPercent = 0.0
if ($loadMetrics.Count -gt 0) {
    $loginCpuPercent = [double]$loadMetrics[0].cpu_percent
}
$loadCpuValues = @()
if ($loadMetrics.Count -gt 1) {
    $loadCpuValues = @($loadMetrics | Select-Object -Skip 1 | ForEach-Object { [double]$_.cpu_percent })
}
$cpuValues = $loadCpuValues
$memoryValues = @($loadMetrics | ForEach-Object { [double]$_.working_set_mb })
$peakMemory = 0.0
if ($memoryValues.Count -gt 0) {
    $peakMemory = [math]::Round(($memoryValues | Measure-Object -Maximum).Maximum, 1)
}

# The refusals and the errors of the server.
$serverLogContent = ""
if (Test-Path $serverLog) {
    $serverLogContent = Get-Content $serverLog -Raw
}
$rateLimitCount = ([regex]::Matches($serverLogContent, "Rate limit exceeded")).Count
$handshakeTimeoutCount = ([regex]::Matches($serverLogContent, "Handshake timeout")).Count
$rejectedHandshakeCount = ([regex]::Matches($serverLogContent, "Rejected handshake")).Count
$rejectedPacketCount = ([regex]::Matches($serverLogContent, "Rejected (unprotected|protected) packet")).Count
$authenticatedCount = ([regex]::Matches($serverLogContent, "authenticated as")).Count
$leftCount = ([regex]::Matches($serverLogContent, "left the server")).Count
$rejectionReasons = @{}
foreach ($report in $failedReports) {
    $reason = [string]$report.failure_reason
    if ([string]::IsNullOrWhiteSpace($reason)) {
        $reason = "unknown"
    }
    if ($rejectionReasons.ContainsKey($reason)) {
        $rejectionReasons[$reason] += 1
    }
    else {
        $rejectionReasons[$reason] = 1
    }
}

# The number of the bots that were in the world in every second of the load.
$loadStartUnix = 0.0
$loadEndUnix = 0.0
foreach ($report in $connectedReports) {
    $start = [double]$report.load_started_at_unix
    $end = [double]$report.finished_at_unix
    if ($start -gt $loadStartUnix) {
        $loadStartUnix = $start
    }
    if ($end -gt $loadEndUnix) {
        $loadEndUnix = $end
    }
}
$peakCcu = 0
$ccuSamples = @()
if ($connectedReports.Count -gt 0) {
    $moment = $loadStartUnix
    while ($moment -le $loadEndUnix) {
        $count = 0
        foreach ($report in $connectedReports) {
            if ([double]$report.connected_at_unix -le $moment -and [double]$report.finished_at_unix -ge $moment) {
                $count += 1
            }
        }
        $ccuSamples += [pscustomobject]@{
            t_seconds = [math]::Round($moment - $loadStartUnix, 1)
            ccu = $count
        }
        if ($count -gt $peakCcu) {
            $peakCcu = $count
        }
        $moment += 1.0
    }
}
"t_seconds,ccu" | Set-Content -Path (Join-Path $OutputDirectory "ccu_timeline.csv") -Encoding UTF8
foreach ($sample in $ccuSamples) {
    Add-Content -Path (Join-Path $OutputDirectory "ccu_timeline.csv") -Value ("{0},{1}" -f $sample.t_seconds, $sample.ccu) -Encoding UTF8
}

# The numbers of the reconnect: the bots that lost their connection in
# the middle of the load and came back.
$reconnectReports = @($connectedReports | Where-Object { $_.reconnect_attempted })
$reconnectSucceeded = @($reconnectReports | Where-Object { $_.reconnect_succeeded })
$reconnectTimes = @($reconnectSucceeded | ForEach-Object { [double]$_.reconnect_ms })
$reconnectConnectTimes = @($reconnectSucceeded | ForEach-Object { [double]$_.reconnect_connect_ms })
$reconnectRejections = 0
$reconnectStateMatched = 0
$reconnectIdentityStable = 0
foreach ($report in $reconnectReports) {
    $reconnectRejections += [int]$report.reconnect_rejections
    if ($report.reconnect_succeeded) {
        # Only a bot that came back has a state to compare.
        if ($report.reconnect_state_matched) {
            $reconnectStateMatched += 1
        }
        if ($report.reconnect_identity_stable) {
            $reconnectIdentityStable += 1
        }
    }
}
$reconnectFailed = $reconnectReports.Count - $reconnectSucceeded.Count

# The releases of the sessions of the server. The log of the server carries
# the moment of every release of a character, so the delay between the loss
# of the connection of a client and the release of its character belongs to
# the server and can be measured with the clock of the machine.
$releasesByCharacter = @{}
$releaseMatches = [regex]::Matches(
    $serverLogContent,
    "Session release: character=(\S+) peer=\d+ reason=(\S+) at_unix=([\d\.]+)"
)
foreach ($releaseMatch in $releaseMatches) {
    $releasedCharacter = $releaseMatch.Groups[1].Value
    if (-not $releasesByCharacter.ContainsKey($releasedCharacter)) {
        $releasesByCharacter[$releasedCharacter] = @()
    }
    $releasesByCharacter[$releasedCharacter] += [pscustomobject]@{
        reason = $releaseMatch.Groups[2].Value
        at_unix = [double]$releaseMatch.Groups[3].Value
    }
}

# The stages of the reconnect: the detection of the loss of the connection
# on the server, the new connection of the client, the exchange of the keys,
# the handshake of the world, and the first snapshot of the world.
$reconnectReleaseTimes = @()
$reconnectKeyExchangeTimes = @()
$reconnectHandshakeTimes = @()
$reconnectWorldEntryTimes = @()
$reconnectReleaseReasons = @{}
foreach ($report in $reconnectSucceeded) {
    $keyExchange = [double]$report.reconnect_key_exchange_ms
    if ($keyExchange -ge 0) {
        $reconnectKeyExchangeTimes += $keyExchange
    }
    $handshake = [double]$report.reconnect_handshake_ms
    if ($handshake -ge 0) {
        $reconnectHandshakeTimes += $handshake
    }
    $worldEntry = [double]$report.reconnect_world_entry_ms
    if ($worldEntry -ge 0) {
        $reconnectWorldEntryTimes += $worldEntry
    }
    $droppedAt = [double]$report.reconnect_dropped_at_unix
    $releasedCharacter = [string]$report.reconnect_character_id_before
    if ($droppedAt -le 0 -or -not $releasesByCharacter.ContainsKey($releasedCharacter)) {
        continue
    }
    foreach ($release in $releasesByCharacter[$releasedCharacter]) {
        if ([double]$release.at_unix -lt ($droppedAt - 1.0)) {
            continue
        }
        $reconnectReleaseTimes += ([double]$release.at_unix - $droppedAt) * 1000.0
        $releaseReason = [string]$release.reason
        if ($reconnectReleaseReasons.ContainsKey($releaseReason)) {
            $reconnectReleaseReasons[$releaseReason] += 1
        }
        else {
            $reconnectReleaseReasons[$releaseReason] = 1
        }
        break
    }
}

$summary = [ordered]@{
    run_id = $runId
    started_at = $botLaunchTimes[0].ToString("o")
    bots_requested = $BotCount
    bots_connected = $connectedReports.Count
    bots_failed = $failedReports.Count
    peak_ccu = $peakCcu
    failures = $rejectionReasons
    duration_seconds = $DurationSeconds
    stagger_milliseconds = $StaggerMilliseconds
    crypto_mode = $CryptoMode
    login_seconds = $loginSeconds
    handshake_ms_min = [math]::Round((Get-Percentile $handshakeTimes 0), 1)
    handshake_ms_median = [math]::Round((Get-Percentile $handshakeTimes 50), 1)
    handshake_ms_p95 = [math]::Round((Get-Percentile $handshakeTimes 95), 1)
    handshake_ms_max = [math]::Round((Get-Percentile $handshakeTimes 100), 1)
    key_exchange_ms_median = [math]::Round((Get-Percentile $keyExchangeTimes 50), 1)
    hello_ms_median = [math]::Round((Get-Percentile $helloTimes 50), 1)
    snapshot_rate_hz_mean = [math]::Round((Get-Average $snapshotRates), 2)
    snapshot_rate_hz_min = [math]::Round((Get-Percentile $snapshotRates 0), 2)
    snapshot_rate_hz_max = [math]::Round((Get-Percentile $snapshotRates 100), 2)
    total_snapshot_packets = $totalSnapshotPackets
    total_snapshot_bytes = $totalSnapshotBytes
    load_snapshot_packets = $loadSnapshotPackets
    load_snapshot_bytes = $loadSnapshotBytes
    snapshot_bytes_per_second = [math]::Round($loadSnapshotBytes / $loadSeconds, 1)
    snapshot_size_bytes_mean = [math]::Round((Get-Average $snapshotSizes), 1)
    snapshot_size_bytes_max = [math]::Round((Get-Percentile $maxSnapshotSizes 100), 1)
    event_rate_hz_mean = [math]::Round((Get-Average $eventRates), 2)
    total_event_packets = $totalEventPackets
    movement_requests = $movementRequests
    attack_requests = $attackRequests
    attack_accepted = $attackAccepted
    attack_rejected = $attackRejected
    inventory_requests = $inventoryRequests
    inventory_accepted = $inventoryAccepted
    inventory_rejected = $inventoryRejected
    first_window_snapshot_rate = $firstWindowRate
    last_window_snapshot_rate = $lastWindowRate
    server_cpu_percent_mean = [math]::Round((Get-Average $cpuValues), 1)
    server_cpu_percent_peak = [math]::Round((Get-Percentile $cpuValues 100), 1)
    server_login_cpu_percent_mean = [math]::Round($loginCpuPercent, 1)
    server_working_set_mb_peak = $peakMemory
    server_rate_limit_events = $rateLimitCount
    server_handshake_timeouts = $handshakeTimeoutCount
    server_rejected_handshakes = $rejectedHandshakeCount
    server_rejected_packets = $rejectedPacketCount
    server_authenticated_sessions = $authenticatedCount
    server_sessions_left = $leftCount
    reconnect_bots = $reconnectReports.Count
    reconnect_succeeded = $reconnectSucceeded.Count
    reconnect_failed = $reconnectFailed
    reconnect_success_percent = if ($reconnectReports.Count -gt 0) {
        [math]::Round(($reconnectSucceeded.Count / $reconnectReports.Count) * 100.0, 1)
    } else { 0 }
    reconnect_ms_median = [math]::Round((Get-Percentile $reconnectTimes 50), 0)
    reconnect_ms_p95 = [math]::Round((Get-Percentile $reconnectTimes 95), 0)
    reconnect_ms_max = [math]::Round((Get-Percentile $reconnectTimes 100), 0)
    reconnect_connect_ms_median = [math]::Round((Get-Percentile $reconnectConnectTimes 50), 0)
    reconnect_rejections_total = $reconnectRejections
    reconnect_state_matched = $reconnectStateMatched
    reconnect_identity_stable = $reconnectIdentityStable
    reconnect_release_ms_median = [math]::Round((Get-Percentile $reconnectReleaseTimes 50), 0)
    reconnect_release_ms_p95 = [math]::Round((Get-Percentile $reconnectReleaseTimes 95), 0)
    reconnect_release_ms_max = [math]::Round((Get-Percentile $reconnectReleaseTimes 100), 0)
    reconnect_release_measured = $reconnectReleaseTimes.Count
    reconnect_release_reasons = $reconnectReleaseReasons
    reconnect_key_exchange_ms_median = [math]::Round((Get-Percentile $reconnectKeyExchangeTimes 50), 0)
    reconnect_handshake_ms_median = [math]::Round((Get-Percentile $reconnectHandshakeTimes 50), 0)
    reconnect_handshake_ms_p95 = [math]::Round((Get-Percentile $reconnectHandshakeTimes 95), 0)
    reconnect_world_entry_ms_median = [math]::Round((Get-Percentile $reconnectWorldEntryTimes 50), 0)
    reconnect_world_entry_ms_p95 = [math]::Round((Get-Percentile $reconnectWorldEntryTimes 95), 0)
}
$summary | ConvertTo-Json -Depth 5 | Set-Content -Path $summaryJsonFile -Encoding UTF8

$table = @()
$table += "| Metric | Value |"
$table += "|---|---|"
$table += "| Bots requested | $BotCount |"
$table += "| Bots logged in | $($connectedReports.Count) |"
$table += "| Peak CCU in the load | $peakCcu |"
$table += "| Bots failed | $($failedReports.Count) |"
$table += "| Crypto mode | $CryptoMode |"
$table += "| Login phase | $loginSeconds s |"
$table += "| Handshake, median | $([math]::Round((Get-Percentile $handshakeTimes 50), 0)) ms |"
$table += "| Handshake, p95 | $([math]::Round((Get-Percentile $handshakeTimes 95), 0)) ms |"
$table += "| Handshake, max | $([math]::Round((Get-Percentile $handshakeTimes 100), 0)) ms |"
$table += "| Key exchange, median | $([math]::Round((Get-Percentile $keyExchangeTimes 50), 0)) ms |"
$table += "| Hello, median | $([math]::Round((Get-Percentile $helloTimes 50), 0)) ms |"
$table += "| Snapshots per bot | $([math]::Round((Get-Average $snapshotRates), 2)) Hz |"
$table += "| Snapshots of the run | $totalSnapshotPackets |"
$table += "| Snapshot size, mean | $([math]::Round((Get-Average $snapshotSizes), 0)) bytes |"
$table += "| Snapshot size, max | $([math]::Round((Get-Percentile $maxSnapshotSizes 100), 0)) bytes |"
$table += "| Snapshot traffic | $([math]::Round($loadSnapshotBytes / $loadSeconds, 0)) bytes/s |"
$table += "| Events per bot | $([math]::Round((Get-Average $eventRates), 2)) Hz |"
$table += "| Movement intents | $movementRequests |"
$table += "| Attacks, accepted / rejected | $attackAccepted / $attackRejected |"
$table += "| Equipment requests, accepted / rejected | $inventoryAccepted / $inventoryRejected |"
$table += "| Snapshot rate, first 5 s | $firstWindowRate Hz |"
$table += "| Snapshot rate, last 5 s | $lastWindowRate Hz |"
$table += "| Server CPU, login phase | $([math]::Round($loginCpuPercent, 1)) % |"
$table += "| Server CPU, load phase, mean | $([math]::Round((Get-Average $cpuValues), 1)) % |"
$table += "| Server CPU, load phase, peak | $([math]::Round((Get-Percentile $cpuValues 100), 1)) % |"
$table += "| Server memory, peak | $peakMemory MB |"
$table += "| Rate limit events | $rateLimitCount |"
$table += "| Handshake timeouts | $handshakeTimeoutCount |"
$table += "| Bots that dropped the connection | $($reconnectReports.Count) |"
$table += "| Bots that came back | $($reconnectSucceeded.Count) |"
$table += "| Reconnect, success rate | $(if ($reconnectReports.Count -gt 0) { [math]::Round(($reconnectSucceeded.Count / $reconnectReports.Count) * 100.0, 1) } else { 0 }) % |"
$table += "| Reconnect, median | $([math]::Round((Get-Percentile $reconnectTimes 50), 0)) ms |"
$table += "| Reconnect, p95 | $([math]::Round((Get-Percentile $reconnectTimes 95), 0)) ms |"
$table += "| Reconnect, worst | $([math]::Round((Get-Percentile $reconnectTimes 100), 0)) ms |"
$table += "| Reconnect, refusals of the server | $reconnectRejections |"
$table += "| Reconnect, release of the session, median | $([math]::Round((Get-Percentile $reconnectReleaseTimes 50), 0)) ms |"
$table += "| Reconnect, release of the session, p95 | $([math]::Round((Get-Percentile $reconnectReleaseTimes 95), 0)) ms |"
$table += "| Reconnect, release of the session, worst | $([math]::Round((Get-Percentile $reconnectReleaseTimes 100), 0)) ms |"
$table += "| Reconnect, new connection, median | $([math]::Round((Get-Percentile $reconnectConnectTimes 50), 0)) ms |"
$table += "| Reconnect, key exchange, median | $([math]::Round((Get-Percentile $reconnectKeyExchangeTimes 50), 0)) ms |"
$table += "| Reconnect, handshake of the world, median | $([math]::Round((Get-Percentile $reconnectHandshakeTimes 50), 0)) ms |"
$table += "| Reconnect, first snapshot of the world, median | $([math]::Round((Get-Percentile $reconnectWorldEntryTimes 50), 0)) ms |"
$table += "| Reconnect, first snapshot of the world, p95 | $([math]::Round((Get-Percentile $reconnectWorldEntryTimes 95), 0)) ms |"
$table += "| Reconnect, state kept | $reconnectStateMatched of $($reconnectSucceeded.Count) |"
$table += "| Reconnect, identity kept | $reconnectIdentityStable of $($reconnectSucceeded.Count) |"

$summaryLines = @()
$summaryLines += "# Load test $runId"
$summaryLines += ""
$summaryLines += ($table -join [Environment]::NewLine)
$summaryLines += ""
$summaryLines += "## Files"
$summaryLines += ""
$summaryLines += "- server log: server.log"
$summaryLines += "- server metrics: server_metrics.csv"
$summaryLines += "- reports of the bots: reports/bot_*.json"
$summaryLines += "- logs of the bots: bots/bot_*.log"
($summaryLines -join [Environment]::NewLine) | Set-Content -Path $summaryFile -Encoding UTF8

Write-Host ""
$table | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Summary: $summaryFile"

}
finally {
    # The bots are closed at the end of the run, and also when the run fails,
    # so a failed run does not leave a bot behind.
    foreach ($botProcess in $botProcesses) {
        if (-not $botProcess.HasExited) {
            Stop-Process -Id $botProcess.Id -Force -ErrorAction SilentlyContinue
        }
    }
    # The server is closed at the end of the run, and also when the run fails,
    # so a failed run does not leave a server behind that holds the port.
    if ($serverEngineProcessId -ne 0) {
        Stop-Process -Id $serverEngineProcessId -Force -ErrorAction SilentlyContinue
    }
    if ($null -ne $serverProcess -and -not $serverProcess.HasExited) {
        Stop-Process -Id $serverProcess.Id -Force -ErrorAction SilentlyContinue
    }
}
exit 0
