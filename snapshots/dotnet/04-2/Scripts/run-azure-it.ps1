param()

. (Join-Path $PSScriptRoot '../../scripts/powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }

# Runs ContosoUniversity.AzureIntegrationTests against existing Azure resources after interactive approval.
# Targets come only from the azd environment (saved by ../scripts/set-dotnet-it-targets.ps1). The script changes
# no subscription, installs or restores nothing, cleans up nothing and restores the caller's environment variables.
# Tokens are acquired inside the test process by AzureCliCredential and are never printed or stored.

$script:AzureItProject = 'ContosoUniversity.AzureIntegrationTests/ContosoUniversity.AzureIntegrationTests.csproj'
$script:AzureItTests = @(
    'ContosoUniversity.AzureIntegrationTests.SqlAzureIT.WritesAndReadsTestNotificationOverTls'
    'ContosoUniversity.AzureIntegrationTests.BlobAzureIT.StoresPrivatelyAndReadsThroughAppStore'
    'ContosoUniversity.AzureIntegrationTests.ServiceBusAzureIT.SendsReceivesAndCompletesOwnSessionMessage'
)
$script:AzureItTargets = @(
    'AZURE_IT_SQL_SERVER', 'AZURE_IT_SQL_DATABASE', 'AZURE_IT_BLOB_ENDPOINT', 'AZURE_IT_BLOB_CONTAINER',
    'AZURE_IT_SERVICEBUS_NAMESPACE', 'AZURE_IT_SERVICEBUS_QUEUE', 'AZURE_IT_APP_SERVICEBUS_NAMESPACE', 'AZURE_IT_APP_SERVICEBUS_QUEUE'
)

function Write-AzureItMessage([string]$Status, [string]$Message) {
    Write-WorkshopMessage "[$Status] $Message"
}

function Test-AzureItInteractive {
    return Test-WorkshopBootstrapInteractive
}

function Test-AzureItPackagesRestored {
    return Test-Path -LiteralPath 'ContosoUniversity.AzureIntegrationTests/obj/project.assets.json' -PathType Leaf
}

function Get-AzureItResultsRoot {
    return Join-Path (Get-Location).ProviderPath 'ContosoUniversity.AzureIntegrationTests/TestResults/azure-it'
}

function Get-AzureItSingleValue([object[]]$Output) {
    $lines = @(@($Output) | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
    # Empty, multiline, whitespace or <...> placeholder values are treated as missing.
    if ($lines.Count -ne 1 -or $lines[0] -notmatch '^\S+$' -or $lines[0] -match '[<>]') { return $null }
    return $lines[0]
}

function Get-AzureItAccountValue([string]$Query) {
    $output = & az account show --query $Query --output tsv 2>$null
    $code = $LASTEXITCODE
    $value = Get-AzureItSingleValue $output
    if ($code -ne 0 -or -not $value) {
        throw "Azure CLI account lookup failed ($Query). Sign in with az login using a user account and run the script again; no login or subscription change was attempted."
    }
    return $value
}

function Get-AzureItAzdValue([string]$Name) {
    $output = & azd env get-value $Name 2>$null
    $code = $LASTEXITCODE
    $value = Get-AzureItSingleValue $output
    if ($code -ne 0 -or -not $value) { return $null }
    return $value
}

function Get-AzureItDotnetVersion {
    $output = & dotnet --version 2>$null
    $code = $LASTEXITCODE
    $version = Get-AzureItSingleValue $output
    if ($code -ne 0 -or -not $version) { throw 'Could not read the .NET SDK version with dotnet --version.' }
    return $version
}

function Get-AzureItNamespace([string]$Value) {
    $name = $Value.ToLowerInvariant() -replace '\.servicebus\.windows\.net$', ''
    if ($name -cnotmatch '^[a-z][a-z0-9-]{4,48}[a-z0-9]$') { throw "Unsupported Service Bus namespace: $Value. No test was run." }
    return "$name.servicebus.windows.net"
}

function Get-AzureItDataProtectionContainer {
    try { $name = "$((Get-Content -LiteralPath './appsettings.json' -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).BlobStorage.DataProtectionContainer)" }
    catch { $name = '' }
    if ($name) { return $name }
    return 'dataprotection'
}

function Assert-AzureItTargets([hashtable]$Targets) {
    $rules = [ordered]@{
        AZURE_IT_SQL_SERVER = '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.database\.windows\.net$'
        AZURE_IT_SQL_DATABASE = '^[A-Za-z0-9._-]{1,128}$'
        AZURE_IT_BLOB_ENDPOINT = '^https://[a-z0-9]{3,24}\.blob\.core\.windows\.net/?$'
        AZURE_IT_SERVICEBUS_QUEUE = '^[A-Za-z0-9][A-Za-z0-9._-]{0,259}$'
        AZURE_IT_APP_SERVICEBUS_QUEUE = '^[A-Za-z0-9][A-Za-z0-9._-]{0,259}$'
    }
    foreach ($rule in $rules.GetEnumerator()) {
        if ($Targets[$rule.Key] -notmatch $rule.Value) {
            throw "Unsupported format: $($rule.Key)=$($Targets[$rule.Key]). No test was run."
        }
    }
    if ($Targets['AZURE_IT_BLOB_CONTAINER'] -cnotmatch '^[a-z0-9](?!.*--)[a-z0-9-]{1,61}[a-z0-9]$') {
        throw "Unsupported format: AZURE_IT_BLOB_CONTAINER=$($Targets['AZURE_IT_BLOB_CONTAINER']). No test was run."
    }
}

function Read-AzureItResult([string]$File) {
    $result = [pscustomobject]@{
        Problems = [Collections.Generic.List[string]]::new()
        Retained = [Collections.Generic.List[string]]::new()
    }
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
        $result.Problems.Add("Missing test result file: $File")
        return $result
    }
    try { [xml]$xml = Get-Content -LiteralPath $File -Raw -ErrorAction Stop }
    catch {
        $result.Problems.Add("Unreadable test result file: $File")
        return $result
    }
    $tests = @($xml.TestRun.Results.UnitTestResult | Where-Object { $_ })
    foreach ($test in $tests) {
        foreach ($line in ("$($test.Output.StdOut)" -split "`r?`n")) {
            if ($line -like 'Azure IT retained*' -or $line -like 'Azure IT message*') { $result.Retained.Add($line.Trim()) }
        }
    }
    foreach ($name in $script:AzureItTests) {
        $found = @($tests | Where-Object { $_.testName -ceq $name })
        if ($found.Count -ne 1) { $result.Problems.Add("Missing or duplicate test result: $name") }
        elseif ($found[0].outcome -cne 'Passed') { $result.Problems.Add("$name did not pass (outcome: $($found[0].outcome)).") }
    }
    $counters = $xml.TestRun.ResultSummary.Counters
    $expected = "$($script:AzureItTests.Count)"
    if ($tests.Count -ne $script:AzureItTests.Count -or "$($counters.total)" -cne $expected -or
        "$($counters.executed)" -cne $expected -or "$($counters.passed)" -cne $expected) {
        $result.Problems.Add("Unexpected test counts: total=$($counters.total), executed=$($counters.executed), passed=$($counters.passed); expected $expected each.")
    }
    return $result
}

function Invoke-AzureItTests([string]$ResultsDirectory) {
    $arguments = @('test', $script:AzureItProject, '--no-restore', '-p:RunAzureIntegrationTests=true',
        '--logger', 'trx;LogFileName=azure-it.trx', '--results-directory', $ResultsDirectory)
    & dotnet @arguments | Out-Host
    return $LASTEXITCODE
}

function Invoke-AzureIt {
    $names = @($script:AzureItTargets) + @('AZURE_IT_APPROVED', 'AZURE_EXTENSION_USE_DYNAMIC_INSTALL', 'AZURE_AUTO_UPGRADE_ENABLE')
    $original = @{}
    foreach ($name in $names) { $original[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    try {
        $appRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath.TrimEnd('\', '/')
        if ((Get-Location).ProviderPath.TrimEnd('\', '/') -ne $appRoot -or
            -not (Test-Path -LiteralPath './ContosoUniversity.sln' -PathType Leaf) -or -not (Test-Path -LiteralPath './azure.yaml' -PathType Leaf)) {
            throw 'Run this script from the app root (the folder with ContosoUniversity.sln and azure.yaml).'
        }
        if (-not (Test-Path -LiteralPath $script:AzureItProject -PathType Leaf)) {
            throw "The integration test project is missing: $script:AzureItProject. No test was run."
        }
        if (-not (Test-AzureItInteractive)) {
            throw 'Interactive approval is required; CI, noninteractive and redirected sessions are not allowed. No test was run.'
        }
        foreach ($tool in @('dotnet', 'az', 'azd')) {
            if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
                throw "$tool was not found. Install it separately; this script installs nothing."
            }
        }
        $sdk = Get-AzureItDotnetVersion
        if ($sdk -notmatch '^10\.') {
            throw "The .NET 10 SDK is required, but dotnet --version returned $sdk in the app root. Check global.json and the installed SDKs."
        }
        if (-not (Test-AzureItPackagesRestored)) {
            throw 'Packages for the integration test project are not restored. Run dotnet build ContosoUniversity.sln first; this script does not download packages.'
        }

        # Keep Azure CLI from installing extensions or upgrading itself during the lookups.
        $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'no'
        $env:AZURE_AUTO_UPGRADE_ENABLE = 'false'
        $type = Get-AzureItAccountValue 'user.type'
        $user = Get-AzureItAccountValue 'user.name'
        $subscription = Get-AzureItAccountValue 'id'
        if ($type -cne 'user') {
            throw "Only an Azure CLI user account is supported, but the signed-in account type is $type. Sign in with az login using a user account."
        }

        $azdSubscription = Get-AzureItAzdValue 'AZURE_SUBSCRIPTION_ID'
        $group = Get-AzureItAzdValue 'AZURE_RESOURCE_GROUP'
        if (-not $azdSubscription -or -not $group) {
            throw 'azd lookup failed for AZURE_SUBSCRIPTION_ID or AZURE_RESOURCE_GROUP. Select the azd environment and run ../scripts/set-dotnet-it-targets.ps1 from the app root first. No test was run.'
        }
        if ($subscription -ine $azdSubscription) {
            throw "The Azure CLI subscription ($subscription) differs from the azd subscription ($azdSubscription). No subscription was changed and no test was run."
        }
        $environmentName = Get-AzureItAzdValue 'AZURE_ENV_NAME'
        if (-not $environmentName) { $environmentName = '(not set)' }

        $targets = @{}
        $missing = @(foreach ($name in $script:AzureItTargets) {
            $value = Get-AzureItAzdValue $name
            if ($value) { $targets[$name] = $value } else { $name }
        })
        if ($missing.Count) {
            throw "Missing, empty or placeholder azd values: $($missing -join ', '). Run ../scripts/set-dotnet-it-targets.ps1 from the app root first. No test was run."
        }
        Assert-AzureItTargets $targets
        $testNamespace = Get-AzureItNamespace $targets['AZURE_IT_SERVICEBUS_NAMESPACE']
        $appNamespace = Get-AzureItNamespace $targets['AZURE_IT_APP_SERVICEBUS_NAMESPACE']
        if ($testNamespace -eq $appNamespace -and $targets['AZURE_IT_SERVICEBUS_QUEUE'] -ieq $targets['AZURE_IT_APP_SERVICEBUS_QUEUE']) {
            throw "The test queue $testNamespace/$($targets['AZURE_IT_SERVICEBUS_QUEUE']) is the app queue. Select a separate test-only queue with ../scripts/set-dotnet-it-targets.ps1 -TestQueue. No test was run."
        }
        $protection = Get-AzureItDataProtectionContainer
        if ($targets['AZURE_IT_BLOB_CONTAINER'] -ceq $protection) {
            throw "The Data Protection key container ($protection) is not a test target. Select another container with ../scripts/set-dotnet-it-targets.ps1 -BlobContainer. No test was run."
        }

        Write-Host ''
        Write-Host 'Azure integration test targets (tokens and secrets are not shown):'
        Write-Host "  Azure CLI user  : $user (type: $type)"
        Write-Host "  Subscription    : $subscription (matches azd)"
        Write-Host "  azd environment : $environmentName / resource group: $group"
        Write-Host "  Azure SQL       : $($targets['AZURE_IT_SQL_SERVER']) / $($targets['AZURE_IT_SQL_DATABASE'])"
        Write-Host "  Blob            : $($targets['AZURE_IT_BLOB_ENDPOINT']) / $($targets['AZURE_IT_BLOB_CONTAINER'])"
        Write-Host "  Test queue      : $testNamespace / $($targets['AZURE_IT_SERVICEBUS_QUEUE']) (must require sessions)"
        Write-Host "  App queue       : $appNamespace / $($targets['AZURE_IT_APP_SERVICEBUS_QUEUE']) (never used by the tests)"
        Write-Host "  .NET SDK        : $sdk"
        Write-Host 'Writes : one dbo.Notification row (EntityType AzureIT, new EntityId), one private blob course_-1_<GUID>.png,'
        Write-Host '         and one message in a new session of the test queue.'
        Write-Host "Reads  : that row, this connection's TLS state (sys.dm_exec_connections), that blob, the container properties,"
        Write-Host '         only the new session of the test queue, and one anonymous GET of the new blob that must be denied.'
        Write-Host 'Cleanup: the row and the blob are kept; nothing is deleted automatically. The message is completed by the test'
        Write-Host '         and stays in its session only if the test fails after sending.'
        Write-AzureItMessage MANUAL "Before approving, confirm the targets, the DB user and permissions of $user, the Blob and Service Bus data roles, network access (SQL 1433 through the server firewall, HTTPS 443, AMQP 5671) and the cost (a paused serverless database resumes)."
        if ((Read-Host 'Type RUN to run the Azure integration tests against these targets') -cne 'RUN') {
            throw 'Cancelled; no tests were run.'
        }

        $base = Get-AzureItResultsRoot
        $null = New-Item -ItemType Directory -Force -Path $base -ErrorAction Stop
        $run = Join-Path $base ('run-{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), [guid]::NewGuid().ToString('N').Substring(0, 8))
        # A new directory per run: existing results are never deleted or overwritten.
        $null = New-Item -ItemType Directory -Path $run -ErrorAction Stop
        $trx = Join-Path $run 'azure-it.trx'
        foreach ($entry in $targets.GetEnumerator()) { [Environment]::SetEnvironmentVariable($entry.Key, $entry.Value, 'Process') }
        $env:AZURE_IT_APPROVED = 'YES'
        Write-AzureItMessage INFO "New test results: $trx"

        $code = Invoke-AzureItTests $run
        $result = Read-AzureItResult $trx
        if ($result.Retained.Count) {
            Write-AzureItMessage MANUAL 'Test data identifiers (no automatic cleanup; clean up separately after approval):'
            foreach ($line in $result.Retained) { Write-Host "  $line" }
        }
        foreach ($problem in $result.Problems) { Write-AzureItMessage FAIL $problem }
        if ($code -ne 0) { throw "dotnet test failed (exit code $code). Results: $trx" }
        if ($result.Problems.Count) { throw "The Azure integration test results are missing, skipped or failed. Results: $trx" }
        Write-AzureItMessage PASS "Azure SQL, Blob and Service Bus integration tests each ran and passed. Results: $trx"
        return 0
    }
    catch {
        Write-AzureItMessage FAIL $_.Exception.Message
        return 1
    }
    finally {
        # [Environment]::SetEnvironmentVariable would turn $null into an empty value, so remove variables that were absent.
        foreach ($name in $names) {
            if ($null -eq $original[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
            else { [Environment]::SetEnvironmentVariable($name, $original[$name], 'Process') }
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($args.Count) {
        Write-AzureItMessage FAIL 'This script takes no arguments. No test was run.'
        exit 1
    }
    exit (Invoke-AzureIt)
}
