. (Join-Path $PSScriptRoot '..\scripts\powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters @{} -RemainingArguments $args
if ($bootstrap.Handled) { exit $bootstrap.Code }
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'scripts\java-deployment.ps1')
$fixture = Join-Path $root ('.test-output\deployment-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixture -Force
$savedPassword = $env:PGPASSWORD
$savedRoot = $env:PGSSLROOTCERT
$savedMode = $env:PGSSLMODE
$script:Passed = 0
$script:Calls = [Collections.Generic.List[string]]::new()
$script:Saved = [ordered]@{}
$script:Approved = $true
$script:Interactive = $true
$script:Case = 'success'
$script:Sleeps = [Collections.Generic.List[int]]::new()
$script:WebAttempts = 0
$adminId = '00000000-0000-0000-0000-00000000000a'
function New-DeploymentFixture {
    return @{
        Azd = @{ AZURE_SUBSCRIPTION_ID = 'subscription-fixture'; AZURE_ENV_NAME = 'env-fixture'; AZURE_RESOURCE_GROUP = 'rg-fixture' }
        TaggedGroups = @('rg-tagged')
        TaggedResources = @('rg-resources', 'RG-RESOURCES')
        Apps = @(
            @{ name = 'web-fixture'; tags = @{ 'azd-service-name' = 'web' }; external = $true; identities = @{ '/ids/web' = @{} }
                registries = @('/ids/web'); env = @('pg-fixture', 'assets_manager', 'web-client') },
            @{ name = 'worker-fixture'; tags = @{ 'azd-service-name' = 'worker' }; external = $null; identities = @{ '/ids/worker' = @{} }
                registries = @('/ids/worker'); env = @('worker-client', 'assets', 'sb-fixture') }
        )
        Identities = @{
            '/ids/web' = @{ name = 'web-identity'; clientId = 'web-client'; principalId = 'web-principal' }
            '/ids/worker' = @{ name = 'worker-identity'; clientId = 'worker-client'; principalId = 'worker-principal' }
            '/ids/acr' = @{ name = 'acr-identity'; clientId = 'acr-client'; principalId = 'acr-principal' }
        }
        Servers = @(@{ name = 'pg-fixture'; fqdn = 'pg-fixture.postgres.database.azure.com' })
        Databases = @('postgres', 'azure_maintenance', 'azure_sys', 'assets_manager')
        Admins = @(@{ name = 'admin@example.test'; id = $adminId })
        SignedIn = $adminId
        Namespaces = @(@{ name = 'sb-fixture'; endpoint = 'https://sb-fixture.servicebus.windows.net:443/' })
        Queues = @('image-processing', 'image-processing-it')
        Accounts = @(@{ name = 'stfixture'; blob = 'https://stfixture.blob.core.windows.net/' })
        Containers = @('assets', 'assets-it')
        Rule = $null
    }
}
$script:Azure = New-DeploymentFixture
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
$script:Confirmations = [Collections.Generic.List[string]]::new()
$confirmChange = ${function:Confirm-WorkshopDeploymentChange}
function Confirm-WorkshopDeploymentChange { param([string]$Message) $script:Confirmations.Add($Message); & $confirmChange $Message }
function Invoke-WorkshopDeploymentTool {
    param([string]$Name, [string[]]$Arguments, [switch]$Quiet)
    $call = "$Name $($Arguments -join ' ')"
    $script:Calls.Add($call)
    $f = $script:Azure
    if ($script:Case -eq 'query-failure' -and $Name -eq 'az') { throw 'Fixture query failure' }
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
        'az account get-access-token *' { if ($script:Case -ne 'empty-token') { return 'fixture-secret-token' }; return }
        'az ad signed-in-user show *' { return $f.SignedIn }
        'az group list *' { return $f.TaggedGroups }
        'az resource list *' { return $f.TaggedResources }
        'az containerapp list *' { return ConvertTo-Json -InputObject @($f.Apps) -Depth 8 -Compress }
        'az identity show *' { return ConvertTo-Json -InputObject $f.Identities[(Get-Argument $Arguments '--ids')] -Compress }
        'az postgres flexible-server list *' { return ConvertTo-Json -InputObject @($f.Servers) -Depth 4 -Compress }
        'az postgres flexible-server db list *' { return $f.Databases }
        'az postgres flexible-server microsoft-entra-admin list *' { return ConvertTo-Json -InputObject @($f.Admins) -Depth 4 -Compress }
        'az postgres flexible-server firewall-rule list *' { return $f.Rule }
        'az postgres flexible-server firewall-rule create *' { return }
        'az servicebus namespace list *' { return ConvertTo-Json -InputObject @($f.Namespaces) -Depth 4 -Compress }
        'az servicebus queue list *' { return $f.Queues }
        'az storage account list *' { return ConvertTo-Json -InputObject @($f.Accounts) -Depth 4 -Compress }
        'az storage container-rm list *' { return $f.Containers }
        'az containerapp revision show *' {
            $running = switch ($script:Case) {
                'web-scaled-down' { if ($Arguments -contains 'web-fixture') { 'ScaledToZero' } else { 'Running' } }
                'worker-scaled-down' { if ($Arguments -contains 'worker-fixture') { 'ScaledToZero' } else { 'Running' } }
                'max-scale' { 'RunningAtMaxScale' }
                'degraded' { 'Degraded' }
                default { 'Running' }
            }
            $health = if ($script:Case -eq 'unhealthy') { 'Unhealthy' } else { 'Healthy' }
            return ConvertTo-Json -InputObject @{ active = $true; health = $health; running = $running } -Compress
        }
        'az containerapp logs show *' { return 'fixture system event' }
        'az containerapp show *' {
            $ready = if ($script:Case -eq 'stale-revision') { 'previous' } else { 'latest' }
            $ingress = $null
            if ((Get-Argument $Arguments '--name') -eq 'web-fixture') {
                $port = if ($script:Case -eq 'custom-port') { 5000 } else { 8080 }
                $ingress = @{ external = $true; targetPort = $port; fqdn = 'web.example.test' }
            }
            elseif ($script:Case -eq 'worker-ingress') { $ingress = @{ external = $false; targetPort = 8080; fqdn = 'worker.internal.test' } }
            return ConvertTo-Json -InputObject @{ state = 'Succeeded'; latest = 'latest'; ready = $ready; ingress = $ingress } -Depth 4 -Compress
        }
        default { throw "Unexpected call: $call" }
    }
}
function psql {
    $script:Calls.Add("psql $($args -join ' ')")
    Assert-Deployment ($env:PGPASSWORD -ceq 'fixture-secret-token') 'token supplied only in environment'
    Assert-Deployment ($env:PGSSLMODE -ceq 'verify-full') 'TLS verification is enforced'
    Assert-Deployment (($args -join ' ') -notmatch 'fixture-secret-token') 'no token in arguments'
    $global:LASTEXITCODE = if ($script:Case -eq 'sql-failure') { 1 } else { 0 }
}
function Invoke-WebRequest {
    [CmdletBinding()]
    param($Uri, $TimeoutSec, $MaximumRedirection, [switch]$SkipHttpErrorCheck)
    if ("$Uri" -match 'cacerts.digicert.com|microsoft.com/pkiops') {
        if ($script:Case -eq 'download-failure') { throw 'Fixture download failure' }
        return @{ Content = $script:CertificateBytes }
    }
    $script:WebAttempts++
    if ($script:Case -eq 'http-failure' -or ($script:Case -eq 'cold-start' -and $script:WebAttempts -le 2)) { throw 'Fixture HTTP failure' }
    $final = switch ($script:Case) {
        'redirect-same-host' { 'https://web.example.test/storage' }
        'redirect-other-host' { 'https://login.example.test/' }
        default { "$Uri" }
    }
    return @{ StatusCode = $(if ($script:Case -eq 'http-redirect') { 302 } else { 200 }); BaseResponse = @{ RequestMessage = @{ RequestUri = [Uri]$final } } }
}
function Start-Sleep { param([int]$Seconds) $script:Sleeps.Add($Seconds) }
function Reset-Deployment {
    $script:Azure = New-DeploymentFixture
    $script:Case = 'success'
    $script:Approved = $true
    $script:Interactive = $true
    $script:Saved.Clear()
}
function Get-Info([hashtable]$Options = @{}) { return Get-JavaDatabaseInfo (Get-WorkshopDeploymentContext $Options) }
function Write-Sql([string]$Path, [string]$Text) {
    $directory = Split-Path $Path -Parent
    if ($directory) { $null = New-Item -ItemType Directory -Path $directory -Force }
    [IO.File]::WriteAllText((Join-Path $fixture $Path), $Text)
}
function Get-Problems([string]$Text, [string]$Dialect = 'postgresql') {
    Write-Sql 'check.sql' $Text
    return @(Get-WorkshopSqlProblems (Join-Path $fixture 'check.sql') $Dialect)
}
try {
    Push-Location $fixture
    Set-Content azure.yaml 'name: fixture'
    Write-Sql 'infra/database/schema.sql' "\set ON_ERROR_STOP on`n-- Grants are applied by the workshop scripts.`nCREATE TABLE IF NOT EXISTS image_metadata (id varchar(255) PRIMARY KEY, uploaded_at timestamp DEFAULT now()::timestamp);`nINSERT INTO image_metadata (id) VALUES ('Grant <b>writing</b> 10:30');"
    Write-Sql 'web/src/main/resources/application.properties' "spring.cloud.azure.servicebus.entity-name=image-processing`n"
    Write-Sql 'web/src/test/resources/application-it.properties' "queue=image-processing-it`ncontainer=assets-it`n"
    Set-Content roots.pem 'fixture-ca'
    $env:PGSSLROOTCERT = Join-Path $fixture 'roots.pem'
    $env:PGPASSWORD = 'previous-password'
    $env:PGSSLMODE = 'previous-mode'

    $context = Get-Info
    Assert-Deployment ($context.Group -eq 'rg-fixture' -and $context.WebApp -eq 'web-fixture' -and $context.WorkerApp -eq 'worker-fixture') 'apps resolved from ingress'
    Assert-Deployment ($context.Web.Name -eq 'web-identity' -and $context.Worker.PrincipalId -eq 'worker-principal') 'identities resolved from apps'
    Assert-Deployment ($context.Server -eq 'pg-fixture' -and $context.HostName -eq 'pg-fixture.postgres.database.azure.com') 'server resolved from resource group'
    Assert-Deployment ($context.Database -eq 'assets_manager' -and $context.Admin -eq 'admin@example.test') 'database and administrator resolved'
    Assert-Deployment (-not ($script:Calls -match 'azd env get-value (POSTGRESQL|WEB_|WORKER_|SERVICE_BUS)')) 'Modernize output names are not read'

    $script:Azure.Azd.Remove('AZURE_RESOURCE_GROUP')
    Assert-Deployment ((Get-WorkshopDeploymentContext @{}).Group -eq 'rg-tagged') 'resource group from azd-env-name tag'
    $script:Azure.TaggedGroups = @()
    Assert-Deployment ((Get-WorkshopDeploymentContext @{}).Group -eq 'rg-resources') 'resource group from tagged resources'
    $script:Azure.TaggedResources = @('rg-a', 'rg-b')
    Assert-DeploymentFailure { Get-WorkshopDeploymentContext @{} } 'ambiguous tagged resource groups' '-ResourceGroup'
    Assert-Deployment ((Get-WorkshopDeploymentContext @{ ResourceGroup = 'rg-explicit' }).Group -eq 'rg-explicit') 'resource group parameter wins'
    Reset-Deployment
    $script:Azure.Azd.Remove('AZURE_ENV_NAME')
    Assert-DeploymentFailure { Get-WorkshopDeploymentContext @{} } 'azd environment name required'

    Reset-Deployment
    $script:Azure.Apps += @{ name = 'other-web'; tags = $null; external = $true; identities = @{ '/ids/web' = @{} }; registries = @(); env = @() }
    Assert-Deployment ((Get-Info).WebApp -eq 'web-fixture') 'azd-service-name tag narrows external apps'
    $script:Azure.Apps[0].tags = @{}
    Assert-DeploymentFailure { Get-Info } 'ambiguous web apps' '-WebApp'
    Assert-Deployment ((Get-Info @{ WebApp = 'web-fixture' }).WebApp -eq 'web-fixture') 'web app parameter wins'
    Assert-DeploymentFailure { Get-Info @{ WebApp = 'missing-web' } } 'unknown web app parameter'
    Reset-Deployment
    $script:Azure.Apps = @($script:Azure.Apps[0])
    Assert-DeploymentFailure { Get-Info } 'missing worker app' '-WorkerApp'

    Reset-Deployment
    $script:Azure.Apps[0].identities = @{ '/ids/web' = @{}; '/ids/acr' = @{} }
    Assert-Deployment ((Get-Info).Web.Name -eq 'web-identity') 'client ID in app settings selects identity'
    $script:Azure.Apps[0].env = @('pg-fixture')
    $script:Azure.Apps[0].registries = @('/ids/acr')
    Assert-Deployment ((Get-Info).Web.Name -eq 'web-identity') 'registry-only identity is skipped'
    $script:Azure.Apps[0].registries = @()
    Assert-DeploymentFailure { Get-Info } 'ambiguous identities' 'multiple user-assigned identities'
    Reset-Deployment
    $script:Azure.Apps[0].identities = $null
    $script:Azure.Apps[0].systemPrincipalId = 'web-system-principal'
    $script:Azure.Apps[1].identities = $null
    $script:Azure.Apps[1].systemPrincipalId = 'worker-system-principal'
    $sysContext = Get-Info
    Assert-Deployment ($sysContext.Web.Name -eq 'web-fixture' -and $sysContext.Web.PrincipalId -eq 'web-system-principal' -and $sysContext.Worker.Name -eq 'worker-fixture' -and $sysContext.Worker.PrincipalId -eq 'worker-system-principal') 'system-assigned identities resolved by app name and principal ID'
    $script:Azure.Apps[1].systemPrincipalId = 'web-system-principal'
    Assert-DeploymentFailure { Get-Info } 'shared system-assigned principal ID rejected' 'different managed identities'
    Reset-Deployment
    $script:Azure.Apps[0].identities = $null
    Assert-DeploymentFailure { Get-Info } 'missing identity' 'no user-assigned managed identity'
    Reset-Deployment
    $script:Azure.Apps[1].identities = @{ '/ids/web' = @{} }
    Assert-DeploymentFailure { Get-Info } 'shared web and worker identity' 'different managed identities'
    Reset-Deployment
    $script:Azure.Identities['/ids/web'].name = ''
    Assert-DeploymentFailure { Get-Info } 'identity without name'
    Reset-Deployment
    $script:Case = 'query-failure'
    Assert-DeploymentFailure { Get-Info } 'Azure query failure'

    Reset-Deployment
    $script:Azure.Servers += @{ name = 'pg-other'; fqdn = 'pg-other.postgres.database.azure.com' }
    Assert-Deployment ((Get-Info).Server -eq 'pg-fixture') 'server referenced by app settings'
    $script:Azure.Apps[0].env = @('jdbc:postgresql://pg-other.postgres.database.azure.com:5432/assets_manager?sslmode=require', 'web-client')
    Assert-Deployment ((Get-Info).Server -eq 'pg-other') 'server referenced by JDBC URL'
    $script:Azure.Apps[0].env = @('web-client')
    Assert-DeploymentFailure { Get-Info } 'ambiguous servers' '-Server'
    Assert-Deployment ((Get-Info @{ Server = 'pg-other' }).HostName -eq 'pg-other.postgres.database.azure.com') 'server parameter wins'
    Reset-Deployment
    $script:Azure.Databases += 'other_db'
    Assert-Deployment ((Get-Info).Database -eq 'assets_manager') 'database referenced by app settings'
    $script:Azure.Apps[0].env = @('web-client', 'jdbc:postgresql://pg-fixture.postgres.database.azure.com:5432/other_db')
    Assert-Deployment ((Get-Info).Database -eq 'other_db') 'database referenced by JDBC URL'
    $script:Azure.Apps[0].env = @('web-client')
    Assert-DeploymentFailure { Get-Info } 'ambiguous databases' '-Database'
    Assert-Deployment ((Get-Info @{ Database = 'other_db' }).Database -eq 'other_db') 'database parameter wins'
    Reset-Deployment
    $script:Azure.Admins = @(@{ nestedName = 'admin@example.test'; nestedId = $adminId })
    Assert-Deployment ((Get-Info).Admin -eq 'admin@example.test') 'nested administrator fields'
    $script:Azure.SignedIn = '00000000-0000-0000-0000-00000000000b'
    Assert-DeploymentFailure { Get-Info } 'signed-in user must be administrator' 'not a Microsoft Entra administrator'

    Reset-Deployment
    foreach ($ip in @('', '0.0.0.0', '255.255.255.255', '256.1.1.1', '1.2.3', '1.2.3.04', '::1')) {
        Assert-DeploymentFailure { Register-JavaDatabaseClientIp @{ ClientIp = $ip } } "invalid IP: $ip"
    }
    $script:Calls.Clear()
    $script:Approved = $false
    Assert-DeploymentFailure { Register-JavaDatabaseClientIp @{ ClientIp = '203.0.113.7' } } 'declined firewall change'
    Assert-Deployment (-not ($script:Calls -like '*firewall-rule create*')) 'no denied mutation'
    $script:Approved = $true
    $script:Interactive = $false
    Assert-DeploymentFailure { Register-JavaDatabaseClientIp @{ ClientIp = '203.0.113.7' } } 'noninteractive firewall denied'
    $script:Interactive = $true
    Register-JavaDatabaseClientIp @{ ClientIp = '203.0.113.7' }
    Assert-Deployment (@($script:Calls -like '*firewall-rule create*--server-name pg-fixture*').Count -eq 1) 'approved single-IP change on discovered server'
    $script:Azure.Rule = "203.0.113.7`t203.0.113.7"
    Register-JavaDatabaseClientIp @{ ClientIp = '203.0.113.7' }
    Assert-Deployment (@($script:Calls -like '*firewall-rule create*').Count -eq 1) 'existing rule does not mutate'
    $script:Azure.Rule = "203.0.113.1`t203.0.113.10"
    Assert-DeploymentFailure { Register-JavaDatabaseClientIp @{ ClientIp = '203.0.113.7' } } 'conflicting rule preserved'

    Reset-Deployment
    Invoke-JavaDatabaseSql users @{}
    $last = @($script:Calls -like 'psql *')[-1]
    Assert-Deployment ($last -match '--pset pager=off ' -and $last -match '--dbname postgres ' -and $last -match 'java-db-users\.sql --file .*java-db-permissions\.sql$') 'users phase runs workshop SQL on postgres with pager off'
    Assert-Deployment ($last -match '--set web_identity_object_id=web-principal' -and $last -match '--set worker_identity_name=worker-identity') 'identity names and object IDs passed'
    Assert-Deployment ($last -match '--set verify_schema=false') 'users phase skips table verification'
    Assert-Deployment ($script:Confirmations[-1] -like '* and create the web/worker principals if missing and grant CONNECT and schema USAGE? This changes*') "users confirmation describes the change: $($script:Confirmations[-1])"
    Invoke-JavaDatabaseSql schema @{}
    $last = @($script:Calls -like 'psql *')[-1]
    Assert-Deployment ($script:Confirmations[-1] -like '* and run *schema.sql and grant the web/worker table permissions? This changes*') "schema confirmation describes the change: $($script:Confirmations[-1])"
    Assert-Deployment ($last -match '--pset pager=off ' -and $last -match '--dbname assets_manager ' -and $last -match 'schema\.sql --file .*java-db-grants\.sql --file .*java-db-permissions\.sql$') 'schema phase runs app SQL, grants and verification with pager off'
    Assert-Deployment ($last -match '--set verify_schema=true') 'schema phase verifies tables'
    foreach ($case in @('sql-failure', 'empty-token')) {
        $script:Case = $case
        Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{} } $case
        Assert-Deployment ($env:PGPASSWORD -ceq 'previous-password' -and $env:PGSSLMODE -ceq 'previous-mode') "credential environment restored: $case"
    }
    Reset-Deployment
    $script:Azure.SignedIn = '00000000-0000-0000-0000-00000000000b'
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql users @{} } 'wrong administrator'
    Reset-Deployment
    $count = @($script:Calls -like 'psql *').Count
    $script:Approved = $false
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{} } 'declined SQL'
    Assert-Deployment (@($script:Calls -like 'psql *').Count -eq $count) 'declined SQL does not run psql'
    Reset-Deployment

    Write-Sql 'infra/database/principals.sql' "\set ON_ERROR_STOP on`nSELECT * FROM pgaadauth_create_principal('<WEB_MANAGED_IDENTITY_NAME>', false, false);"
    Write-Sql 'infra/database/init.sql' "CREATE TABLE IF NOT EXISTS image_metadata (id varchar(255));`nGRANT SELECT ON image_metadata TO `"<WEB_MANAGED_IDENTITY_NAME>`";"
    Invoke-JavaDatabaseSql schema @{}
    Assert-Deployment (@($script:Calls -like 'psql *')[-1] -match 'schema\.sql --file') 'invalid Modernize SQL files are skipped'
    Write-Sql 'infra/database/seed.sql' "INSERT INTO image_metadata (id) VALUES ('seed');"
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{} } 'multiple runnable SQL files' '-SqlPath'
    Invoke-JavaDatabaseSql schema @{ SqlPath = @('infra/database/seed.sql', 'infra/database/schema.sql') }
    Assert-Deployment (@($script:Calls -like 'psql *')[-1] -match 'seed\.sql --file .*schema\.sql --file') 'SqlPath keeps the requested order'
    Remove-Item -LiteralPath (Join-Path $fixture 'infra') -Recurse -Force
    Write-Sql 'infra/db/002-seed.sql' "INSERT INTO image_metadata (id) VALUES ('seed');"
    Write-Sql 'infra/db/001-schema.sql' 'CREATE TABLE IF NOT EXISTS image_metadata (id varchar(255));'
    Invoke-JavaDatabaseSql schema @{}
    Assert-Deployment (@($script:Calls -like 'psql *')[-1] -match '001-schema\.sql --file .*002-seed\.sql --file') 'numbered SQL files run in order'
    $count = @($script:Calls -like 'psql *').Count
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{ SqlPath = @('infra/database/init.sql') } } 'missing SqlPath'
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{ SqlPath = @('roots.pem', 'missing.sql') } } 'missing SqlPath after valid file'
    Write-Sql 'grant.sql' 'GRANT ALL ON image_metadata TO PUBLIC;'
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{ SqlPath = @('grant.sql') } } 'SqlPath with permission statement' 'workshop step 5'
    Assert-Deployment (@($script:Calls -like 'psql *').Count -eq $count) 'rejected SQL does not run psql'
    Remove-Item -LiteralPath (Join-Path $fixture 'infra') -Recurse -Force
    Assert-DeploymentFailure { Invoke-JavaDatabaseSql schema @{} } 'no SQL under infra' 'No SQL files'

    Assert-Deployment ((Get-Problems "CREATE TABLE a (id int);`n-- GRANT ALL TO x`n/* CREATE USER x */ INSERT INTO a VALUES ('DROP TABLE a; <b>bold</b> 10:30 :support');`nSELECT now()::date;").Count -eq 0) 'comments, strings, casts and HTML are allowed'
    Assert-Deployment ((Get-Problems "\set ON_ERROR_STOP on`n\echo 'Creating tables'`nCREATE TABLE a (id int);").Count -eq 0) 'ON_ERROR_STOP and echo are allowed'
    Assert-Deployment ((Get-Problems 'GRANT SELECT ON a TO "<WEB_MANAGED_IDENTITY_NAME>";') -match 'placeholder <WEB_MANAGED_IDENTITY_NAME>').Count 'placeholder rejected'
    Assert-Deployment ((Get-Problems "SELECT * FROM pgaadauth_create_principal('web', false, false);") -contains 'Microsoft Entra principal management') 'Entra principal creation rejected'
    Assert-Deployment ((Get-Problems "CREATE`n  ROLE app;") -contains 'user or role management') 'role creation across lines rejected'
    Assert-Deployment ((Get-Problems 'grant select on a to b;') -contains 'permission statement') 'lowercase grant rejected'
    Assert-Deployment ((Get-Problems 'DROP TABLE IF EXISTS a;') -contains 'destructive or database-level statement') 'drop table rejected'
    Assert-Deployment ((Get-Problems 'TRUNCATE a;') -contains 'destructive or database-level statement') 'truncate rejected'
    Assert-Deployment ((Get-Problems 'CREATE SCHEMA app;') -contains 'schema creation; use the public schema') 'schema creation rejected'
    Assert-Deployment ((Get-Problems 'SELECT :''web_identity_name'';') -contains 'psql variable') 'quoted psql variable rejected'
    Assert-Deployment ((Get-Problems 'CREATE TABLE :table_name (id int);') -contains 'psql variable') 'bare psql variable rejected'
    Assert-Deployment ((Get-Problems "\connect app`nCREATE TABLE a (id int);") -contains 'psql meta-command') 'connect meta-command rejected'
    Assert-Deployment ((Get-Problems "SELECT 1 \gset") -contains 'psql meta-command') 'inline meta-command rejected'
    Assert-Deployment ((Get-Problems '$(identity_name)' 'sqlserver') -contains 'sqlcmd variable') 'sqlcmd variable rejected'
    Assert-Deployment ((Get-Problems ":setvar name value`nGO" 'sqlserver') -contains 'sqlcmd command') 'sqlcmd command rejected'
    Assert-Deployment ((Get-Problems "USE master;`nGO" 'sqlserver') -contains 'database switch') 'database switch rejected'
    Assert-Deployment ((Get-Problems "EXEC sp_addrolemember 'db_owner', 'app';" 'sqlserver') -contains 'user or role management') 'role procedure rejected'
    Assert-Deployment ((Get-Problems "CREATE TABLE [dbo].[Course] ([Title] nvarchar(50));`nINSERT INTO [dbo].[Course] VALUES (N'Grant Writing');`nGO" 'sqlserver').Count -eq 0) 'T-SQL schema and seed data allowed'

    Reset-Deployment
    Set-JavaItTargets @{}
    Assert-Deployment ($script:Saved.Count -eq 8) 'eight integration test values saved'
    Assert-Deployment ($script:Saved['AZURE_IT_PG_HOST'] -eq 'pg-fixture.postgres.database.azure.com' -and $script:Saved['AZURE_IT_PG_DATABASE'] -eq 'assets_manager') 'database targets saved'
    Assert-Deployment ($script:Saved['AZURE_IT_BLOB_ENDPOINT'] -eq 'https://stfixture.blob.core.windows.net' -and $script:Saved['AZURE_IT_BLOB_CONTAINER'] -eq 'assets-it') 'Blob test container is not the app container'
    Assert-Deployment ($script:Saved['AZURE_IT_SERVICEBUS_NAMESPACE'] -eq 'sb-fixture.servicebus.windows.net' -and $script:Saved['AZURE_IT_APP_SERVICEBUS_NAMESPACE'] -eq 'sb-fixture.servicebus.windows.net') 'namespace FQDN saved'
    Assert-Deployment ($script:Saved['AZURE_IT_APP_SERVICEBUS_QUEUE'] -eq 'image-processing' -and $script:Saved['AZURE_IT_SERVICEBUS_QUEUE'] -eq 'image-processing-it') 'app queue from source and separate test queue'
    $script:Saved.Clear()
    $script:Approved = $false
    Assert-DeploymentFailure { Set-JavaItTargets @{} } 'declined IT target save'
    $script:Approved = $true
    $script:Interactive = $false
    Assert-DeploymentFailure { Set-JavaItTargets @{} } 'noninteractive IT target save'
    Assert-Deployment ($script:Saved.Count -eq 0) 'declined or noninteractive save changes nothing'
    Reset-Deployment
    $script:Azure.Azd.Remove('AZURE_RESOURCE_GROUP')
    Set-JavaItTargets @{}
    Assert-Deployment ($script:Saved.Count -eq 9 -and $script:Saved['AZURE_RESOURCE_GROUP'] -eq 'rg-tagged') 'discovered resource group saved when azd lacks it'
    Reset-Deployment
    $script:Azure.Queues = @('orders', 'orders-it')
    $script:Azure.Apps[0].env += 'Endpoint=sb://sb-fixture.servicebus.windows.net/;EntityPath=orders'
    Set-JavaItTargets @{}
    Assert-Deployment ($script:Saved['AZURE_IT_APP_SERVICEBUS_QUEUE'] -eq 'orders' -and $script:Saved['AZURE_IT_SERVICEBUS_QUEUE'] -eq 'orders-it') 'app queue from settings'
    Reset-Deployment
    $script:Azure.Queues = @('image-processing')
    Assert-DeploymentFailure { Set-JavaItTargets @{} } 'missing test queue' '-TestQueue'
    Assert-DeploymentFailure { Set-JavaItTargets @{ TestQueue = 'image-processing' } } 'test queue equal to app queue'
    Reset-Deployment
    $script:Azure.Queues = @('a-queue', 'b-queue', 'c-queue')
    Assert-DeploymentFailure { Set-JavaItTargets @{} } 'unreferenced queues' '-AppQueue'
    Set-JavaItTargets @{ AppQueue = 'a-queue'; TestQueue = 'c-queue' }
    Assert-Deployment ($script:Saved['AZURE_IT_APP_SERVICEBUS_QUEUE'] -eq 'a-queue' -and $script:Saved['AZURE_IT_SERVICEBUS_QUEUE'] -eq 'c-queue') 'queue parameters win'
    Reset-Deployment
    $script:Azure.Containers = @('assets')
    Set-JavaItTargets @{}
    Assert-Deployment ($script:Saved['AZURE_IT_BLOB_CONTAINER'] -eq 'assets') 'single container is shared with warning'
    Reset-Deployment
    $script:Azure.Containers = @('assets', 'first-test', 'second-test')
    Assert-DeploymentFailure { Set-JavaItTargets @{} } 'ambiguous test containers' '-BlobContainer'
    Set-JavaItTargets @{ BlobContainer = 'second-test' }
    Assert-Deployment ($script:Saved['AZURE_IT_BLOB_CONTAINER'] -eq 'second-test') 'Blob container parameter wins'
    Reset-Deployment
    $script:Azure.Accounts += @{ name = 'stother'; blob = 'https://stother.blob.core.windows.net/' }
    $script:Azure.Apps[0].env += 'https://stother.blob.core.windows.net/assets'
    Set-JavaItTargets @{}
    Assert-Deployment ($script:Saved['AZURE_IT_BLOB_ENDPOINT'] -eq 'https://stother.blob.core.windows.net') 'storage account referenced by app settings'

    Reset-Deployment
    foreach ($case in @('stale-revision', 'unhealthy', 'worker-ingress', 'http-failure', 'http-redirect', 'redirect-other-host', 'worker-scaled-down', 'degraded')) {
        $script:WebAttempts = 0
        $script:Sleeps.Clear()
        $script:Case = $case
        Assert-DeploymentFailure { Test-JavaDeploymentStatus @{} } $case
        if ($case -eq 'http-failure') { Assert-Deployment ($script:WebAttempts -eq 6 -and $script:Sleeps.Count -eq 5) 'HTTP failures stop after six attempts' }
        if ($case -eq 'http-redirect') { Assert-Deployment ($script:WebAttempts -eq 1 -and $script:Sleeps.Count -eq 0) 'non-transient HTTP status is not retried' }
    }
    foreach ($case in @('success', 'web-scaled-down', 'max-scale', 'custom-port', 'redirect-same-host', 'cold-start')) {
        $script:Case = $case
        $script:WebAttempts = 0
        $script:Sleeps.Clear()
        Test-JavaDeploymentStatus @{} | Out-Null
        $script:Passed++
    }
    Assert-Deployment ($script:WebAttempts -eq 3 -and $script:Sleeps.Count -eq 2) 'web check retries while the app starts'
    $script:Case = 'success'
    Assert-Deployment (-not ($script:Calls -match 'logs show.*--follow')) 'logs are bounded'

    $key = [Security.Cryptography.RSA]::Create(2048)
    $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
        'CN=Workshop test CA', $key, [Security.Cryptography.HashAlgorithmName]::SHA256,
        [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $certificate = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(1))
    $script:CertificateBytes = $certificate.RawData
    $caPath = @(New-JavaDatabaseCertificate)
    Assert-Deployment ($caPath.Count -eq 1 -and (Test-Path -LiteralPath $caPath[0])) 'certificate stdout is one path'
    Assert-Deployment ([regex]::Matches((Get-Content -Raw -LiteralPath $caPath[0]), 'BEGIN CERTIFICATE').Count -eq 2) 'two roots in PEM bundle'
    Remove-Item -LiteralPath (Split-Path $caPath[0]) -Recurse -Force
    $script:Case = 'download-failure'
    Assert-DeploymentFailure { New-JavaDatabaseCertificate } 'CA download failure never returns a path'
    $certificate.Dispose()
    $key.Dispose()

    $executables = @((Join-Path $PSHOME 'pwsh'))
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { $executables += 'powershell.exe' }
    $outside = Join-Path $fixture 'outside'
    $null = New-Item -ItemType Directory -Path $outside
    Push-Location $outside
    try {
        foreach ($wrapper in @('get-java-db-info', 'register-java-db-client-ip', 'initialize-java-db-users', 'initialize-java-db-schema', 'check-java-deployment', 'set-java-it-targets')) {
            $path = Join-Path $root "scripts\$wrapper.ps1"
            $output = & (Join-Path $PSHOME 'pwsh') -NoLogo -NoProfile -File $path -Help 2>&1 | Out-String
            Assert-Deployment ($LASTEXITCODE -eq 0 -and $output -match 'Run from the application root') "wrapper help: $wrapper"
            $arguments = @('-ResourceGroup', 'rg-fixture')
            if ($wrapper -eq 'register-java-db-client-ip') { $arguments += @('-ClientIp', '203.0.113.7') }
            if ($wrapper -eq 'initialize-java-db-schema') { $arguments += @('-SqlPath', 'first.sql') }
            $output = & (Join-Path $PSHOME 'pwsh') -NoLogo -NoProfile -NonInteractive -File $path @arguments 2>&1 | Out-String
            Assert-Deployment ($LASTEXITCODE -eq 1 -and $output -match 'application root containing azure\.yaml') "wrapper forwards options to the module: $wrapper"
        }
    }
    finally { Pop-Location }

    $delegation = Join-Path $fixture 'certificate capture'
    $null = New-Item -ItemType Directory -Path $delegation
    foreach ($name in @('prepare-java-db-root-cert.ps1', 'powershell-bootstrap.ps1')) {
        Copy-Item -LiteralPath (Join-Path $root "scripts\$name") -Destination $delegation
    }
    $encoding = [Text.UTF8Encoding]::new($true)
    [IO.File]::WriteAllText((Join-Path $delegation 'java-deployment.ps1'), @'
function Invoke-JavaDeployment { 'C:\fixture path\roots.pem' }
function Write-JavaDeploymentMessage { param($Status, $Message); [Console]::Error.WriteLine($Message) }
'@, $encoding)
    [IO.File]::WriteAllText((Join-Path $delegation 'capture.ps1'), @'
$global:LASTEXITCODE = 42
$result = @(& (Join-Path $PSScriptRoot 'prepare-java-db-root-cert.ps1'))
if ($LASTEXITCODE -ne 0 -or $result.Count -ne 1 -or $result[0] -cne 'C:\fixture path\roots.pem') { exit 1 }
'@, $encoding)
    foreach ($executable in $executables) {
        & $executable -NoLogo -NoProfile -File (Join-Path $delegation 'capture.ps1')
        Assert-Deployment ($LASTEXITCODE -eq 0) "certificate stdout and success exit across delegation: $executable"
    }
    [IO.File]::WriteAllText((Join-Path $delegation 'java-deployment.ps1'), @'
function Invoke-JavaDeployment { throw 'Fixture download failure' }
function Write-JavaDeploymentMessage { param($Status, $Message); [Console]::Error.WriteLine($Message) }
'@, $encoding)
    [IO.File]::WriteAllText((Join-Path $delegation 'capture.ps1'), @'
$result = @(& (Join-Path $PSScriptRoot 'prepare-java-db-root-cert.ps1'))
if ($LASTEXITCODE -ne 1 -or $result.Count -ne 0) { exit 1 }
exit 0
'@, $encoding)
    foreach ($executable in $executables) {
        & $executable -NoLogo -NoProfile -File (Join-Path $delegation 'capture.ps1')
        Assert-Deployment ($LASTEXITCODE -eq 0) "certificate failure forwards nonzero without stdout: $executable"
    }
}
finally {
    Pop-Location
    $env:PGPASSWORD = $savedPassword
    $env:PGSSLROOTCERT = $savedRoot
    $env:PGSSLMODE = $savedMode
    Remove-Item -LiteralPath $fixture -Recurse -Force
}
Write-Host "PASS: $script:Passed Java deployment helper assertions (mocked tools only)"
