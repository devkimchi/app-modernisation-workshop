. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }
. (Join-Path $PSScriptRoot 'workshop-deployment.ps1')

function Write-JavaDeploymentMessage {
    param([string]$Status, [string]$Message)
    Write-WorkshopDeploymentMessage $Status $Message
}

function Resolve-JavaPostgresServer {
    param($Context)
    $json = Invoke-WorkshopDeploymentTool az @('postgres', 'flexible-server', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--query', '[].{name:name,fqdn:fullyQualifiedDomainName}', '--output', 'json')
    $server = Resolve-WorkshopServer $Context @(ConvertFrom-WorkshopJson $json 'the PostgreSQL server list') 'PostgreSQL server'
    $Context.Server = $server.Name
    $Context.HostName = $server.Fqdn
}

function Resolve-JavaPostgresDatabase {
    param($Context)
    $names = Invoke-WorkshopDeploymentTool az @('postgres', 'flexible-server', 'db', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--server-name', $Context.Server, '--query', '[].name', '--output', 'tsv')
    $Context.Database = Resolve-WorkshopDatabase $Context $names @('postgres', 'azure_maintenance', 'azure_sys', 'template0', 'template1')
}

function Resolve-JavaPostgresAdmin {
    param($Context)
    $json = Invoke-WorkshopDeploymentTool az @('postgres', 'flexible-server', 'microsoft-entra-admin', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--server-name', $Context.Server, '--query',
        '[].{name:principalName,id:objectId,nestedName:properties.principalName,nestedId:properties.objectId}', '--output', 'json')
    $admins = @(foreach ($entry in @(ConvertFrom-WorkshopJson $json 'the Microsoft Entra administrator list')) {
        $name = if ($entry['name']) { $entry['name'] } else { $entry['nestedName'] }
        $id = if ($entry['id']) { $entry['id'] } else { $entry['nestedId'] }
        if ($name -and $id) { [pscustomobject]@{ Name = "$name"; Id = "$id" } }
    })
    $signedIn = Get-WorkshopSignedInUserId
    $match = @($admins | Where-Object { $_.Id -eq $signedIn })
    if ($match.Count -ne 1) {
        $names = if ($admins.Count) { ($admins | ForEach-Object Name) -join ', ' } else { 'none' }
        throw "The signed-in Azure CLI user is not a Microsoft Entra administrator of $($Context.Server) (administrators: $names)."
    }
    Write-WorkshopDeploymentMessage INFO "Administrator: $($match[0].Name) (signed-in Azure CLI user)"
    return $match[0].Name
}

function Resolve-JavaAppIdentity {
    param($Context, [string]$App)
    $details = @(@(Get-WorkshopContainerApps $Context) | Where-Object { $_['name'] -eq $App })[0]
    $map = $details['identities']
    if (($map -isnot [Collections.IDictionary] -or $map.Count -eq 0) -and $details['systemPrincipalId']) {
        $principalId = "$($details['systemPrincipalId'])"
        Write-WorkshopDeploymentMessage INFO "$App identity: $App (system-assigned identity)"
        return [pscustomobject]@{ Id = "system:$App"; Name = $App; ClientId = $null; PrincipalId = $principalId }
    }
    return Resolve-WorkshopAppIdentity $Context $App
}

function Get-JavaDatabaseInfo {
    param($Context)
    $Context.WebApp = Resolve-WorkshopContainerApp $Context web
    $Context.WorkerApp = Resolve-WorkshopContainerApp $Context worker
    $Context.Web = Resolve-JavaAppIdentity $Context $Context.WebApp
    $Context.Worker = Resolve-JavaAppIdentity $Context $Context.WorkerApp
    if ($Context.Web.Id -eq $Context.Worker.Id -or $Context.Web.PrincipalId -eq $Context.Worker.PrincipalId) {
        throw 'The web and worker apps must use different managed identities because their database permissions differ.'
    }
    Resolve-JavaPostgresServer $Context
    Resolve-JavaPostgresDatabase $Context
    $Context.Admin = Resolve-JavaPostgresAdmin $Context
    return $Context
}

function Show-JavaDatabaseInfo {
    param($Context)
    [pscustomobject][ordered]@{
        Server = $Context.Server; Host = $Context.HostName; Database = $Context.Database; Administrator = $Context.Admin
        WebApp = $Context.WebApp; WebIdentity = $Context.Web.Name; WorkerApp = $Context.WorkerApp; WorkerIdentity = $Context.Worker.Name
    } | Format-List | Out-Host
}

function New-JavaDatabaseCertificate {
    $directory = Join-Path ([IO.Path]::GetTempPath()) ('workshop-postgres-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $directory -ErrorAction Stop
    $complete = $false
    try {
        Write-WorkshopDeploymentMessage INFO 'Downloading Azure PostgreSQL root CAs from DigiCert and Microsoft.'
        $pem = foreach ($url in @(
            'https://cacerts.digicert.com/DigiCertGlobalRootG2.crt',
            'https://www.microsoft.com/pkiops/certs/Microsoft%20RSA%20Root%20Certificate%20Authority%202017.crt'
        )) {
            $response = Invoke-WebRequest -Uri $url -TimeoutSec 30 -ErrorAction Stop
            $certificate = [Security.Cryptography.X509Certificates.X509Certificate2]::new([byte[]]$response.Content)
            try {
                $base64 = [Convert]::ToBase64String($certificate.RawData, [Base64FormattingOptions]::InsertLineBreaks)
                "-----BEGIN CERTIFICATE-----`n$base64`n-----END CERTIFICATE-----"
            }
            finally { $certificate.Dispose() }
        }
        $path = Join-Path $directory 'roots.pem'
        Set-Content -LiteralPath $path -Value $pem -Encoding ascii -ErrorAction Stop
        $complete = $true
        return $path
    }
    finally {
        if (-not $complete) { Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction Stop }
    }
}

function Register-JavaDatabaseClientIp {
    param([Collections.IDictionary]$Options)
    $clientIp = "$($Options['ClientIp'])"
    Test-WorkshopClientIp $clientIp
    $context = Get-WorkshopDeploymentContext $Options
    Resolve-JavaPostgresServer $context
    Register-WorkshopFirewallRule $context @('postgres', 'flexible-server', 'firewall-rule') '--server-name' $context.Server $clientIp 'PostgreSQL'
}

function Invoke-JavaDatabaseSql {
    param([string]$Phase, [Collections.IDictionary]$Options)
    Assert-WorkshopAppRoot
    $appSql = @()
    if ($Phase -eq 'schema') { $appSql = @(Resolve-WorkshopAppSql $Options['SqlPath'] postgresql) }
    if (-not $env:PGSSLROOTCERT -or -not (Test-Path -LiteralPath $env:PGSSLROOTCERT -PathType Leaf) -or
        (Get-Item -LiteralPath $env:PGSSLROOTCERT).Length -eq 0) { throw 'Set PGSSLROOTCERT to the prepared CA bundle first.' }
    if (-not (Get-Command psql -ErrorAction SilentlyContinue)) { throw 'Required tool not found: psql' }
    $context = Get-JavaDatabaseInfo (Get-WorkshopDeploymentContext $Options)
    Show-JavaDatabaseInfo $context
    if ($Phase -eq 'users') {
        $database = 'postgres'
        $files = @((Join-Path $PSScriptRoot 'java-db-users.sql'))
        $description = 'create the web/worker principals if missing and grant CONNECT and schema USAGE'
    }
    else {
        $database = $context.Database
        $files = $appSql + @((Join-Path $PSScriptRoot 'java-db-grants.sql'))
        $description = "run $(($appSql | ForEach-Object { Get-WorkshopRelativePath $_ }) -join ', ') and grant the web/worker table permissions"
    }
    $files += Join-Path $PSScriptRoot 'java-db-permissions.sql'
    Confirm-WorkshopDeploymentChange "Connect to $($context.HostName) / $database as $($context.Admin) and ${description}? This changes DB objects and permissions; it is not automatically undone or retried."
    $previousPassword = $env:PGPASSWORD
    $previousSslMode = $env:PGSSLMODE
    try {
        $token = Invoke-WorkshopDeploymentTool az @('account', 'get-access-token', '--subscription', $context.Subscription,
            '--resource-type', 'oss-rdbms', '--query', 'accessToken', '--output', 'tsv')
        if (-not $token -or @($token).Count -ne 1 -or "$token" -match '\s') { throw 'Token acquisition did not return one token.' }
        $env:PGPASSWORD = "$token"
        $env:PGSSLMODE = 'verify-full'
        $verifySchema = if ($Phase -eq 'schema') { 'true' } else { 'false' }
        $arguments = @('--no-psqlrc', '--no-password', '--pset', 'pager=off', '--host', $context.HostName, '--dbname', $database, '--username', $context.Admin,
            '--set', 'ON_ERROR_STOP=on', '--set', "web_identity_name=$($context.Web.Name)",
            '--set', "worker_identity_name=$($context.Worker.Name)", '--set', "web_identity_object_id=$($context.Web.PrincipalId)",
            '--set', "worker_identity_object_id=$($context.Worker.PrincipalId)", '--set', "database_name=$($context.Database)",
            '--set', "verify_schema=$verifySchema")
        foreach ($file in $files) { $arguments += @('--file', $file) }
        & psql @arguments | Out-Host
        if ($LASTEXITCODE -ne 0) { throw 'SQL or permission verification failed; changes may be partially applied. Inspect the database before retrying.' }
    }
    finally {
        $env:PGPASSWORD = $previousPassword
        $env:PGSSLMODE = $previousSslMode
        $token = $null
    }
    Write-WorkshopDeploymentMessage PASS 'SQL and effective permission checks completed. Review the printed roles and grants for unexpected inheritance.'
}

function Test-JavaDeploymentStatus {
    param([Collections.IDictionary]$Options)
    $context = Get-WorkshopDeploymentContext $Options
    $web = Resolve-WorkshopContainerApp $context web
    $worker = Resolve-WorkshopContainerApp $context worker
    $webStatus = Test-WorkshopContainerAppStatus $context $web web
    $workerStatus = Test-WorkshopContainerAppStatus $context $worker worker
    $failed = $webStatus.Failed -or $workerStatus.Failed
    if ($webStatus.Url -and -not (Test-WorkshopWebAvailability $webStatus.Url)) { $failed = $true }
    Write-WorkshopDeploymentMessage MANUAL 'Upload, DB permissions, private Blob access, Service Bus and worker processing require separate approved integration/E2E tests.'
    if ($failed) { throw 'Deployment readiness or HTTP availability checks failed.' }
    Write-WorkshopDeploymentMessage PASS 'Latest revisions, ingress and HTTP availability checks passed; end-to-end functionality is not verified.'
}

function Set-JavaItTargets {
    param([Collections.IDictionary]$Options)
    $context = Get-WorkshopDeploymentContext $Options
    Resolve-JavaPostgresServer $context
    Resolve-JavaPostgresDatabase $context
    $blob = Resolve-WorkshopBlob $context
    $bus = Resolve-WorkshopServiceBus $context
    Save-WorkshopItTargets $context ([ordered]@{
        AZURE_IT_PG_HOST = $context.HostName
        AZURE_IT_PG_DATABASE = $context.Database
        AZURE_IT_BLOB_ENDPOINT = $blob.Endpoint
        AZURE_IT_BLOB_CONTAINER = $blob.Container
        AZURE_IT_SERVICEBUS_NAMESPACE = $bus.Fqdn
        AZURE_IT_SERVICEBUS_QUEUE = $bus.TestQueue
        AZURE_IT_APP_SERVICEBUS_NAMESPACE = $bus.Fqdn
        AZURE_IT_APP_SERVICEBUS_QUEUE = $bus.AppQueue
    })
}

function Invoke-JavaDeployment {
    param([string]$Action, [Collections.IDictionary]$Options = @{}, [object[]]$RemainingArguments = @())
    $ErrorActionPreference = 'Stop'
    if ($Options['Help']) {
        'Run from the application root. Values are discovered from azd and Azure resources; override them with -ResourceGroup, -WebApp, -WorkerApp, -Server, -Database, -SqlPath, -StorageAccount, -BlobContainer, -ServiceBusNamespace, -AppQueue or -TestQueue where the script supports them. Firewall: -ClientIp IPv4. Mutating actions require interactive approval.'
        return
    }
    if ($RemainingArguments.Count -gt 0) { throw 'Unknown arguments.' }
    Invoke-WorkshopDeploymentAction {
        switch ($Action) {
            'certificate' { New-JavaDatabaseCertificate }
            'firewall' { Register-JavaDatabaseClientIp $Options }
            'info' { Show-JavaDatabaseInfo (Get-JavaDatabaseInfo (Get-WorkshopDeploymentContext $Options)) }
            'users' { Invoke-JavaDatabaseSql users $Options }
            'schema' { Invoke-JavaDatabaseSql schema $Options }
            'status' { Test-JavaDeploymentStatus $Options }
            'it-targets' { Set-JavaItTargets $Options }
            default { throw 'Unknown deployment action.' }
        }
    }
}
