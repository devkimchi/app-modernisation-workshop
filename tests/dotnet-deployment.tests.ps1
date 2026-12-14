. (Join-Path $PSScriptRoot '..\scripts\powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters @{} -RemainingArguments $args
if ($bootstrap.Handled) { exit $bootstrap.Code }
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'scripts\dotnet-deployment.ps1')
$fixture = Join-Path $root ('.test-output\dotnet-deployment-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixture -Force
$credentialNames = @('AZURE_CLIENT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_TENANT_ID')
$savedCredentials = @{}
foreach ($name in $credentialNames) { $savedCredentials[$name] = [Environment]::GetEnvironmentVariable($name) }
$script:Passed = 0
$script:Calls = [Collections.Generic.List[string]]::new()
$script:Saved = [ordered]@{}
$script:Approved = $true
$script:Interactive = $true
$script:Case = 'success'
$script:Sleeps = [Collections.Generic.List[int]]::new()
$script:WebAttempts = 0
$adminId = '00000000-0000-0000-0000-00000000000a'
$clientId = '11111111-2222-3333-4444-555555555555'
$systemClientId = '66666666-7777-8888-9999-000000000000'
function New-DotnetFixture {
    return @{
        Azd = @{ AZURE_SUBSCRIPTION_ID = 'subscription-fixture'; AZURE_ENV_NAME = 'env-fixture'; AZURE_RESOURCE_GROUP = 'rg-fixture' }
        Apps = @(
            @{ name = 'web-fixture'; tags = @{ 'azd-service-name' = 'web' }; external = $true; identities = @{ '/ids/web' = @{} }
                registries = @('/ids/web'); env = @('sql-fixture.database.windows.net', 'school', $clientId, 'course-images', 'sb-fixture') }
        )
        Identities = @{ '/ids/web' = @{ name = 'web-identity'; clientId = $clientId; principalId = 'web-principal' } }
        ServicePrincipals = @{ 'system-principal' = $systemClientId }
        Servers = @(@{ name = 'sql-fixture'; fqdn = 'sql-fixture.database.windows.net' })
        Databases = @('master', 'school')
        Admins = @(@{ name = 'admin@example.test'; id = $adminId })
        SignedIn = $adminId
        Namespaces = @(@{ name = 'sb-fixture'; endpoint = 'https://sb-fixture.servicebus.windows.net:443/' })
        Queues = @('course-notifications', 'course-notifications-it')
        Accounts = @(@{ name = 'stfixture'; blob = 'https://stfixture.blob.core.windows.net/' })
        Containers = @('course-images', 'course-images-it')
        Rule = $null
        Sqlcmd = @('fake-odbc-sqlcmd', 'fake-go-sqlcmd')
    }
}
$script:Azure = New-DotnetFixture
function Assert-Deployment([bool]$Condition, [string]$Name) {
    if (-not $Condition) { throw "FAILED: $Name" }
    $script:Passed++
}
function Assert-DeploymentFailure([scriptblock]$Action, [string]$Name, [string]$Message) {
    $failure = $null
    try { & $Action | Out-Null } catch { $failure = $_.Exception.Message }
    Assert-Deployment ($null -ne $failure) $Name
    if ($Message) { Assert-Deployment ($failure -like "*$Message*") "$Name message: $failure" }
}
function Get-Argument([string[]]$Arguments, [string]$Name) { return $Arguments[[Array]::IndexOf($Arguments, $Name) + 1] }
function Test-WorkshopDeploymentInteractive { return $script:Interactive }
function Read-Host { if ($script:Approved) { 'APPLY' } else { 'no' } }
function Get-DotnetSqlcmdCandidates { return $script:Azure.Sqlcmd }
function fake-odbc-sqlcmd {
    $script:Calls.Add("odbc-sqlcmd $($args -join ' ')")
    $global:LASTEXITCODE = 1
    "Sqlcmd: Error: '-' or '/' does not have an associated argument."
}
function fake-go-sqlcmd {
    $line = "sqlcmd $($args -join ' ')"
    if ($args -contains '--version') { $global:LASTEXITCODE = 0; return 'sqlcmd: 1.8.2' }
    $script:Calls.Add($line)
    Assert-Deployment (-not (Test-Path Env:AZURE_CLIENT_SECRET) -and -not (Test-Path Env:AZURE_CLIENT_ID) -and -not (Test-Path Env:AZURE_TENANT_ID)) 'environment credentials removed for sqlcmd'
    $global:LASTEXITCODE = if ($script:Case -eq 'sql-failure' -and $line -match 'schema\.sql') { 1 } else { 0 }
}
function Invoke-WorkshopDeploymentTool {
    param([string]$Name, [string[]]$Arguments, [switch]$Quiet)
    $call = "$Name $($Arguments -join ' ')"
    $script:Calls.Add($call)
    $f = $script:Azure
    if ($Name -eq 'azd') {
        if ($Arguments[1] -eq 'get-value') {
            if (-not $f.Azd.ContainsKey($Arguments[2])) { throw 'azd failed (exit code 1).' }
            return $f.Azd[$Arguments[2]]
        }
        if ($Arguments[1] -eq 'set') { $script:Saved[$Arguments[2]] = $Arguments[3]; return }
        throw "Unexpected azd call: $call"
    }
    switch -Wildcard ($call) {
        'az account show *' { return 'subscription-fixture' }
        'az ad signed-in-user show *' { return $f.SignedIn }
        'az containerapp list *' { return ConvertTo-Json -InputObject @($f.Apps) -Depth 8 -Compress }
        'az identity show *' { return ConvertTo-Json -InputObject $f.Identities[(Get-Argument $Arguments '--ids')] -Compress }
        'az ad sp show *' { return $f.ServicePrincipals[(Get-Argument $Arguments '--id')] }
        'az group list *' { return @('rg-tagged') }
        'az sql server list *' { return ConvertTo-Json -InputObject @($f.Servers) -Depth 4 -Compress }
        'az sql db list *' { return $f.Databases }
        'az sql server ad-admin list *' { return ConvertTo-Json -InputObject @($f.Admins) -Depth 4 -Compress }
        'az sql server firewall-rule list *' { return $f.Rule }
        'az sql server firewall-rule create *' { return }
        'az servicebus namespace list *' { return ConvertTo-Json -InputObject @($f.Namespaces) -Depth 4 -Compress }
        'az servicebus queue list *' { return $f.Queues }
        'az storage account list *' { return ConvertTo-Json -InputObject @($f.Accounts) -Depth 4 -Compress }
        'az storage container-rm list *' { return $f.Containers }
        'az containerapp revision show *' {
            $health = if ($script:Case -eq 'unhealthy') { 'Unhealthy' } else { 'Healthy' }
            $running = switch ($script:Case) { 'max-scale' { 'RunningAtMaxScale' } 'scaled-to-zero' { 'ScaledToZero' } 'degraded' { 'Degraded' } default { 'Running' } }
            return ConvertTo-Json -InputObject @{ active = $true; health = $health; running = $running } -Compress
        }
        'az containerapp logs show *' { return 'fixture system event' }
        'az containerapp show *' {
            $ingress = @{ external = $true; targetPort = 8080; fqdn = 'web.example.test' }
            if ($script:Case -eq 'internal-ingress') { $ingress.external = $false }
            return ConvertTo-Json -InputObject @{ state = 'Succeeded'; latest = 'latest'; ready = 'latest'; ingress = $ingress } -Depth 4 -Compress
        }
        default { throw "Unexpected call: $call" }
    }
}
function Invoke-WebRequest {
    [CmdletBinding()]
    param($Uri, $TimeoutSec, $MaximumRedirection, [switch]$SkipHttpErrorCheck)
    $script:WebAttempts++
    if ($script:Case -eq 'http-failure' -or ($script:Case -eq 'cold-start' -and $script:WebAttempts -le 2)) { throw 'Fixture HTTP failure' }
    $status = switch ($script:Case) { 'http-not-found' { 404 } 'http-unavailable' { 503 } default { 200 } }
    $final = if ($script:Case -eq 'redirect-other-host') { 'https://login.example.test/' } else { "$Uri" }
    return @{ StatusCode = $status; BaseResponse = @{ RequestMessage = @{ RequestUri = [Uri]$final } } }
}
function Start-Sleep { param([int]$Seconds) $script:Sleeps.Add($Seconds) }
function Reset-Deployment {
    $script:Azure = New-DotnetFixture
    $script:Case = 'success'
    $script:Approved = $true
    $script:Interactive = $true
    $script:Saved.Clear()
    $script:Calls.Clear()
}
function Get-SqlcmdCalls { return @($script:Calls | Where-Object { $_ -like 'sqlcmd *' }) }
function Write-Sql([string]$Path, [string]$Text) {
    $null = New-Item -ItemType Directory -Path (Join-Path $fixture (Split-Path $Path -Parent)) -Force
    [IO.File]::WriteAllText((Join-Path $fixture $Path), $Text)
}
try {
    Push-Location $fixture
    Set-Content azure.yaml 'name: fixture'
    Write-Sql 'infra/db/schema.sql' "CREATE TABLE [dbo].[Course] ([CourseID] int PRIMARY KEY, [Title] nvarchar(50));`nGO`nINSERT INTO [dbo].[Course] VALUES (1045, N'Calculus');`nGO"
    Write-Sql 'ContosoUniversity/appsettings.json' '{ "ServiceBus": { "QueueName": "course-notifications" } }'

    $context = Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{})
    Assert-Deployment ($context.WebApp -eq 'web-fixture' -and $context.Web.Name -eq 'web-identity' -and $context.Web.ClientId -eq $clientId) 'web app identity resolved'
    $script:Azure.Apps[0].identities = $null
    $script:Azure.Apps[0].systemPrincipalId = 'system-principal'
    $context = Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{})
    Assert-Deployment ($context.Web.Name -eq 'web-fixture' -and $context.Web.ClientId -eq $systemClientId -and $context.Web.PrincipalId -eq 'system-principal') 'system-assigned identity resolved by app name and service principal client ID'
    $script:Azure.Apps[0].systemPrincipalId = $null
    Assert-DeploymentFailure { Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{}) } 'app without managed identity rejected' 'no user-assigned managed identity'
    Reset-Deployment
    Assert-Deployment ($context.Server -eq 'sql-fixture' -and $context.HostName -eq 'sql-fixture.database.windows.net') 'SQL server resolved'
    Assert-Deployment ($context.Database -eq 'school' -and $context.Admin -eq 'admin@example.test') 'database without master and administrator resolved'
    Assert-Deployment (-not ($script:Calls -match 'azd env get-value (AZURE_SQL|AZURE_WEB|WEB_URI)')) 'Modernize output names are not read'
    $script:Azure.Databases += 'reporting'
    Assert-Deployment ((Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{})).Database -eq 'school') 'database referenced by app settings'
    $script:Azure.Apps[0].env = @("Server=tcp:sql-fixture.database.windows.net,1433;Initial Catalog=reporting;Authentication=Active Directory Managed Identity;User Id=$clientId")
    Assert-Deployment ((Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{})).Database -eq 'reporting') 'database referenced by connection string'
    $script:Azure.Apps[0].env = @($clientId)
    Assert-DeploymentFailure { Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{}) } 'ambiguous databases' '-Database'
    Reset-Deployment
    $script:Azure.SignedIn = '00000000-0000-0000-0000-00000000000b'
    Assert-DeploymentFailure { Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{}) } 'signed-in user must be administrator' 'not the Microsoft Entra administrator'
    Reset-Deployment
    $script:Azure.Apps[0].external = $false
    Assert-DeploymentFailure { Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext @{}) } 'web app needs external ingress' '-WebApp'

    Reset-Deployment
    foreach ($ip in @('', '0.0.0.0', '255.255.255.255', '1.2.3')) {
        Assert-DeploymentFailure { Register-DotnetDatabaseClientIp @{ ClientIp = $ip } } "invalid IP: $ip"
    }
    $script:Approved = $false
    Assert-DeploymentFailure { Register-DotnetDatabaseClientIp @{ ClientIp = '203.0.113.7' } } 'declined firewall change'
    $script:Approved = $true
    $script:Interactive = $false
    Assert-DeploymentFailure { Register-DotnetDatabaseClientIp @{ ClientIp = '203.0.113.7' } } 'noninteractive firewall change'
    Assert-Deployment (-not ($script:Calls -like '*firewall-rule create*')) 'no denied firewall mutation'
    $script:Interactive = $true
    Register-DotnetDatabaseClientIp @{ ClientIp = '203.0.113.7' }
    Assert-Deployment (@($script:Calls -like 'az sql server firewall-rule create*--server sql-fixture --name allow-local-203-0-113-7 --start-ip-address 203.0.113.7 --end-ip-address 203.0.113.7*').Count -eq 1) 'single IP rule on discovered SQL server'
    $script:Azure.Rule = "203.0.113.7`t203.0.113.7"
    Register-DotnetDatabaseClientIp @{ ClientIp = '203.0.113.7' }
    Assert-Deployment (@($script:Calls -like '*firewall-rule create*').Count -eq 1) 'existing rule does not mutate'
    $script:Azure.Rule = "203.0.113.1`t203.0.113.10"
    Assert-DeploymentFailure { Register-DotnetDatabaseClientIp @{ ClientIp = '203.0.113.7' } } 'conflicting rule preserved'

    Reset-Deployment
    $env:AZURE_CLIENT_SECRET = 'fixture-secret'
    $env:AZURE_CLIENT_ID = 'fixture-client'
    $env:AZURE_TENANT_ID = 'fixture-tenant'
    Remove-Item Env:AZURE_USERNAME -ErrorAction SilentlyContinue
    Initialize-DotnetDatabase @{}
    $sqlRuns = Get-SqlcmdCalls
    Assert-Deployment ($sqlRuns.Count -eq 3) 'users, schema and verification SQL run'
    Assert-Deployment ($sqlRuns[0] -match 'dotnet-db-users\.sql' -and $sqlRuns[1] -match 'schema\.sql' -and $sqlRuns[2] -match 'dotnet-db-permissions\.sql') 'SQL order'
    Assert-Deployment ($sqlRuns[0] -match '^sqlcmd -S sql-fixture\.database\.windows\.net -d school --authentication-method ActiveDirectoryDefault -b -i ') 'Go sqlcmd uses Entra default authentication'
    Assert-Deployment ($sqlRuns[0] -match "-v identity_name=web-identity -v identity_client_id=$clientId -v database_name=school$") 'identity variables passed'
    Assert-Deployment ($sqlRuns[1] -notmatch ' -v ') 'application SQL gets no variables'
    Assert-Deployment ($env:AZURE_CLIENT_SECRET -eq 'fixture-secret' -and $env:AZURE_CLIENT_ID -eq 'fixture-client' -and $env:AZURE_TENANT_ID -eq 'fixture-tenant') 'environment credentials restored'
    Assert-Deployment (-not (Test-Path Env:AZURE_USERNAME)) 'unset credential variables stay unset'
    Assert-Deployment (@($script:Calls -like 'odbc-sqlcmd *').Count -eq 1) 'ODBC sqlcmd is probed and skipped'
    Reset-Deployment
    $script:Case = 'sql-failure'
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'SQL failure stops initialization' 'schema.sql'
    Assert-Deployment ((Get-SqlcmdCalls).Count -eq 2) 'verification does not run after SQL failure'
    Assert-Deployment ($env:AZURE_CLIENT_SECRET -eq 'fixture-secret') 'credentials restored after failure'
    Reset-Deployment
    $script:Approved = $false
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'declined initialization'
    Assert-Deployment ((Get-SqlcmdCalls).Count -eq 0) 'declined initialization runs no SQL'
    Reset-Deployment
    $script:Interactive = $false
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'noninteractive initialization'
    Reset-Deployment
    $script:Azure.Sqlcmd = @('fake-odbc-sqlcmd')
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'ODBC sqlcmd only' 'Go version of sqlcmd'
    Reset-Deployment
    $script:Azure.Identities['/ids/web'].name = "web'identity"
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'unsafe identity name' 'Unsupported managed identity name'
    Reset-Deployment
    $script:Azure.Identities['/ids/web'].clientId = 'not-a-guid'
    $script:Azure.Apps[0].env = @('not-a-guid', 'school')
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'invalid client ID' 'invalid client ID'
    Reset-Deployment
    Write-Sql 'infra/db/principals.sql' "CREATE USER [<WEB_IDENTITY_NAME>] FROM EXTERNAL PROVIDER;`nALTER ROLE db_datareader ADD MEMBER [<WEB_IDENTITY_NAME>];"
    Write-Sql 'infra/db/seed.sql' "INSERT INTO [dbo].[Course] VALUES (4022, N'Microeconomics');"
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'multiple runnable SQL files' '-SqlPath'
    Initialize-DotnetDatabase @{ SqlPath = @('infra/db/schema.sql', 'infra/db/seed.sql') }
    $sqlRuns = Get-SqlcmdCalls
    Assert-Deployment ($sqlRuns.Count -eq 4 -and $sqlRuns[1] -match 'schema\.sql' -and $sqlRuns[2] -match 'seed\.sql') 'SqlPath order'
    Write-Sql 'variables.sql' "INSERT INTO [dbo].[Course] VALUES (1, N'`$(title)');"
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{ SqlPath = @('variables.sql') } } 'sqlcmd variables in app SQL rejected' 'workshop step 5'
    Remove-Item -LiteralPath (Join-Path $fixture 'infra') -Recurse -Force
    Assert-DeploymentFailure { Initialize-DotnetDatabase @{} } 'no SQL under infra' 'No SQL files'
    Write-Sql 'infra/db/schema.sql' 'CREATE TABLE [dbo].[Course] ([CourseID] int PRIMARY KEY);'

    Reset-Deployment
    Test-DotnetDeploymentStatus @{} | Out-Null
    $script:Passed++
    Assert-Deployment (-not ($script:Calls -match 'logs show.*--follow')) 'logs are bounded'
    foreach ($case in @('max-scale', 'scaled-to-zero', 'cold-start')) {
        $script:Case = $case
        $script:WebAttempts = 0
        $script:Sleeps.Clear()
        Test-DotnetDeploymentStatus @{} | Out-Null
        $script:Passed++
    }
    Assert-Deployment ($script:WebAttempts -eq 3 -and $script:Sleeps.Count -eq 2) 'web check retries while the app starts'
    foreach ($case in @('unhealthy', 'degraded', 'internal-ingress', 'http-failure', 'http-unavailable', 'http-not-found', 'redirect-other-host')) {
        $script:Case = $case
        $script:WebAttempts = 0
        $script:Sleeps.Clear()
        Assert-DeploymentFailure { Test-DotnetDeploymentStatus @{} } "status: $case"
        if ($case -in @('http-failure', 'http-unavailable')) { Assert-Deployment ($script:WebAttempts -eq 6 -and $script:Sleeps.Count -eq 5) "$case stops after six attempts" }
        if ($case -eq 'http-not-found') { Assert-Deployment ($script:WebAttempts -eq 1 -and $script:Sleeps.Count -eq 0) 'HTTP 404 is not retried' }
    }

    Reset-Deployment
    Set-DotnetItTargets @{}
    Assert-Deployment ($script:Saved.Count -eq 8) 'eight integration test values saved'
    Assert-Deployment ($script:Saved['AZURE_IT_SQL_SERVER'] -eq 'sql-fixture.database.windows.net' -and $script:Saved['AZURE_IT_SQL_DATABASE'] -eq 'school') 'SQL targets saved'
    Assert-Deployment ($script:Saved['AZURE_IT_BLOB_CONTAINER'] -eq 'course-images-it' -and $script:Saved['AZURE_IT_BLOB_ENDPOINT'] -eq 'https://stfixture.blob.core.windows.net') 'Blob targets saved'
    Assert-Deployment ($script:Saved['AZURE_IT_APP_SERVICEBUS_QUEUE'] -eq 'course-notifications' -and $script:Saved['AZURE_IT_SERVICEBUS_QUEUE'] -eq 'course-notifications-it') 'queues saved'
    Reset-Deployment
    $script:Interactive = $false
    Assert-DeploymentFailure { Set-DotnetItTargets @{} } 'noninteractive IT target save'
    Assert-Deployment ($script:Saved.Count -eq 0) 'noninteractive save changes nothing'
    Reset-Deployment
    $script:Azure.Azd.Remove('AZURE_RESOURCE_GROUP')
    Set-DotnetItTargets @{}
    Assert-Deployment ($script:Saved.Count -eq 9 -and $script:Saved['AZURE_RESOURCE_GROUP'] -eq 'rg-tagged') 'discovered resource group saved when azd lacks it'

    $outside = Join-Path $fixture 'outside'
    $null = New-Item -ItemType Directory -Path $outside
    Push-Location $outside
    try {
        foreach ($wrapper in @('get-dotnet-db-info', 'register-dotnet-db-client-ip', 'initialize-dotnet-db', 'check-dotnet-deployment', 'set-dotnet-it-targets')) {
            $path = Join-Path $root "scripts\$wrapper.ps1"
            $output = & (Join-Path $PSHOME 'pwsh') -NoLogo -NoProfile -File $path -Help 2>&1 | Out-String
            Assert-Deployment ($LASTEXITCODE -eq 0 -and $output -match 'Run from the application root') "wrapper help: $wrapper"
            $arguments = @('-ResourceGroup', 'rg-fixture')
            if ($wrapper -eq 'register-dotnet-db-client-ip') { $arguments += @('-ClientIp', '203.0.113.7') }
            if ($wrapper -eq 'initialize-dotnet-db') { $arguments += @('-SqlPath', 'schema.sql') }
            $output = & (Join-Path $PSHOME 'pwsh') -NoLogo -NoProfile -NonInteractive -File $path @arguments 2>&1 | Out-String
            Assert-Deployment ($LASTEXITCODE -eq 1 -and $output -match 'application root containing azure\.yaml') "wrapper forwards options to the module: $wrapper"
        }
    }
    finally { Pop-Location }
}
finally {
    Pop-Location
    foreach ($name in $credentialNames) {
        if ($null -eq $savedCredentials[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
        else { Set-Item -LiteralPath "Env:$name" -Value $savedCredentials[$name] }
    }
    Remove-Item -LiteralPath $fixture -Recurse -Force
}
Write-Host "PASS: $script:Passed .NET deployment helper assertions (mocked tools only)"
