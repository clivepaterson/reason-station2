function Format-DeploymentProgressLine {
    param(
        [hashtable]$Snapshot,
        [ValidateRange(1, 32767)]
        [int]$Width = 120
    )

    $elapsed = $Snapshot.StepClock.Elapsed.TotalSeconds
    $fraction = if ($Snapshot.HasHistory) {
        [Math]::Min(0.95, $elapsed / $Snapshot.Weight)
    } else { 0 }
    $percent = [Math]::Min(99, [int](100 *
        ($Snapshot.CompletedWeight + $fraction * $Snapshot.Weight) / $Snapshot.TotalWeight))
    $barWidth = if ($Width -ge 110) { 16 } elseif ($Width -ge 80) { 10 } else { 5 }
    $overallWidth = 2 * $barWidth
    $overallFilled = [int][Math]::Floor($overallWidth * $percent / 100)
    $stepFilled = [int][Math]::Floor($barWidth * $fraction)
    $overallBar = ("=" * $overallFilled) + ("." * ($overallWidth - $overallFilled))
    $stepBar = ("=" * $stepFilled) + ("." * ($barWidth - $stepFilled))
    $stepPercent = if ($Snapshot.HasHistory) { "~{0}%" -f [int](100 * $fraction) } else { "--%" }
    $prefix = "Overall [$overallBar] {0,3}% | {1}/{2} " -f $percent, $Snapshot.Number, $Snapshot.Count
    $suffix = " [$stepBar] $stepPercent {0:N0}s" -f $elapsed
    if ($Width -ge 110) {
        $suffix += " / {0:N0}s total" -f $Snapshot.Clock.Elapsed.TotalSeconds
    }
    $name = $Snapshot.Name -replace '\s', ' '
    $nameWidth = [Math]::Max(0, $Width - $prefix.Length - $suffix.Length)
    if ($name.Length -gt $nameWidth) {
        $name = if ($nameWidth -gt 3) { $name.Substring(0, $nameWidth - 3) + "..." } else {
            $name.Substring(0, $nameWidth)
        }
    }
    $line = $prefix + $name + $suffix
    return $line.Substring(0, [Math]::Min($Width, $line.Length))
}

function Write-DeploymentProgressLine {
    param([hashtable]$Shared, [string]$Line)

    if ([Console]::IsOutputRedirected) { return }
    $width = [Math]::Max(1, [Console]::WindowWidth - 1)
    # Leave partial command output intact before reclaiming the current console line.
    if ([Console]::CursorLeft -ne 0) { [Console]::WriteLine() }
    $foreground = [Console]::ForegroundColor
    try {
        [Console]::ForegroundColor = [ConsoleColor]::Green
        $text = $Line.Substring(0, [Math]::Min($width, $Line.Length))
        [Console]::Write("`r" + $text.PadRight($width) + "`r")
    }
    finally {
        [Console]::ForegroundColor = $foreground
    }
    $Shared.LineVisible = $Line.Length -gt 0
}

function Suspend-DeploymentProgressDisplay {
    $shared = $script:deploymentProgress.Shared
    [System.Threading.Monitor]::Enter($shared.SyncRoot)
    try {
        $shared.Snapshot = $null
        if ($shared.LineVisible) { Write-DeploymentProgressLine -Shared $shared -Line "" }
    }
    finally {
        [System.Threading.Monitor]::Exit($shared.SyncRoot)
    }
}

function Start-DeploymentProgress {
    [CmdletBinding()]
    param(
        [string[]]$Steps,
        [string]$HistoryPath
    )

    $HistoryPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($HistoryPath)
    $history = @{}
    if (Test-Path -LiteralPath $HistoryPath) {
        try {
            $stored = Get-Content -LiteralPath $HistoryPath -Raw | ConvertFrom-Json
            foreach ($name in $Steps) {
                $property = $stored.PSObject.Properties[$name]
                if ($null -ne $property) {
                    $samples = @($property.Value)
                    foreach ($sample in $samples) {
                        if ($sample -isnot [ValueType] -or $sample -is [bool] -or
                            [double]::IsNaN([double]$sample) -or
                            [double]::IsInfinity([double]$sample) -or [double]$sample -lt 0) {
                            throw "Invalid duration for '$name'."
                        }
                    }
                    if ($samples.Count -gt 0) {
                        $history[$name] = @($samples | Select-Object -Last 5)
                    }
                }
            }
        }
        catch {
            Write-Warning "Could not load deployment timings from '${HistoryPath}': $_. Starting with no history."
            $history = @{}
        }
    }

    $weights = @{}
    $knownAverages = @($history.Keys | ForEach-Object {
        ($history[$_] | Measure-Object -Average).Average
    })
    $fallback = if ($knownAverages.Count) {
        [Math]::Max(1, ($knownAverages | Measure-Object -Average).Average)
    } else { 1 }
    foreach ($name in $Steps) {
        $weights[$name] = if ($history.ContainsKey($name)) {
            [Math]::Max(0.001, ($history[$name] | Measure-Object -Average).Average)
        } else { $fallback }
    }

    $script:deploymentProgress = @{
        Steps = $Steps
        History = $history
        HistoryPath = $HistoryPath
        Weights = $weights
        Index = -1
        CompletedWeight = 0.0
        TotalWeight = ($weights.Values | Measure-Object -Sum).Sum
        Clock = [System.Diagnostics.Stopwatch]::StartNew()
        StepClock = $null
        Shared = [hashtable]::Synchronized(@{ Snapshot = $null; LastLine = ""; LineVisible = $false })
        Stop = New-Object System.Threading.ManualResetEvent($false)
        Worker = $null
        Runspace = $null
        Handle = $null
    }

    if ($ProgressPreference -ne "SilentlyContinue" -and $ProgressPreference -ne "Ignore") {
        # A separate runspace keeps the console line alive while native commands block.
        $renderer = {
            param($shared, $stop, $formatter, $writer)
            Set-Item -Path Function:\Format-DeploymentProgressLine -Value ([scriptblock]::Create($formatter))
            Set-Item -Path Function:\Write-DeploymentProgressLine -Value ([scriptblock]::Create($writer))
            while (-not $stop.WaitOne(250)) {
                [System.Threading.Monitor]::Enter($shared.SyncRoot)
                try {
                    if ($null -eq $shared.Snapshot) { continue }
                    $width = if ([Console]::IsOutputRedirected) { 120 } else {
                        [Math]::Max(1, [Console]::WindowWidth - 1)
                    }
                    $shared.LastLine = Format-DeploymentProgressLine -Snapshot $shared.Snapshot -Width $width
                    Write-DeploymentProgressLine -Shared $shared -Line $shared.LastLine
                }
                finally {
                    [System.Threading.Monitor]::Exit($shared.SyncRoot)
                }
            }
        }
        $state = $script:deploymentProgress
        $state.Runspace = [runspacefactory]::CreateRunspace()
        $state.Runspace.Open()
        $state.Worker = [powershell]::Create()
        $state.Worker.Runspace = $state.Runspace
        $null = $state.Worker.AddScript($renderer.ToString()).AddArgument($state.Shared).
            AddArgument($state.Stop).AddArgument(${function:Format-DeploymentProgressLine}.ToString()).
            AddArgument(${function:Write-DeploymentProgressLine}.ToString())
        $state.Handle = $state.Worker.BeginInvoke()
    }
}

function Complete-DeploymentStep {
    $state = $script:deploymentProgress
    if ($null -eq $state.StepClock) { return }

    Suspend-DeploymentProgressDisplay
    $state.StepClock.Stop()
    $name = $state.Steps[$state.Index]
    $seconds = $state.StepClock.Elapsed.TotalSeconds
    $previous = if ($state.History.ContainsKey($name)) { @($state.History[$name]) } else { @() }
    $state.History[$name] = @(@($previous) + @($seconds) | Select-Object -Last 5)
    $average = ($state.History[$name] | Measure-Object -Average).Average
    Write-Host ("{0}: {1:N1}s (moving average: {2:N1}s, {3}/5 samples)" -f
        $name, $seconds, $average, $state.History[$name].Count)
    $state.CompletedWeight += $state.Weights[$name]
    $state.StepClock = $null

    $temporaryPath = "$($state.HistoryPath).$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        $null = [System.IO.Directory]::CreateDirectory((Split-Path -Parent $state.HistoryPath))
        [System.IO.File]::WriteAllText($temporaryPath, ($state.History | ConvertTo-Json))
        Move-Item -LiteralPath $temporaryPath -Destination $state.HistoryPath -Force
    }
    catch {
        Write-Warning "Could not save deployment timings to '$($state.HistoryPath)': $_"
    }
    finally {
        if (Test-Path -LiteralPath $temporaryPath) {
            Remove-Item -LiteralPath $temporaryPath -Force
        }
    }
}

function Start-DeploymentStep {
    param([string]$Name)

    $state = $script:deploymentProgress
    if ($state.Index + 1 -ge $state.Steps.Count -or $state.Steps[$state.Index + 1] -ne $Name) {
        throw "Unexpected deployment step '$Name'."
    }
    Complete-DeploymentStep
    $state.Index++
    $state.StepClock = [System.Diagnostics.Stopwatch]::StartNew()
    $snapshot = @{
        Name = $Name
        Number = $state.Index + 1
        Count = $state.Steps.Count
        StepClock = $state.StepClock
        Clock = $state.Clock
        HasHistory = $state.History.ContainsKey($Name)
        Weight = $state.Weights[$Name]
        CompletedWeight = $state.CompletedWeight
        TotalWeight = $state.TotalWeight
    }
    [System.Threading.Monitor]::Enter($state.Shared.SyncRoot)
    try {
        $state.Shared.Snapshot = $snapshot
        if ($null -ne $state.Worker) {
            $width = if ([Console]::IsOutputRedirected) { 120 } else {
                [Math]::Max(1, [Console]::WindowWidth - 1)
            }
            $state.Shared.LastLine = Format-DeploymentProgressLine -Snapshot $snapshot -Width $width
            if ([Console]::IsOutputRedirected) {
                Write-Host $state.Shared.LastLine -ForegroundColor Green
            }
            else {
                Write-DeploymentProgressLine -Shared $state.Shared -Line $state.Shared.LastLine
            }
        }
    }
    finally {
        [System.Threading.Monitor]::Exit($state.Shared.SyncRoot)
    }
}

function Stop-DeploymentProgress {
    param([switch]$Succeeded)

    $state = $script:deploymentProgress
    try {
        if ($Succeeded) {
            Complete-DeploymentStep
        }
        elseif ($null -ne $state.StepClock) {
            Suspend-DeploymentProgressDisplay
            $state.StepClock.Stop()
            Write-Host ("{0}: failed/interrupted after {1:N1}s (not included in moving average)" -f
                $state.Steps[$state.Index], $state.StepClock.Elapsed.TotalSeconds)
        }
    }
    finally {
        $state.Clock.Stop()
        $null = $state.Stop.Set()
        try {
            if ($null -ne $state.Worker) {
                $null = $state.Worker.EndInvoke($state.Handle)
                if ($state.Worker.Streams.Error.Count) {
                    Write-Warning "Deployment progress display failed: $($state.Worker.Streams.Error[0])"
                }
            }
        }
        catch {
            Write-Warning "Could not finish the deployment progress display: $_"
        }
        finally {
            if ($null -ne $state.Worker) { $state.Worker.Dispose() }
            if ($null -ne $state.Runspace) { $state.Runspace.Dispose() }
            $state.Stop.Dispose()
            Suspend-DeploymentProgressDisplay
            if ($Succeeded -and $null -ne $state.Worker) {
                Write-Host "Overall [================================] 100% | Deployment complete" -ForegroundColor Green
            }
        }
    }
}
