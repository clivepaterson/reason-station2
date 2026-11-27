[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateNotNullOrEmpty()]
    [string]$Region = 'ap-southeast-1',
    [ValidateNotNullOrEmpty()]
    [string]$StackName = 'reasonstation2-email-forwarder',
    [ValidatePattern('^\d{12}$')]
    [string]$ExpectedAccountId = '898858623030',
    [string]$Profile,
    [string]$ArtifactBucket,
    [ValidateNotNullOrEmpty()]
    [string]$BuildImage = 'ghcr.io/cargo-lambda/cargo-lambda:latest',
    [switch]$BuildOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory)]
        [string]$Command,
        [Parameter(Mandatory)]
        [string[]]$Arguments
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

Get-Command docker -ErrorAction Stop | Out-Null
Invoke-NativeCommand docker @('version', '--format', '{{.Server.Version}}') | Out-Null

if (-not $BuildOnly) {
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
    if (-not $ArtifactBucket) {
        $ArtifactBucket = "reasonstation2-incoming-email-$ExpectedAccountId-$Region"
    }
}

Write-Host 'Running tests and building the release Lambda zip in Docker...'
Invoke-NativeCommand docker @(
    'run', '--rm',
    '--mount', "type=bind,source=$PSScriptRoot,target=/work",
    '--workdir', '/work',
    '--entrypoint', 'sh',
    $BuildImage,
    '-c', 'cargo test --locked --quiet && cargo lambda build --release --locked --x86-64 --output-format zip --quiet'
)

$artifact = Join-Path $PSScriptRoot 'target\lambda\reasonstation-email-forwarder\bootstrap.zip'
if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
    throw "Build did not produce '$artifact'."
}
Write-Host "Built $artifact"
if ($BuildOnly) {
    return
}

if (-not $PSCmdlet.ShouldProcess("$StackName in AWS account $ExpectedAccountId ($Region)",
        'Upload the release package and deploy a code-only CloudFormation update')) {
    return
}

$deploymentId = 'email-forwarder-' + [guid]::NewGuid().ToString('N')
$deploymentDirectory = Join-Path $PSScriptRoot "target\deployments\$deploymentId"
[IO.Directory]::CreateDirectory($deploymentDirectory) | Out-Null
$packagedTemplate = Join-Path $deploymentDirectory 'packaged.yaml'

Invoke-AwsCommand @(
    'cloudformation', 'package',
    '--template-file', (Join-Path $PSScriptRoot 'template.yaml'),
    '--s3-bucket', $ArtifactBucket,
    '--s3-prefix', 'deployments/email-forwarder',
    '--output-template-file', $packagedTemplate
) | Out-Host

$changeSetArguments = @(
    'cloudformation', 'create-change-set',
    '--stack-name', $StackName,
    '--change-set-name', $deploymentId,
    '--change-set-type', 'UPDATE',
    '--template-body', "file://$packagedTemplate",
    '--capabilities', 'CAPABILITY_NAMED_IAM',
    '--output', 'json'
)
if ($stack.PSObject.Properties['Tags'] -and @($stack.Tags).Count -gt 0) {
    $changeSetArguments += '--tags'
    $changeSetArguments += @($stack.Tags | ForEach-Object { "Key=$($_.Key),Value=$($_.Value)" })
}
if ($stack.PSObject.Properties['Parameters'] -and @($stack.Parameters).Count -gt 0) {
    $changeSetArguments += '--parameters'
    $changeSetArguments += @($stack.Parameters | ForEach-Object {
        "ParameterKey=$($_.ParameterKey),UsePreviousValue=true"
    })
}
$created = (Invoke-AwsCommand $changeSetArguments) | ConvertFrom-Json
$changeSetId = $created.Id

# Inspect failed change sets as well, since an unchanged artifact is a normal no-op.
& aws @awsArguments cloudformation wait change-set-create-complete --change-set-name $changeSetId
$waitExitCode = $LASTEXITCODE
$changeSet = (Invoke-AwsCommand @(
    'cloudformation', 'describe-change-set', '--change-set-name', $changeSetId, '--output', 'json'
)) | ConvertFrom-Json
if ($changeSet.Status -eq 'FAILED' -and
    $changeSet.StatusReason -match "didn't contain changes|No updates are to be performed") {
    Invoke-AwsCommand @('cloudformation', 'delete-change-set', '--change-set-name', $changeSetId)
    Write-Host 'The deployed stack is already up to date.'
    return
}
if ($waitExitCode -ne 0 -or $changeSet.Status -ne 'CREATE_COMPLETE') {
    Invoke-AwsCommand @('cloudformation', 'describe-events', '--change-set-name', $changeSetId) |
        Out-Host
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
if ($resource.LogicalResourceId -ne 'EmailForwarderFunction' -or
    $resource.ResourceType -ne 'AWS::Lambda::Function' -or
    $resource.Action -ne 'Modify' -or $resource.Replacement -ne 'False' -or
    $unexpectedDetails.Count -ne 0 -or @($resource.Details).Count -eq 0) {
    throw "Change set '$changeSetId' includes changes beyond Lambda code and was NOT executed."
}

Write-Host "Deploying code-only change set $changeSetId"
Invoke-AwsCommand @('cloudformation', 'execute-change-set', '--change-set-name', $changeSetId)
Invoke-AwsCommand @('cloudformation', 'wait', 'stack-update-complete', '--stack-name', $StackName)
Invoke-AwsCommand @(
    'lambda', 'wait', 'function-updated-v2', '--function-name', $resource.PhysicalResourceId
)
$configuration = (Invoke-AwsCommand @(
    'lambda', 'get-function-configuration', '--function-name', $resource.PhysicalResourceId,
    '--output', 'json'
)) | ConvertFrom-Json
$hash = [Security.Cryptography.SHA256]::Create()
try {
    $expectedHash = [Convert]::ToBase64String($hash.ComputeHash([IO.File]::ReadAllBytes($artifact)))
}
finally {
    $hash.Dispose()
}
if ($configuration.State -ne 'Active' -or $configuration.LastUpdateStatus -ne 'Successful' -or
    $configuration.CodeSha256 -ne $expectedHash) {
    throw 'The deployed Lambda is not ready or its code hash does not match the release package.'
}
Write-Host "Deployed $($configuration.FunctionArn)"
