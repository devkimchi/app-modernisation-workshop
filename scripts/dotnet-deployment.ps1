. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }
. (Join-Path $PSScriptRoot 'workshop-deployment.ps1')

function Write-DotnetDeploymentMessage {
    param([string]$Status, [string]$Message)
    Write-WorkshopDeploymentMessage $Status $Message
}

function Resolve-DotnetSqlServer {
    param($Context)
    $json = Invoke-WorkshopDeploymentTool az @('sql', 'server', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--query', '[].{name:name,fqdn:fullyQualifiedDomainName}', '--output', 'json')
    $server = Resolve-WorkshopServer $Context @(ConvertFrom-WorkshopJson $json 'the Azure SQL server list') 'Azure SQL server'
    $Context.Server = $server.Name
    $Context.HostName = $server.Fqdn
}

function Resolve-DotnetSqlDatabase {
    param($Context)
    $names = Invoke-WorkshopDeploymentTool az @('sql', 'db', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--server', $Context.Server, '--query', '[].name', '--output', 'tsv')
    $Context.Database = Resolve-WorkshopDatabase $Context $names @('master')
}

function Resolve-DotnetSqlAdmin {
    param($Context)
    $json = Invoke-WorkshopDeploymentTool az @('sql', 'server', 'ad-admin', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--server', $Context.Server, '--query', '[].{name:login,id:sid}', '--output', 'json')
    $admins = @(foreach ($entry in @(ConvertFrom-WorkshopJson $json 'the Microsoft Entra administrator list')) {
        if ($entry['name'] -and $entry['id']) { [pscustomobject]@{ Name = "$($entry['name'])"; Id = "$($entry['id'])" } }
    })
    $signedIn = Get-WorkshopSignedInUserId
    $match = @($admins | Where-Object { $_.Id -eq $signedIn })
    if ($match.Count -ne 1) {
        $names = if ($admins.Count) { ($admins | ForEach-Object Name) -join ', ' } else { 'none' }
        throw "The signed-in Azure CLI user is not the Microsoft Entra administrator of $($Context.Server) (administrator: $names)."
    }
    Write-WorkshopDeploymentMessage INFO "Administrator: $($match[0].Name) (signed-in Azure CLI user)"
    return $match[0].Name
}

function Resolve-DotnetWebIdentity {
    param($Context)
    $details = @(@(Get-WorkshopContainerApps $Context) | Where-Object { $_['name'] -eq $Context.WebApp })[0]
    $map = $details['identities']
    if (($map -isnot [Collections.IDictionary] -or $map.Count -eq 0) -and $details['systemPrincipalId']) {
        # Some subscriptions cannot create user-assigned identities, so the web app may use its system-assigned identity.
        $principalId = "$($details['systemPrincipalId'])"
        $clientId = @(Get-WorkshopLines (Invoke-WorkshopDeploymentTool az @('ad', 'sp', 'show', '--id', $principalId, '--query', 'appId', '--output', 'tsv')))
        if ($clientId.Count -ne 1) { throw "Could not read the client ID of the system-assigned identity of $($Context.WebApp)." }
        Write-WorkshopDeploymentMessage INFO "$($Context.WebApp) identity: system-assigned identity named $($Context.WebApp)"
        return [pscustomobject]@{ Id = $null; Name = $Context.WebApp; ClientId = $clientId[0]; PrincipalId = $principalId }
    }
    return Resolve-WorkshopAppIdentity $Context $Context.WebApp
}

function Get-DotnetDatabaseInfo {
    param($Context)
    $Context.WebApp = Resolve-WorkshopContainerApp $Context web
    $Context.Web = Resolve-DotnetWebIdentity $Context
    Resolve-DotnetSqlServer $Context
    Resolve-DotnetSqlDatabase $Context
    $Context.Admin = Resolve-DotnetSqlAdmin $Context
    return $Context
}

function Show-DotnetDatabaseInfo {
    param($Context)
    [pscustomobject][ordered]@{
        Server = $Context.Server; Host = $Context.HostName; Database = $Context.Database; Administrator = $Context.Admin
        WebApp = $Context.WebApp; WebIdentity = $Context.Web.Name; WebIdentityClientId = $Context.Web.ClientId
    } | Format-List | Out-Host
}

function Register-DotnetDatabaseClientIp {
    param([Collections.IDictionary]$Options)
    $clientIp = "$($Options['ClientIp'])"
    Test-WorkshopClientIp $clientIp
    $context = Get-WorkshopDeploymentContext $Options
    Resolve-DotnetSqlServer $context
    Register-WorkshopFirewallRule $context @('sql', 'server', 'firewall-rule') '--server' $context.Server $clientIp 'Azure SQL server'
}

function Get-DotnetSqlcmdCandidates {
    return @(Get-Command sqlcmd -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
}

function Test-DotnetGoSqlcmd {
    param([string]$Path)
    try { $output = & $Path --version 2>&1 | Out-String }
    catch { return $false }
    return $LASTEXITCODE -eq 0 -and $output -match '(?<![\d.])[1-9]\d*\.\d+\.\d+'
}

function Find-DotnetGoSqlcmd {
    # The ODBC sqlcmd can appear first in PATH; only the Go version supports az login credentials.
    foreach ($candidate in @(Get-DotnetSqlcmdCandidates)) {
        if (Test-DotnetGoSqlcmd $candidate) {
            Write-WorkshopDeploymentMessage INFO "sqlcmd: $candidate (Go version)"
            return $candidate
        }
    }
    throw 'The Go version of sqlcmd was not found in PATH. Install it with winget install --id Microsoft.Sqlcmd --exact --source winget, open a new terminal and retry.'
}

function Invoke-DotnetSqlcmd {
    param([string]$Sqlcmd, $Context, [string]$File, [Collections.IDictionary]$Variables = @{})
    $arguments = @('-S', $Context.HostName, '-d', $Context.Database, '--authentication-method', 'ActiveDirectoryDefault', '-b', '-i', $File)
    foreach ($entry in $Variables.GetEnumerator()) { $arguments += @('-v', "$($entry.Key)=$($entry.Value)") }
    Write-WorkshopDeploymentMessage INFO "Running $([IO.Path]::GetFileName($File))"
    & $Sqlcmd @arguments | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "SQL failed in $([IO.Path]::GetFileName($File)); changes may be partially applied. Inspect the database before retrying."
    }
}

function Initialize-DotnetDatabase {
    param([Collections.IDictionary]$Options)
    Assert-WorkshopAppRoot
    $appSql = @(Resolve-WorkshopAppSql $Options['SqlPath'] sqlserver)
    $sqlcmd = Find-DotnetGoSqlcmd
    $context = Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext $Options)
    Show-DotnetDatabaseInfo $context
    if ($context.Web.Name -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$') { throw "Unsupported managed identity name: $($context.Web.Name)" }
    if ($context.Web.ClientId -notmatch '^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$') { throw 'The managed identity returned an invalid client ID.' }
    if ($context.Database -notmatch '^[A-Za-z0-9 ._-]+$') { throw "Unsupported database name: $($context.Database)" }
    $variables = [ordered]@{ identity_name = $context.Web.Name; identity_client_id = $context.Web.ClientId; database_name = $context.Database }
    Confirm-WorkshopDeploymentChange "Connect to $($context.HostName) / $($context.Database) as $($context.Admin), create or verify the database user $($context.Web.Name) for the web app identity, add it to db_datareader and db_datawriter, and run $(($appSql | ForEach-Object { Get-WorkshopRelativePath $_ }) -join ', ')? This changes DB objects and permissions; it is not automatically undone or retried."
    # Keep DefaultAzureCredential on the signed-in Azure CLI user instead of environment credentials.
    $credentialNames = @('AZURE_CLIENT_ID', 'AZURE_CLIENT_SECRET', 'AZURE_TENANT_ID', 'AZURE_CLIENT_CERTIFICATE_PATH',
        'AZURE_CLIENT_CERTIFICATE_PASSWORD', 'AZURE_USERNAME', 'AZURE_PASSWORD', 'AZURE_FEDERATED_TOKEN_FILE')
    $saved = @{}
    foreach ($name in $credentialNames) {
        $saved[$name] = [Environment]::GetEnvironmentVariable($name)
        # PowerShell 7 passes $null to SetEnvironmentVariable as an empty string, so remove the variable instead.
        Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
    }
    try {
        Invoke-DotnetSqlcmd $sqlcmd $context (Join-Path $PSScriptRoot 'dotnet-db-users.sql') $variables
        foreach ($file in $appSql) { Invoke-DotnetSqlcmd $sqlcmd $context $file }
        Invoke-DotnetSqlcmd $sqlcmd $context (Join-Path $PSScriptRoot 'dotnet-db-permissions.sql') $variables
    }
    finally {
        foreach ($name in $credentialNames) {
            if ($null -eq $saved[$name]) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
            else { Set-Item -LiteralPath "Env:$name" -Value $saved[$name] }
        }
    }
    Write-WorkshopDeploymentMessage PASS 'Database initialization and permission checks completed. Review the printed roles and permissions.'
}

function Test-DotnetDeploymentStatus {
    param([Collections.IDictionary]$Options)
    $context = Get-WorkshopDeploymentContext $Options
    $web = Resolve-WorkshopContainerApp $context web
    $status = Test-WorkshopContainerAppStatus $context $web web
    $failed = $status.Failed
    if ($status.Url -and -not (Test-WorkshopWebAvailability $status.Url)) { $failed = $true }
    Write-WorkshopDeploymentMessage MANUAL 'DB permissions, course image upload, private Blob access, Service Bus notifications and Data Protection across revisions require separate approved integration/E2E tests.'
    if ($failed) { throw 'Deployment readiness or HTTP availability checks failed.' }
    Write-WorkshopDeploymentMessage PASS 'Latest revision, ingress and HTTP availability checks passed; end-to-end functionality is not verified.'
}

function Set-DotnetItTargets {
    param([Collections.IDictionary]$Options)
    $context = Get-WorkshopDeploymentContext $Options
    Resolve-DotnetSqlServer $context
    Resolve-DotnetSqlDatabase $context
    $blob = Resolve-WorkshopBlob $context
    $bus = Resolve-WorkshopServiceBus $context
    Save-WorkshopItTargets $context ([ordered]@{
        AZURE_IT_SQL_SERVER = $context.HostName
        AZURE_IT_SQL_DATABASE = $context.Database
        AZURE_IT_BLOB_ENDPOINT = $blob.Endpoint
        AZURE_IT_BLOB_CONTAINER = $blob.Container
        AZURE_IT_SERVICEBUS_NAMESPACE = $bus.Fqdn
        AZURE_IT_SERVICEBUS_QUEUE = $bus.TestQueue
        AZURE_IT_APP_SERVICEBUS_NAMESPACE = $bus.Fqdn
        AZURE_IT_APP_SERVICEBUS_QUEUE = $bus.AppQueue
    })
}

function Invoke-DotnetDeployment {
    param([string]$Action, [Collections.IDictionary]$Options = @{}, [object[]]$RemainingArguments = @())
    $ErrorActionPreference = 'Stop'
    if ($Options['Help']) {
        'Run from the application root. Values are discovered from azd and Azure resources; override them with -ResourceGroup, -WebApp, -Server, -Database, -SqlPath, -StorageAccount, -BlobContainer, -ServiceBusNamespace, -AppQueue or -TestQueue where the script supports them. Firewall: -ClientIp IPv4. Mutating actions require interactive approval.'
        return
    }
    if ($RemainingArguments.Count -gt 0) { throw 'Unknown arguments.' }
    Invoke-WorkshopDeploymentAction {
        switch ($Action) {
            'firewall' { Register-DotnetDatabaseClientIp $Options }
            'info' { Show-DotnetDatabaseInfo (Get-DotnetDatabaseInfo (Get-WorkshopDeploymentContext $Options)) }
            'database' { Initialize-DotnetDatabase $Options }
            'status' { Test-DotnetDeploymentStatus $Options }
            'it-targets' { Set-DotnetItTargets $Options }
            default { throw 'Unknown deployment action.' }
        }
    }
}
