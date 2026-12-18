# Fake-command tests for scripts/run-azure-it.ps1. az, azd and dotnet are PowerShell functions here, and test
# results are generated TRX files, so nothing connects to Azure, signs in, changes azd or runs the real tests.
. (Join-Path $PSScriptRoot '../../scripts/powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters @{} -RemainingArguments $args
if ($bootstrap.Handled) { exit $bootstrap.Code }
$ErrorActionPreference = 'Stop'

$appRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$runner = Join-Path $appRoot 'scripts/run-azure-it.ps1'
$fixtureRoot = Join-Path $PSScriptRoot ('TestResults/run-azure-it-tests-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Force -Path $fixtureRoot
Push-Location $appRoot
. $runner

$script:Watched = @($script:AzureItTargets) + @('AZURE_IT_APPROVED', 'AZURE_EXTENSION_USE_DYNAMIC_INSTALL', 'AZURE_AUTO_UPGRADE_ENABLE')
$script:Saved = @{}
foreach ($name in $script:Watched) { $script:Saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
$script:Passed = 0
$script:Calls = [Collections.Generic.List[string]]::new()
$script:Messages = [Collections.Generic.List[string]]::new()

function Assert-AzureItTest([bool]$Condition, [string]$Name) {
    if (-not $Condition) { throw "FAILED: $Name`nMessages: $($script:Messages -join ' | ')`nCalls: $($script:Calls -join ' | ')" }
    $script:Passed++
}

function New-AzureItFixture {
    return @{
        Interactive = $true; Answer = 'RUN'; Sdk = '10.0.405'; Restored = $true; AccountFails = $false
        Account = @{ 'user.type' = 'user'; 'user.name' = 'dev@example.test'; 'id' = '00000000-0000-0000-0000-000000000001' }
        Azd = @{
            AZURE_SUBSCRIPTION_ID = '00000000-0000-0000-0000-000000000001'
            AZURE_RESOURCE_GROUP = 'rg-fixture'
            AZURE_ENV_NAME = 'env-fixture'
            AZURE_IT_SQL_SERVER = 'sql-fixture.database.windows.net'
            AZURE_IT_SQL_DATABASE = 'ContosoUniversity'
            AZURE_IT_BLOB_ENDPOINT = 'https://stfixture.blob.core.windows.net'
            AZURE_IT_BLOB_CONTAINER = 'teaching-materials'
            AZURE_IT_SERVICEBUS_NAMESPACE = 'sb-fixture.servicebus.windows.net'
            AZURE_IT_SERVICEBUS_QUEUE = 'notifications-it'
            AZURE_IT_APP_SERVICEBUS_NAMESPACE = 'sb-fixture.servicebus.windows.net'
            AZURE_IT_APP_SERVICEBUS_QUEUE = 'notifications'
        }
        TestExit = 0; Outcomes = @('Passed', 'Passed', 'Passed'); WriteTrx = $true
    }
}

function Test-AzureItInteractive { return $script:F.Interactive }
function Test-AzureItPackagesRestored { return $script:F.Restored }
function Get-AzureItResultsRoot { return $script:ResultsRoot }
function Read-Host { $script:Prompts++; return $script:F.Answer }
function Write-AzureItMessage([string]$Status, [string]$Message) { $script:Messages.Add("[$Status] $Message") }

function az {
    $script:Calls.Add("az $($args -join ' ')")
    if ($script:F.AccountFails -or $args[0] -ne 'account' -or $args[1] -ne 'show') {
        $global:LASTEXITCODE = 1
        return
    }
    $global:LASTEXITCODE = 0
    return $script:F.Account[$args[[Array]::IndexOf($args, '--query') + 1]]
}

function azd {
    $script:Calls.Add("azd $($args -join ' ')")
    if ($args[0] -ne 'env' -or $args[1] -ne 'get-value' -or -not $script:F.Azd.ContainsKey($args[2])) {
        $global:LASTEXITCODE = 1
        return
    }
    $global:LASTEXITCODE = 0
    return $script:F.Azd[$args[2]]
}

function dotnet {
    $script:Calls.Add("dotnet $($args -join ' ')")
    if ($args[0] -eq '--version') {
        $global:LASTEXITCODE = 0
        return $script:F.Sdk
    }
    if ($args[0] -ne 'test') { throw "Unexpected dotnet call: $($args -join ' ')" }
    $script:TestEnvironment = @{}
    foreach ($name in $script:Watched) { $script:TestEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    if ($script:F.WriteTrx) {
        New-FakeTrx (Join-Path $args[[Array]::IndexOf($args, '--results-directory') + 1] 'azure-it.trx') $script:F.Outcomes
    }
    $global:LASTEXITCODE = $script:F.TestExit
}

function New-FakeTrx([string]$Path, [string[]]$Outcomes) {
    $results = for ($i = 0; $i -lt $script:AzureItTests.Count; $i++) {
        '<UnitTestResult testName="{0}" outcome="{1}"><Output><StdOut>Azure IT retained fixture {2}</StdOut></Output></UnitTestResult>' -f
            $script:AzureItTests[$i], $Outcomes[$i], $i
    }
    $passed = @($Outcomes | Where-Object { $_ -eq 'Passed' }).Count
    $executed = @($Outcomes | Where-Object { $_ -ne 'NotExecuted' }).Count
    $xml = '<?xml version="1.0" encoding="utf-8"?><TestRun xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010"><Results>{0}</Results>' -f ($results -join '')
    $xml += '<ResultSummary outcome="Completed"><Counters total="{0}" executed="{1}" passed="{2}" failed="{3}" notExecuted="{4}" /></ResultSummary></TestRun>' -f
        $Outcomes.Count, $executed, $passed, ($executed - $passed), ($Outcomes.Count - $executed)
    [IO.File]::WriteAllText($Path, $xml)
}

function Get-WatchedEnvironment {
    $values = @{}
    foreach ($name in $script:Watched) { $values[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    return $values
}

function Invoke-AzureItScenario([string]$Name, [scriptblock]$Arrange) {
    $script:F = New-AzureItFixture
    $script:Calls.Clear()
    $script:Messages.Clear()
    $script:Prompts = 0
    $script:TestEnvironment = $null
    $script:ResultsRoot = Join-Path $fixtureRoot $Name
    if ($Arrange) { & $Arrange }
    # Values in the caller's process that the script must restore, including an absent variable.
    [Environment]::SetEnvironmentVariable('AZURE_IT_SQL_SERVER', 'caller-sql', 'Process')
    [Environment]::SetEnvironmentVariable('AZURE_EXTENSION_USE_DYNAMIC_INSTALL', 'yes_prompt', 'Process')
    Remove-Item -LiteralPath 'Env:AZURE_IT_APPROVED' -ErrorAction SilentlyContinue
    $before = Get-WatchedEnvironment
    $location = (Get-Location).ProviderPath
    $code = @(Invoke-AzureIt 6>$null)[-1]
    $after = Get-WatchedEnvironment
    $changed = @($before.Keys | Where-Object { $before[$_] -cne $after[$_] })
    Assert-AzureItTest ($changed.Count -eq 0) "$Name restores the caller environment (changed: $($changed -join ', '))"
    Assert-AzureItTest ((Get-Location).ProviderPath -eq $location) "$Name keeps the caller location"
    return $code
}

function Test-AzureItMessage([string]$Pattern) { return @($script:Messages | Where-Object { $_ -like $Pattern }).Count -gt 0 }
function Get-AzureItTestCalls { return @($script:Calls | Where-Object { $_ -like 'dotnet test *' }) }

$failed = $false
try {
    $code = Invoke-AzureItScenario 'success' {
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $script:ResultsRoot 'run-previous')
        [IO.File]::WriteAllText((Join-Path $script:ResultsRoot 'run-previous/azure-it.trx'), 'previous result')
    }
    Assert-AzureItTest ($code -eq 0) 'success returns 0'
    Assert-AzureItTest ($script:Prompts -eq 1) 'success asks for approval once'
    $testCalls = @(Get-AzureItTestCalls)
    Assert-AzureItTest ($testCalls.Count -eq 1) 'success runs dotnet test once'
    Assert-AzureItTest ($testCalls[0] -like '*ContosoUniversity.AzureIntegrationTests.csproj --no-restore -p:RunAzureIntegrationTests=true --logger trx;LogFileName=azure-it.trx --results-directory *') 'success passes the integration test project and options'
    Assert-AzureItTest ($script:TestEnvironment['AZURE_IT_APPROVED'] -ceq 'YES') 'the test process gets the approval flag'
    Assert-AzureItTest ($script:TestEnvironment['AZURE_IT_SQL_SERVER'] -ceq 'sql-fixture.database.windows.net') 'targets come from azd, not from the caller environment'
    Assert-AzureItTest ($script:TestEnvironment['AZURE_EXTENSION_USE_DYNAMIC_INSTALL'] -ceq 'no') 'Azure CLI extension installs are disabled'
    Assert-AzureItTest (@($script:Calls | Where-Object { $_ -match '^(az (login|account set)|azd (env (set|select)|up|provision|deploy))' }).Count -eq 0) 'no login, subscription change or azd change'
    Assert-AzureItTest ((Get-Content -Raw -LiteralPath (Join-Path $script:ResultsRoot 'run-previous/azure-it.trx')) -ceq 'previous result') 'previous results are kept'
    Assert-AzureItTest (@(Get-ChildItem -Directory -LiteralPath $script:ResultsRoot | Where-Object Name -like 'run-*').Count -eq 2) 'each run writes a new results directory'
    Assert-AzureItTest (Test-AzureItMessage '[[]PASS]*') 'success reports PASS'

    $code = Invoke-AzureItScenario 'account-lookup-failure' { $script:F.AccountFails = $true }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Get-AzureItTestCalls).Count -eq 0) 'Azure CLI lookup failure stops before approval'
    Assert-AzureItTest (Test-AzureItMessage '*az login*') 'Azure CLI lookup failure explains the sign-in'

    $code = Invoke-AzureItScenario 'azd-lookup-failure' { $script:F.Azd.Remove('AZURE_IT_SERVICEBUS_QUEUE') }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Get-AzureItTestCalls).Count -eq 0) 'missing azd target stops before approval'
    Assert-AzureItTest (Test-AzureItMessage '*AZURE_IT_SERVICEBUS_QUEUE*set-dotnet-it-targets.ps1*') 'missing azd target points to set-dotnet-it-targets.ps1'

    $code = Invoke-AzureItScenario 'placeholder' { $script:F.Azd['AZURE_IT_SQL_SERVER'] = '<server>.database.windows.net' }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Test-AzureItMessage '*AZURE_IT_SQL_SERVER*')) 'placeholder target is treated as missing'

    $code = Invoke-AzureItScenario 'subscription-mismatch' { $script:F.Azd['AZURE_SUBSCRIPTION_ID'] = '00000000-0000-0000-0000-000000000002' }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Get-AzureItTestCalls).Count -eq 0) 'subscription mismatch stops before approval'
    Assert-AzureItTest ((Test-AzureItMessage '*differs*') -and @($script:Calls | Where-Object { $_ -like 'az account set*' }).Count -eq 0) 'subscription mismatch does not switch subscriptions'

    $code = Invoke-AzureItScenario 'queue-collision' {
        $script:F.Azd['AZURE_IT_SERVICEBUS_NAMESPACE'] = 'SB-Fixture'
        $script:F.Azd['AZURE_IT_SERVICEBUS_QUEUE'] = 'Notifications'
    }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Get-AzureItTestCalls).Count -eq 0) 'test queue equal to the app queue stops before approval'
    Assert-AzureItTest (Test-AzureItMessage '*is the app queue*') 'queue collision is reported'

    $code = Invoke-AzureItScenario 'dataprotection-container' { $script:F.Azd['AZURE_IT_BLOB_CONTAINER'] = 'dataprotection' }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Test-AzureItMessage '*Data Protection*')) 'Data Protection container is rejected'

    $code = Invoke-AzureItScenario 'service-principal' { $script:F.Account['user.type'] = 'servicePrincipal' }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and (Test-AzureItMessage '*user account*')) 'non-user Azure CLI account is rejected'

    $code = Invoke-AzureItScenario 'user-rejection' { $script:F.Answer = 'run' }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 1 -and (Get-AzureItTestCalls).Count -eq 0) 'anything but RUN cancels without running tests'
    Assert-AzureItTest (Test-AzureItMessage '*Cancelled*') 'cancellation is reported'

    $code = Invoke-AzureItScenario 'noninteractive' { $script:F.Interactive = $false }
    Assert-AzureItTest ($code -eq 1 -and $script:Prompts -eq 0 -and $script:Calls.Count -eq 0) 'noninteractive runs stop before any command'
    Assert-AzureItTest (Test-AzureItMessage '*Interactive approval is required*') 'noninteractive run is reported'

    $code = Invoke-AzureItScenario 'sdk-9' { $script:F.Sdk = '9.0.300' }
    Assert-AzureItTest ($code -eq 1 -and @($script:Calls | Where-Object { $_ -match '^az' }).Count -eq 0 -and (Test-AzureItMessage '*.NET 10 SDK*')) '.NET SDK other than 10 is rejected'

    $code = Invoke-AzureItScenario 'not-restored' { $script:F.Restored = $false }
    Assert-AzureItTest ($code -eq 1 -and @($script:Calls | Where-Object { $_ -match '^az' }).Count -eq 0 -and (Test-AzureItMessage '*dotnet build ContosoUniversity.sln*')) 'missing package restore is reported without downloading'

    $code = Invoke-AzureItScenario 'test-failure' {
        $script:F.TestExit = 1
        $script:F.Outcomes = @('Passed', 'Failed', 'Passed')
    }
    Assert-AzureItTest ($code -eq 1 -and (Test-AzureItMessage '*BlobAzureIT*did not pass*') -and (Test-AzureItMessage '*dotnet test failed*')) 'test failure fails the run'

    $code = Invoke-AzureItScenario 'skipped-test' { $script:F.Outcomes = @('Passed', 'Passed', 'NotExecuted') }
    Assert-AzureItTest ($code -eq 1 -and (Test-AzureItMessage '*ServiceBusAzureIT*NotExecuted*')) 'a skipped test fails the run even when dotnet test returns 0'

    $code = Invoke-AzureItScenario 'missing-results' { $script:F.WriteTrx = $false }
    Assert-AzureItTest ($code -eq 1 -and (Test-AzureItMessage '*Missing test result file*')) 'missing results fail the run even when dotnet test returns 0'

    Push-Location $fixtureRoot
    try { $code = Invoke-AzureItScenario 'wrong-directory' $null }
    finally { Pop-Location }
    Assert-AzureItTest ($code -eq 1 -and $script:Calls.Count -eq 0 -and (Test-AzureItMessage '*app root*')) 'running outside the app root stops before any command'

    # Real processes: noninteractive runs stop before calling az, azd or dotnet test.
    $pwsh = (Get-Process -Id $PID).Path
    $output = & $pwsh -NoLogo -NoProfile -NonInteractive -File $runner 2>&1 | Out-String
    Assert-AzureItTest ($LASTEXITCODE -eq 1 -and $output -match 'Interactive approval is required') 'PowerShell 7 process exits 1 when noninteractive'
    $output = & $pwsh -NoLogo -NoProfile -NonInteractive -File $runner -Unexpected 2>&1 | Out-String
    Assert-AzureItTest ($LASTEXITCODE -eq 1 -and $output -match 'takes no arguments') 'unexpected arguments stop the script'
    $windowsPowerShell = Get-Command powershell.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($windowsPowerShell) {
        $output = & $windowsPowerShell.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $runner 2>&1 | Out-String
        Assert-AzureItTest ($LASTEXITCODE -eq 1 -and $output -match 'Interactive approval is required') 'Windows PowerShell 5.1 delegates to PowerShell 7 and exits 1'
    }
}
catch {
    Write-Host "[FAIL] $($_.Exception.Message)"
    $failed = $true
}
finally {
    foreach ($name in $script:Watched) {
        if ($null -eq $script:Saved[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
        else { [Environment]::SetEnvironmentVariable($name, $script:Saved[$name], 'Process') }
    }
    Pop-Location
    Remove-Item -LiteralPath $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
    $resultsParent = Split-Path $fixtureRoot -Parent
    if ((Test-Path -LiteralPath $resultsParent) -and -not (Get-ChildItem -Force -LiteralPath $resultsParent)) {
        Remove-Item -LiteralPath $resultsParent -Force
    }
}
if ($failed) { exit 1 }
Write-Host "[PASS] scripts/run-azure-it.ps1 fake-command tests: $script:Passed assertions"
exit 0
