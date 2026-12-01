$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

. (Join-Path (Split-Path -Parent $PSScriptRoot) "deployment-progress.ps1")

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

$testDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ("deployment-progress-" + [Guid]::NewGuid().ToString("N"))
$null = New-Item -ItemType Directory -Path $testDirectory
$historyPath = Join-Path $testDirectory "timings.json"
$originalPreference = $ProgressPreference
try {
    $snapshot = @{
        Name = "Deploy database"
        Number = 2
        Count = 12
        StepClock = @{ Elapsed = @{ TotalSeconds = 5 } }
        Clock = @{ Elapsed = @{ TotalSeconds = 35 } }
        HasHistory = $true
        Weight = 10
        CompletedWeight = 20
        TotalWeight = 100
    }
    $line = Format-DeploymentProgressLine -Snapshot $snapshot
    Assert-True ($line -match 'Overall \[========\.{24}\]\s+25%') "Overall bar must be twice the step bar width and reflect weighted progress using only equals and dots."
    Assert-True ($line -match '2/12 Deploy database \[========\.{8}\] ~50% 5s') "Current step must show its name, bar, estimated percentage, and elapsed seconds."
    foreach ($width in @(1, 40, 79, 80, 109, 120)) {
        $line = Format-DeploymentProgressLine -Snapshot $snapshot -Width $width
        Assert-True ($line.Length -le $width -and $line -notmatch '[\r\n]') "Progress must fit one line at width $width."
    }
    $snapshot.Name = "Deploy`n database"
    $line = Format-DeploymentProgressLine -Snapshot $snapshot
    Assert-True ($line -notmatch '[\r\n]') "Step names must not create additional console lines."
    $snapshot.HasHistory = $false
    $line = Format-DeploymentProgressLine -Snapshot $snapshot
    Assert-True ($line -match '\[\.{16}\] --% 5s' -and $line -match '20%') "Unknown step progress must not invent a percentage."
    $snapshot.HasHistory = $true
    $snapshot.StepClock.Elapsed.TotalSeconds = 100
    $snapshot.CompletedWeight = 90
    $line = Format-DeploymentProgressLine -Snapshot $snapshot
    Assert-True ($line -match '99%' -and $line -match '~95%') "Unfinished deployment and step progress must be capped."

    $ProgressPreference = "SilentlyContinue"
    @{ First = @(1, 2, 3, 4, 5); Second = @(10) } | ConvertTo-Json |
        Set-Content -LiteralPath $historyPath
    Start-DeploymentProgress -Steps @("First", "Second") -HistoryPath $historyPath
    Assert-True ($deploymentProgress.Weights.First -eq 3) "Expected five-sample average for First."
    Assert-True ($deploymentProgress.Weights.Second -eq 10) "Expected independent average for Second."
    Assert-True ($null -eq $deploymentProgress.Worker) "Silent progress must not start a renderer."
    Start-DeploymentStep "First"
    Start-Sleep -Milliseconds 30
    $firstClock = $deploymentProgress.StepClock
    Start-DeploymentStep "Second"
    $saved = Get-Content -LiteralPath $historyPath -Raw | ConvertFrom-Json
    Assert-True ($saved.First.Count -eq 5) "History must retain exactly five recent samples."
    Assert-True ($saved.First[0] -eq 2 -and $saved.First[3] -eq 5) "Oldest sample must be evicted."
    Assert-True ([Math]::Abs($saved.First[4] - $firstClock.Elapsed.TotalSeconds) -lt 0.001) "Must persist measured seconds."
    Assert-True ($deploymentProgress.CompletedWeight -eq 3) "Progress must use the original estimated step weight."
    Stop-DeploymentProgress
    $saved = Get-Content -LiteralPath $historyPath -Raw | ConvertFrom-Json
    Assert-True (@($saved.Second).Count -eq 1 -and $saved.Second[0] -eq 10) "Failed steps must not change history."
    Assert-True (-not $deploymentProgress.Clock.IsRunning) "Overall clock must stop on failure."

    Start-DeploymentProgress -Steps @("First", "Second") -HistoryPath $historyPath
    $expectedAverage = ($saved.First | Measure-Object -Average).Average
    Assert-True ([Math]::Abs($deploymentProgress.Weights.First - $expectedAverage) -lt 0.001) "Averages must survive subsequent runs."
    Start-DeploymentStep "First"
    Start-DeploymentStep "Second"
    Stop-DeploymentProgress -Succeeded
    $saved = Get-Content -LiteralPath $historyPath -Raw | ConvertFrom-Json
    Assert-True (@($saved.Second).Count -eq 2) "Final successful step must be saved."

    Set-Content -LiteralPath $historyPath -Value '{"First":[-1]}'
    $loadWarnings = @()
    Start-DeploymentProgress -Steps @("First") -HistoryPath $historyPath -WarningVariable loadWarnings
    Assert-True ($loadWarnings.Count -gt 0 -and $deploymentProgress.History.Count -eq 0) "Invalid history must warn and reset."
    Start-DeploymentStep "First"
    Assert-True (-not $deploymentProgress.Shared.Snapshot.HasHistory) "First run must not imply learned timings."
    Stop-DeploymentProgress -Succeeded

    Remove-Item -LiteralPath $historyPath
    @{ First = @(7); Second = @(7) } | ConvertTo-Json | Set-Content -LiteralPath $historyPath
    $ProgressPreference = "Continue"
    if (-not [Console]::IsOutputRedirected) {
        $foreground = [Console]::ForegroundColor
        $background = [Console]::BackgroundColor
    }
    Start-DeploymentProgress -Steps @("First", "Second") -HistoryPath $historyPath
    try {
        Start-DeploymentStep "First"
        Start-Sleep -Seconds 7
        Assert-True (-not $deploymentProgress.Handle.IsCompleted) "Renderer must keep running during blocking work."
        Assert-True ($deploymentProgress.Worker.Streams.Error.Count -eq 0) "Live renderer must not report errors."
        Assert-True ($deploymentProgress.Shared.LastLine -match '1/2 First .*~95%') "Live renderer must refresh current-step progress while work blocks."
        Start-DeploymentStep "Second"
        Start-Sleep -Seconds 7
    }
    finally {
        Stop-DeploymentProgress -Succeeded
    }
    Assert-True ($deploymentProgress.Handle.IsCompleted) "Renderer must terminate after completion."
    Assert-True ($deploymentProgress.Worker.Streams.Error.Count -eq 0) "Renderer must finish without errors."
    Assert-True (-not $deploymentProgress.Shared.LineVisible) "Renderer must clear its line on completion."
    if (-not [Console]::IsOutputRedirected) {
        Assert-True ([Console]::ForegroundColor -eq $foreground) "Renderer must restore the original foreground."
        Assert-True ([Console]::BackgroundColor -eq $background) "Renderer must not change the background."
    }

    $blockedPath = Join-Path $testDirectory "missing\path.json"
    $ProgressPreference = "SilentlyContinue"
    Start-DeploymentProgress -Steps @("First") -HistoryPath $blockedPath
    Start-DeploymentStep "First"
    Stop-DeploymentProgress -Succeeded
    Assert-True (Test-Path -LiteralPath $blockedPath) "Custom history directories must be created."
    Remove-Item -LiteralPath $blockedPath
    Remove-Item -LiteralPath (Split-Path -Parent $blockedPath)

    Push-Location $testDirectory
    try {
        Start-DeploymentProgress -Steps @("First") -HistoryPath ".\relative.json"
        Start-DeploymentStep "First"
        Stop-DeploymentProgress -Succeeded
        Assert-True (Test-Path -LiteralPath (Join-Path $testDirectory "relative.json")) "Relative history must resolve against the PowerShell location."
        Remove-Item -LiteralPath ".\relative.json"
    }
    finally {
        Pop-Location
    }

    $blockedPath = Join-Path $testDirectory "not-a-directory"
    Set-Content -LiteralPath $blockedPath -Value "block directory creation"
    Start-DeploymentProgress -Steps @("First") -HistoryPath (Join-Path $blockedPath "timings.json")
    Start-DeploymentStep "First"
    $saveWarnings = @(& { Stop-DeploymentProgress -Succeeded } 3>&1)
    Assert-True (@($saveWarnings | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count -eq 1) "Saving failures must warn without failing deployment."
    Remove-Item -LiteralPath $blockedPath

    $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) "deploy-blue-green.ps1"
    $parseErrors = $null
    $tokens = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
    Assert-True ($parseErrors.Count -eq 0) "Deployment script must parse."
    $starts = @($ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.CommandAst] -and
            $node.GetCommandName() -eq "Start-DeploymentStep"
    }, $true))
    $plan = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $node.Left.Extent.Text -eq '$deploymentSteps'
    }, $true)
    $plannedSteps = @($plan.Right.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.StringConstantExpressionAst]
    }, $true) | ForEach-Object { $_.Value })
    $actualSteps = @($starts | ForEach-Object { $_.CommandElements[1].Value })
    Assert-True ($plannedSteps.Count -eq 12) "All twelve deployment steps must be tracked."
    Assert-True (($plannedSteps -join "|") -eq ($actualSteps -join "|")) "Step boundaries must follow the progress plan."
    Write-Host "Deployment progress tests passed."
}
finally {
    $ProgressPreference = $originalPreference
    if (Test-Path -LiteralPath $historyPath) { Remove-Item -LiteralPath $historyPath }
    Remove-Item -LiteralPath $testDirectory
}
