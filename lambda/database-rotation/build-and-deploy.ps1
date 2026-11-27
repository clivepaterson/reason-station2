<#
.SYNOPSIS
Builds the rotation worker template and deploys a code-only CloudFormation update.
.NOTES
Requires Docker and, for deployment, AWS CLI credentials. Never invokes the worker.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateNotNullOrEmpty()]
    [string]$Region = 'ap-southeast-1',
    [ValidateNotNullOrEmpty()]
    [string]$StackName = 'reasonstation-database-rotation',
    [ValidatePattern('^\d{12}$')]
    [string]$ExpectedAccountId = '898858623030',
    [string]$Profile,
    [ValidateNotNullOrEmpty()]
    [string]$BuildImage = 'public.ecr.aws/lambda/python:3.13',
    [switch]$BuildOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][string[]]$Arguments
    )
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command failed with exit code $LASTEXITCODE."
    }
}

$awsArguments = @('--region', $Region, '--no-cli-pager')
if ($Profile) {
    $awsArguments += @('--profile', $Profile)
}
function Invoke-AwsCommand {
    param([Parameter(Mandatory)][string[]]$Arguments)
    Invoke-NativeCommand -Command aws -Arguments ($awsArguments + $Arguments)
}

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$templatePath = Join-Path $repositoryRoot 'infrastructure\database-rotation.yaml'
$buildDirectory = Join-Path $PSScriptRoot 'target'
$artifact = Join-Path $buildDirectory 'database-rotation.yaml'

Get-Command docker -ErrorAction Stop | Out-Null
Invoke-NativeCommand docker @('version', '--format', '{{.Server.Version}}') | Out-Null
Write-Host 'Running offline rotation worker tests in Docker...'
Invoke-NativeCommand docker @(
    'run', '--rm',
    '--mount', "type=bind,source=$repositoryRoot,target=/work,readonly",
    '--workdir', '/work',
    '--env', 'PYTHONDONTWRITEBYTECODE=1',
    '--entrypoint', 'python',
    $BuildImage,
    '-m', 'unittest', 'discover', '-s', 'infrastructure/tests',
    '-p', 'test_database_rotation*.py', '-q'
)

$template = [IO.File]::ReadAllText($templatePath).Replace("`r`n", "`n")
$source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'index.py')).Replace("`r`n", "`n")
$marker = '        ZipFile: __ROTATION_WORKER_SOURCE__'
if (($template.Split(@($marker), [StringSplitOptions]::None)).Count -ne 2) {
    throw 'Expected exactly one rotation worker source placeholder in the template.'
}
$embeddedSource = ($source.TrimEnd("`n") -split "`n" | ForEach-Object { "          $_" }) -join "`n"
$template = $template.Replace($marker, "        ZipFile: |`n$embeddedSource")
$encoding = New-Object System.Text.UTF8Encoding($false)
if ($encoding.GetByteCount($template) -gt 51200) {
    throw 'Built template exceeds the CloudFormation inline limit of 51,200 bytes.'
}
[IO.Directory]::CreateDirectory($buildDirectory) | Out-Null
[IO.File]::WriteAllText($artifact, $template, $encoding)
Write-Host "Built $artifact"
if ($BuildOnly) {
    return
}

Get-Command aws -ErrorAction Stop | Out-Null
$identity = (Invoke-AwsCommand @('sts', 'get-caller-identity', '--output', 'json')) |
    ConvertFrom-Json
if ($identity.Account -ne $ExpectedAccountId) {
    throw "AWS account '$($identity.Account)' does not match expected account '$ExpectedAccountId'."
}
$stack = ((Invoke-AwsCommand @(
    'cloudformation', 'describe-stacks', '--stack-name', $StackName, '--output', 'json'
)) | ConvertFrom-Json).Stacks[0]
if ($stack.StackStatus -notin @('CREATE_COMPLETE', 'UPDATE_COMPLETE', 'UPDATE_ROLLBACK_COMPLETE')) {
    throw "Stack '$StackName' is not ready for deployment: $($stack.StackStatus)."
}
$worker = (Invoke-AwsCommand @(
    'cloudformation', 'describe-stack-resource', '--stack-name', $StackName,
    '--logical-resource-id', 'RotationWorker', '--output', 'json'
)) | ConvertFrom-Json
$functionName = $worker.StackResourceDetail.PhysicalResourceId
if (-not $PSCmdlet.ShouldProcess("$functionName in AWS account $ExpectedAccountId ($Region)",
        'Deploy a code-only CloudFormation update')) {
    return
}

$deploymentId = 'rotation-worker-' + [guid]::NewGuid().ToString('N')
$changeSetArguments = @(
    'cloudformation', 'create-change-set',
    '--stack-name', $StackName,
    '--change-set-name', $deploymentId,
    '--change-set-type', 'UPDATE',
    '--template-body', "file://$artifact",
    '--capabilities', 'CAPABILITY_IAM',
    '--output', 'json'
)
if ($stack.PSObject.Properties['Parameters'] -and @($stack.Parameters).Count -gt 0) {
    $changeSetArguments += '--parameters'
    $changeSetArguments += @($stack.Parameters | ForEach-Object {
        "ParameterKey=$($_.ParameterKey),UsePreviousValue=true"
    })
}
if ($stack.PSObject.Properties['Tags'] -and @($stack.Tags).Count -gt 0) {
    $changeSetArguments += '--tags'
    $changeSetArguments += @($stack.Tags | ForEach-Object { "Key=$($_.Key),Value=$($_.Value)" })
}
$created = (Invoke-AwsCommand $changeSetArguments) | ConvertFrom-Json
$changeSetId = $created.Id
& aws @awsArguments cloudformation wait change-set-create-complete --change-set-name $changeSetId
$waitExitCode = $LASTEXITCODE
$changeSet = (Invoke-AwsCommand @(
    'cloudformation', 'describe-change-set', '--change-set-name', $changeSetId, '--output', 'json'
)) | ConvertFrom-Json
if ($changeSet.Status -eq 'FAILED' -and
    $changeSet.StatusReason -match "didn't contain changes|No updates are to be performed") {
    Invoke-AwsCommand @('cloudformation', 'delete-change-set', '--change-set-name', $changeSetId)
    Write-Host 'The deployed worker is already up to date.'
    return
}
if ($waitExitCode -ne 0 -or $changeSet.Status -ne 'CREATE_COMPLETE') {
    throw "Change set '$changeSetId' could not be prepared. Inspect it before retrying."
}

$changes = @($changeSet.Changes)
if ($changes.Count -ne 1) {
    throw "Expected one code-only change; found $($changes.Count). Change set '$changeSetId' was NOT executed."
}
$resource = $changes[0].ResourceChange
$unexpectedDetails = @($resource.Details | Where-Object {
    $_.Target.Attribute -ne 'Properties' -or $_.Target.Name -ne 'Code'
})
if ($resource.LogicalResourceId -ne 'RotationWorker' -or
    $resource.ResourceType -ne 'AWS::Lambda::Function' -or
    $resource.PhysicalResourceId -ne $functionName -or
    $resource.Action -ne 'Modify' -or $resource.Replacement -ne 'False' -or
    $unexpectedDetails.Count -ne 0 -or @($resource.Details).Count -eq 0) {
    throw "Change set '$changeSetId' includes changes beyond Lambda code and was NOT executed."
}

Invoke-AwsCommand @('cloudformation', 'execute-change-set', '--change-set-name', $changeSetId)
Invoke-AwsCommand @('cloudformation', 'wait', 'stack-update-complete', '--stack-name', $StackName)
Invoke-AwsCommand @('lambda', 'wait', 'function-updated-v2', '--function-name', $functionName)
$configuration = (Invoke-AwsCommand @(
    'lambda', 'get-function-configuration', '--function-name', $functionName,
    '--query', '{State:State,LastUpdateStatus:LastUpdateStatus,FunctionArn:FunctionArn}',
    '--output', 'json'
)) | ConvertFrom-Json
if ($configuration.State -ne 'Active' -or $configuration.LastUpdateStatus -ne 'Successful') {
    throw 'The deployed Lambda is not ready.'
}
Write-Host "Deployed $($configuration.FunctionArn)"
