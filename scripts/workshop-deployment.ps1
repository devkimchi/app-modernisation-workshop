. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }

# Shared deployment helpers. Values are discovered from azd and Azure resources
# instead of relying on Bicep output names, which change between Modernize runs.

function Write-WorkshopDeploymentMessage {
    param([string]$Status, [string]$Message)
    [Console]::Error.WriteLine("[$Status] $Message")
}

function Invoke-WorkshopDeploymentTool {
    param([string]$Name, [string[]]$Arguments, [switch]$Quiet)
    if ($Quiet) { $output = & $Name @Arguments 2>$null }
    else { $output = & $Name @Arguments }
    if ($LASTEXITCODE -ne 0) { throw "$Name failed (exit code $LASTEXITCODE)." }
    return $output
}

function Test-WorkshopDeploymentInteractive {
    return Test-WorkshopBootstrapInteractive
}

function Confirm-WorkshopDeploymentChange {
    param([string]$Message)
    if (-not (Test-WorkshopDeploymentInteractive)) {
        throw 'Changes require an interactive terminal; CI/noninteractive execution is not allowed.'
    }
    Write-WorkshopDeploymentMessage WARN $Message
    if ((Read-Host 'Type APPLY to continue') -cne 'APPLY') { throw 'Cancelled; no change was requested.' }
}

function Invoke-WorkshopDeploymentAction {
    param([scriptblock]$Body)
    $previousDynamic = $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL
    $previousUpgrade = $env:AZURE_AUTO_UPGRADE_ENABLE
    try {
        $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'no'
        $env:AZURE_AUTO_UPGRADE_ENABLE = 'false'
        & $Body
    }
    finally {
        $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = $previousDynamic
        $env:AZURE_AUTO_UPGRADE_ENABLE = $previousUpgrade
    }
}

function Assert-WorkshopAppRoot {
    if (-not (Test-Path -LiteralPath 'azure.yaml' -PathType Leaf)) {
        throw 'Run this helper from the application root containing azure.yaml.'
    }
}

function Get-WorkshopRelativePath {
    param([string]$Path)
    return [IO.Path]::GetRelativePath((Get-Location).ProviderPath, $Path).Replace('\', '/')
}

function ConvertFrom-WorkshopJson {
    param([object[]]$Text, [string]$Description = 'Azure CLI output')
    $joined = ((@($Text) | ForEach-Object { "$_" }) -join "`n").Trim()
    if (-not $joined) { return $null }
    try { return ConvertFrom-Json -InputObject $joined -AsHashtable -ErrorAction Stop }
    catch { throw "Could not parse $Description as JSON." }
}

function Get-WorkshopLines {
    param([object[]]$Text)
    return @(foreach ($line in @($Text)) {
        $value = "$line".Trim()
        if ($value -and $value -cne 'None') { $value }
    })
}

function Get-WorkshopAzdValue {
    param([string]$Name, [switch]$Optional)
    try { $output = Invoke-WorkshopDeploymentTool azd @('env', 'get-value', $Name) -Quiet:$Optional }
    catch {
        if ($Optional) { return $null }
        throw
    }
    $lines = @(Get-WorkshopLines $output)
    if ($lines.Count -eq 1) { return $lines[0] }
    if ($Optional -and $lines.Count -eq 0) { return $null }
    throw "Missing or multiline azd value: $Name"
}

function Select-WorkshopCandidate {
    param([string]$Kind, [object[]]$Candidates, [string]$Parameter, [string]$Source)
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $items = @(@(foreach ($candidate in @(Get-WorkshopLines $Candidates)) {
        if ($seen.Add($candidate)) { $candidate }
    }) | Sort-Object)
    if ($items.Count -eq 1) { return $items[0] }
    if ($items.Count -eq 0) { throw "No $Kind was found ($Source). Specify it with $Parameter." }
    throw "Multiple $Kind candidates were found ($Source): $($items -join ', '). Specify one with $Parameter."
}

function Get-WorkshopDeploymentContext {
    param([Collections.IDictionary]$Options = @{})
    Assert-WorkshopAppRoot
    $context = @{ Options = $Options; Cache = @{} }
    $context.Subscription = Get-WorkshopAzdValue AZURE_SUBSCRIPTION_ID
    $context.Environment = Get-WorkshopAzdValue AZURE_ENV_NAME
    $null = Invoke-WorkshopDeploymentTool az @('account', 'show', '--subscription', $context.Subscription, '--query', 'id', '--output', 'tsv')
    $context.AzdGroup = Get-WorkshopAzdValue AZURE_RESOURCE_GROUP -Optional
    if ($Options['ResourceGroup']) {
        $context.Group = "$($Options['ResourceGroup'])"
        $source = '-ResourceGroup'
    }
    elseif ($context.AzdGroup) {
        $context.Group = $context.AzdGroup
        $source = 'azd value AZURE_RESOURCE_GROUP'
    }
    else {
        $tag = "azd-env-name=$($context.Environment)"
        $source = "resource group tag $tag"
        $groups = @(Get-WorkshopLines (Invoke-WorkshopDeploymentTool az @('group', 'list', '--subscription', $context.Subscription,
            '--tag', $tag, '--query', '[].name', '--output', 'tsv')))
        if (-not $groups.Count) {
            $source = "resources tagged $tag"
            $groups = @(Invoke-WorkshopDeploymentTool az @('resource', 'list', '--subscription', $context.Subscription,
                '--tag', $tag, '--query', '[].resourceGroup', '--output', 'tsv'))
        }
        $context.Group = Select-WorkshopCandidate 'resource group' $groups '-ResourceGroup' $source
    }
    Write-WorkshopDeploymentMessage INFO "Subscription: $($context.Subscription) / Environment: $($context.Environment) / Resource group: $($context.Group) ($source)"
    return $context
}

function Get-WorkshopContainerApps {
    param($Context)
    if ($null -eq $Context.Cache['Apps']) {
        $json = Invoke-WorkshopDeploymentTool az @('containerapp', 'list', '--subscription', $Context.Subscription,
            '--resource-group', $Context.Group, '--query',
            '[].{name:name,tags:tags,external:properties.configuration.ingress.external,identities:identity.userAssignedIdentities,systemPrincipalId:identity.principalId,registries:properties.configuration.registries[].identity,env:properties.template.containers[].env[].value}',
            '--output', 'json')
        $Context.Cache['Apps'] = @(ConvertFrom-WorkshopJson $json 'the Container App list')
    }
    return $Context.Cache['Apps']
}

function Get-WorkshopReferenceValues {
    param($Context)
    return @(foreach ($app in @(Get-WorkshopContainerApps $Context)) {
        foreach ($value in @($app['env'])) { if ($value -is [string] -and $value) { $value } }
    })
}

function Select-WorkshopReferencedName {
    param([string[]]$Names, [string[]]$Values, [string]$Kind)
    return @(foreach ($name in @($Names)) {
        $escaped = [regex]::Escape($name)
        $pattern = switch ($Kind) {
            'host' { "^$escaped$|(?<![A-Za-z0-9-])$escaped\." }
            'database' { "(^|[/=])$escaped($|[?&;])" }
            'queue' { "^$escaped$|EntityPath=$escaped($|;)" }
            'container' { "^$escaped$|^https?://[^/]+/$escaped(/|$|\?)" }
            default { throw "Unknown reference kind: $Kind" }
        }
        if (@($Values | Where-Object { $_ -match $pattern }).Count) { $name }
    })
}

function Find-WorkshopSourceToken {
    param([string[]]$Tokens)
    $remaining = [Collections.Generic.List[string]]::new()
    foreach ($token in @(Get-WorkshopLines $Tokens)) { $remaining.Add($token) }
    $found = [Collections.Generic.List[string]]::new()
    $extensions = @('.java', '.kt', '.kts', '.groovy', '.properties', '.yml', '.yaml', '.json', '.xml', '.cs',
        '.config', '.cshtml', '.razor', '.js', '.ts', '.py', '.go')
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push((Get-Location).ProviderPath)
    while ($pending.Count -and $remaining.Count) {
        $directory = $pending.Pop()
        try {
            $children = @([IO.Directory]::GetDirectories($directory))
            $files = @([IO.Directory]::GetFiles($directory))
        }
        catch { continue }
        foreach ($child in $children) {
            $name = [IO.Path]::GetFileName($child)
            if ($name -match '^(\..*|infra|scripts|docs|node_modules|target|bin|obj|packages|TestResults|build|out|tests?|testdata)$' -or
                $name -cmatch 'Tests?$' -or ([IO.File]::GetAttributes($child) -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $pending.Push($child)
        }
        foreach ($file in $files) {
            if ($extensions -notcontains [IO.Path]::GetExtension($file).ToLowerInvariant() -or ([IO.FileInfo]::new($file)).Length -gt 2MB) { continue }
            try { $text = [IO.File]::ReadAllText($file) } catch { continue }
            foreach ($token in @($remaining)) {
                if ($text -match "(?<![A-Za-z0-9_.-])$([regex]::Escape($token))(?![A-Za-z0-9_.-])") {
                    $found.Add($token)
                    [void]$remaining.Remove($token)
                }
            }
        }
    }
    return @($found)
}

function Resolve-WorkshopContainerApp {
    param($Context, [string]$Role)
    $option = if ($Role -eq 'web') { 'WebApp' } else { 'WorkerApp' }
    $apps = @(Get-WorkshopContainerApps $Context)
    if ($Context.Options[$option]) {
        $name = "$($Context.Options[$option])"
        if (-not @($apps | Where-Object { $_['name'] -eq $name }).Count) {
            throw "Container App $name was not found in resource group $($Context.Group)."
        }
        $source = "-$option"
    }
    else {
        $external = $Role -eq 'web'
        $found = @($apps | Where-Object { ($_['external'] -eq $true) -eq $external })
        $source = if ($external) { 'external ingress' } else { 'no external ingress' }
        $tagged = @($found | Where-Object { $_['tags'] -is [Collections.IDictionary] -and $_['tags']['azd-service-name'] })
        if ($found.Count -gt 1 -and $tagged.Count) {
            $found = $tagged
            $source += ' and azd-service-name tag'
        }
        $name = Select-WorkshopCandidate "$Role Container App" @($found | ForEach-Object { $_['name'] }) "-$option" $source
    }
    Write-WorkshopDeploymentMessage INFO "$Role app: $name ($source)"
    return $name
}

function Resolve-WorkshopAppIdentity {
    param($Context, [string]$App)
    $details = @(@(Get-WorkshopContainerApps $Context) | Where-Object { $_['name'] -eq $App })[0]
    $map = $details['identities']
    if ($map -isnot [Collections.IDictionary] -or $map.Count -eq 0) {
        throw "$App has no user-assigned managed identity."
    }
    $identities = @(foreach ($id in @($map.Keys)) {
        $json = Invoke-WorkshopDeploymentTool az @('identity', 'show', '--ids', $id, '--query',
            '{name:name,clientId:clientId,principalId:principalId}', '--output', 'json')
        $identity = ConvertFrom-WorkshopJson $json "managed identity $id"
        if ($identity -isnot [Collections.IDictionary] -or -not $identity['name'] -or -not $identity['clientId'] -or -not $identity['principalId']) {
            throw "Could not read managed identity: $id"
        }
        [pscustomobject]@{ Id = $id; Name = "$($identity['name'])"; ClientId = "$($identity['clientId'])"; PrincipalId = "$($identity['principalId'])" }
    })
    $source = 'only user-assigned identity'
    if ($identities.Count -gt 1) {
        $values = @($details['env'] | Where-Object { $_ -is [string] })
        $selected = @($identities | Where-Object { $values -contains $_.ClientId })
        $source = 'client ID in the app environment'
        if ($selected.Count -ne 1) {
            $registries = @($details['registries'] | Where-Object { $_ -is [string] })
            $selected = @($identities | Where-Object { $registries -notcontains $_.Id })
            $source = 'identity not used only for registry pulls'
        }
        if ($selected.Count -ne 1) {
            throw "$App has multiple user-assigned identities ($(($identities | ForEach-Object Name) -join ', ')) and none is uniquely referenced by its environment variables."
        }
        $identities = $selected
    }
    Write-WorkshopDeploymentMessage INFO "$App identity: $($identities[0].Name) ($source)"
    return $identities[0]
}

function Resolve-WorkshopServer {
    param($Context, [object[]]$Servers, [string]$Kind)
    $names = @($Servers | ForEach-Object { "$($_['name'])" })
    if ($Context.Options['Server']) {
        $name = "$($Context.Options['Server'])"
        if ($names -notcontains $name) { throw "$Kind $name was not found in resource group $($Context.Group)." }
        $source = '-Server'
    }
    else {
        $source = "only $Kind in the resource group"
        if ($names.Count -gt 1) {
            $referenced = @(Select-WorkshopReferencedName $names (Get-WorkshopReferenceValues $Context) host)
            if ($referenced.Count) {
                $names = $referenced
                $source = 'referenced by Container App settings'
            }
        }
        $name = Select-WorkshopCandidate $Kind $names '-Server' $source
    }
    $fqdn = "$(@($Servers | Where-Object { $_['name'] -eq $name })[0]['fqdn'])"
    if ($fqdn -notmatch '^[A-Za-z0-9.-]+$') { throw "Invalid $Kind FQDN: $name" }
    Write-WorkshopDeploymentMessage INFO "$Kind`: $name ($source)"
    return [pscustomobject]@{ Name = $name; Fqdn = $fqdn }
}

function Resolve-WorkshopDatabase {
    param($Context, [object[]]$Databases, [string[]]$SystemDatabases)
    $names = @(Get-WorkshopLines $Databases | Where-Object { $SystemDatabases -notcontains $_ })
    if ($Context.Options['Database']) {
        $name = "$($Context.Options['Database'])"
        if ($names -notcontains $name) { throw "Application database $name was not found on the server." }
        $source = '-Database'
    }
    else {
        $source = 'only application database on the server'
        if ($names.Count -gt 1) {
            $referenced = @(Select-WorkshopReferencedName $names (Get-WorkshopReferenceValues $Context) database)
            if ($referenced.Count) {
                $names = $referenced
                $source = 'referenced by Container App settings'
            }
        }
        $name = Select-WorkshopCandidate 'application database' $names '-Database' $source
    }
    Write-WorkshopDeploymentMessage INFO "Database: $name ($source)"
    return $name
}

function Get-WorkshopSignedInUserId {
    $id = @(Get-WorkshopLines (Invoke-WorkshopDeploymentTool az @('ad', 'signed-in-user', 'show', '--query', 'id', '--output', 'tsv')))
    if ($id.Count -ne 1 -or $id[0] -notmatch '^[0-9A-Fa-f-]{36}$') {
        throw 'Could not read the signed-in Azure CLI user. Sign in with az login using a user account.'
    }
    return $id[0]
}

function Resolve-WorkshopServiceBus {
    param($Context)
    $json = Invoke-WorkshopDeploymentTool az @('servicebus', 'namespace', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--query', '[].{name:name,endpoint:serviceBusEndpoint}', '--output', 'json')
    $namespaces = @(ConvertFrom-WorkshopJson $json 'the Service Bus namespace list')
    $names = @($namespaces | ForEach-Object { "$($_['name'])" })
    if ($Context.Options['ServiceBusNamespace']) {
        $name = "$($Context.Options['ServiceBusNamespace'])"
        if ($names -notcontains $name) { throw "Service Bus namespace $name was not found in resource group $($Context.Group)." }
        $source = '-ServiceBusNamespace'
    }
    else {
        $source = 'only namespace in the resource group'
        if ($names.Count -gt 1) {
            $referenced = @(Select-WorkshopReferencedName $names (Get-WorkshopReferenceValues $Context) host)
            if ($referenced.Count) {
                $names = $referenced
                $source = 'referenced by Container App settings'
            }
        }
        $name = Select-WorkshopCandidate 'Service Bus namespace' $names '-ServiceBusNamespace' $source
    }
    $endpoint = "$(@($namespaces | Where-Object { $_['name'] -eq $name })[0]['endpoint'])"
    $uri = $null
    if (-not [Uri]::TryCreate($endpoint, [UriKind]::Absolute, [ref]$uri) -or $uri.Host -notmatch '^[A-Za-z0-9.-]+$') {
        throw "Service Bus namespace $name returned no valid endpoint."
    }
    Write-WorkshopDeploymentMessage INFO "Service Bus namespace: $name ($source)"
    $queues = @(Get-WorkshopLines (Invoke-WorkshopDeploymentTool az @('servicebus', 'queue', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--namespace-name', $name, '--query', '[].name', '--output', 'tsv')))
    if ($Context.Options['AppQueue']) {
        $appQueue = "$($Context.Options['AppQueue'])"
        if ($queues -notcontains $appQueue) { throw "Queue $appQueue was not found in $name." }
        $source = '-AppQueue'
    }
    else {
        $referenced = @(Select-WorkshopReferencedName $queues (Get-WorkshopReferenceValues $Context) queue)
        $source = 'referenced by Container App settings'
        if (-not $referenced.Count) {
            $referenced = @(Find-WorkshopSourceToken $queues)
            $source = 'referenced by application source'
        }
        if (-not $referenced.Count -and $queues.Count -eq 1) {
            $referenced = $queues
            $source = 'only queue in the namespace'
        }
        if (-not $referenced.Count) { $source = 'not referenced by Container App settings or application source' }
        $appQueue = Select-WorkshopCandidate 'application queue' $referenced '-AppQueue' $source
    }
    Write-WorkshopDeploymentMessage INFO "Application queue: $appQueue ($source)"
    if ($Context.Options['TestQueue']) {
        $testQueue = "$($Context.Options['TestQueue'])"
        if ($queues -notcontains $testQueue) { throw "Queue $testQueue was not found in $name." }
        $source = '-TestQueue'
    }
    else {
        $testQueue = Select-WorkshopCandidate 'test-only queue' @($queues | Where-Object { $_ -ne $appQueue }) '-TestQueue' "queues other than $appQueue in $name"
        $source = 'only other queue in the namespace'
    }
    if ($testQueue -eq $appQueue) { throw "The test queue must differ from the application queue ($appQueue)." }
    Write-WorkshopDeploymentMessage INFO "Test queue: $testQueue ($source)"
    return [pscustomobject]@{ Namespace = $name; Fqdn = $uri.Host; AppQueue = $appQueue; TestQueue = $testQueue }
}

function Resolve-WorkshopBlob {
    param($Context)
    $json = Invoke-WorkshopDeploymentTool az @('storage', 'account', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--query', '[].{name:name,blob:primaryEndpoints.blob}', '--output', 'json')
    $accounts = @(ConvertFrom-WorkshopJson $json 'the storage account list')
    $names = @($accounts | ForEach-Object { "$($_['name'])" })
    if ($Context.Options['StorageAccount']) {
        $name = "$($Context.Options['StorageAccount'])"
        if ($names -notcontains $name) { throw "Storage account $name was not found in resource group $($Context.Group)." }
        $source = '-StorageAccount'
    }
    else {
        $source = 'only storage account in the resource group'
        if ($names.Count -gt 1) {
            $referenced = @(Select-WorkshopReferencedName $names (Get-WorkshopReferenceValues $Context) host)
            if ($referenced.Count) {
                $names = $referenced
                $source = 'referenced by Container App settings'
            }
        }
        $name = Select-WorkshopCandidate 'storage account' $names '-StorageAccount' $source
    }
    $endpoint = "$(@($accounts | Where-Object { $_['name'] -eq $name })[0]['blob'])".TrimEnd('/')
    if ($endpoint -notmatch '^https://[A-Za-z0-9.-]+$') { throw "Storage account $name returned no valid Blob endpoint." }
    Write-WorkshopDeploymentMessage INFO "Storage account: $name ($source)"
    $containers = @(Get-WorkshopLines (Invoke-WorkshopDeploymentTool az @('storage', 'container-rm', 'list', '--subscription', $Context.Subscription,
        '--resource-group', $Context.Group, '--storage-account', $name, '--query', '[].name', '--output', 'tsv')))
    $used = @(@(Select-WorkshopReferencedName $containers (Get-WorkshopReferenceValues $Context) container) + @(Find-WorkshopSourceToken $containers))
    if ($Context.Options['BlobContainer']) {
        $container = "$($Context.Options['BlobContainer'])"
        if ($containers -notcontains $container) { throw "Blob container $container was not found in $name." }
        $source = '-BlobContainer'
    }
    else {
        $unused = @($containers | Where-Object { $used -notcontains $_ })
        if ($unused.Count -eq 0 -and $containers.Count -eq 1) {
            $container = $containers[0]
            $source = 'only container in the account'
        }
        else {
            $container = Select-WorkshopCandidate 'test Blob container' $unused '-BlobContainer' 'containers not referenced by the application'
            $source = 'container not referenced by the application'
        }
    }
    if ($used -contains $container) {
        Write-WorkshopDeploymentMessage WARN "Blob tests will share the application container $container. Use unique blob names and clean up test data separately."
    }
    Write-WorkshopDeploymentMessage INFO "Blob container: $container ($source)"
    return [pscustomobject]@{ Account = $name; Endpoint = $endpoint; Container = $container }
}

function Save-WorkshopItTargets {
    param($Context, [Collections.IDictionary]$Values)
    $all = [ordered]@{}
    # Integration test scripts read the resource group from azd, so store the discovered one when azd lacks it.
    if (-not $Context.AzdGroup) { $all['AZURE_RESOURCE_GROUP'] = $Context.Group }
    elseif ($Context.AzdGroup -ne $Context.Group) {
        Write-WorkshopDeploymentMessage WARN "The azd environment keeps AZURE_RESOURCE_GROUP=$($Context.AzdGroup), but these targets come from $($Context.Group)."
    }
    foreach ($entry in $Values.GetEnumerator()) { $all[$entry.Key] = $entry.Value }
    Write-Host 'Integration test targets to save in the azd environment:'
    foreach ($entry in $all.GetEnumerator()) { Write-Host "  $($entry.Key)=$($entry.Value)" }
    Confirm-WorkshopDeploymentChange 'Save these values to the current azd environment with azd env set? Existing values with the same names are replaced.'
    foreach ($entry in $all.GetEnumerator()) {
        $null = Invoke-WorkshopDeploymentTool azd @('env', 'set', $entry.Key, "$($entry.Value)")
    }
    Write-WorkshopDeploymentMessage PASS 'Saved the integration test targets. Review data access, network and cost before running the tests.'
}

function Split-WorkshopSqlText {
    param([string]$Sql)
    # Text keeps strings for placeholder and variable checks; Code also blanks strings.
    $text = [Text.StringBuilder]::new()
    $code = [Text.StringBuilder]::new()
    $state = 0
    $depth = 0
    $i = 0
    while ($i -lt $Sql.Length) {
        $c = $Sql[$i]
        $pair = if ($i + 1 -lt $Sql.Length) { $Sql.Substring($i, 2) } else { "$c" }
        if ($state -eq 0) {
            if ($pair -eq '--') { $state = 1; $i += 2 }
            elseif ($pair -eq '/*') { $state = 2; $depth = 1; $i += 2; [void]$text.Append(' '); [void]$code.Append(' ') }
            elseif ($c -eq "'") { $state = 3; [void]$text.Append($c); [void]$code.Append(' '); $i++ }
            else { [void]$text.Append($c); [void]$code.Append($c); $i++ }
        }
        elseif ($state -eq 1) {
            if ($c -eq "`n") { $state = 0; [void]$text.Append($c); [void]$code.Append($c) }
            $i++
        }
        elseif ($state -eq 2) {
            if ($pair -eq '/*') { $depth++; $i += 2 }
            elseif ($pair -eq '*/') {
                $depth--
                $i += 2
                if ($depth -eq 0) { $state = 0 }
            }
            else {
                if ($c -eq "`n") { [void]$text.Append($c); [void]$code.Append($c) }
                $i++
            }
        }
        elseif ($pair -eq "''") { [void]$text.Append($pair); $i += 2 }
        elseif ($c -eq "'") { $state = 0; [void]$text.Append($c); [void]$code.Append(' '); $i++ }
        else {
            [void]$text.Append($c)
            if ($c -eq "`n") { [void]$code.Append($c) }
            $i++
        }
    }
    return [pscustomobject]@{ Text = $text.ToString(); Code = $code.ToString() }
}

function Get-WorkshopSqlProblems {
    param([string]$Path, [string]$Dialect)
    $raw = [IO.File]::ReadAllText($Path)
    $parts = Split-WorkshopSqlText $raw
    $problems = [Collections.Generic.List[string]]::new()
    if ($parts.Text -cmatch '<(?=[A-Za-z0-9_.-]*[A-Z_-])[A-Za-z][A-Za-z0-9_.-]*>') { $problems.Add("placeholder $($Matches[0])") }
    if ($parts.Code -match '\b(CREATE|ALTER|DROP)\s+(USER|ROLE|LOGIN|GROUP)\b') { $problems.Add('user or role management') }
    if ($parts.Code -match '\b(GRANT|REVOKE|DENY)\b') { $problems.Add('permission statement') }
    if ($parts.Code -match '\bDROP\s+(DATABASE|SCHEMA|TABLE|VIEW|OWNED)\b|\bTRUNCATE\b|\b(CREATE|ALTER)\s+DATABASE\b') {
        $problems.Add('destructive or database-level statement')
    }
    if ($Dialect -eq 'postgresql') {
        if ($parts.Code -match '\bpgaadauth_') { $problems.Add('Microsoft Entra principal management') }
        if ($parts.Code -match '\bCREATE\s+SCHEMA\b') { $problems.Add('schema creation; use the public schema') }
        # psql expands :'name' (split as a string here), :"name" and :name, but not text inside string literals.
        if ($parts.Text -match '(?<![:\w]):''[A-Za-z_]\w*''' -or $parts.Code -match '(?<![:\w]):(?:"[A-Za-z_]\w*"|[A-Za-z_])') {
            $problems.Add('psql variable')
        }
        foreach ($line in ($parts.Code -split "`n")) {
            $rest = $line -creplace '^\s*\\set\s+ON_ERROR_STOP(\s.*)?$', '' -creplace '\\q?echo(\s.*)?$', ''
            if ($rest -match '\\[A-Za-z!?]') {
                $problems.Add('psql meta-command')
                break
            }
        }
    }
    else {
        if ($raw -match '\$\(') { $problems.Add('sqlcmd variable') }
        if ($parts.Code -match '(?m)^\s*(:[A-Za-z]|!!)') { $problems.Add('sqlcmd command') }
        if ($parts.Code -match '(?m)^\s*USE\s') { $problems.Add('database switch') }
        if ($parts.Code -match '\bsp_(addrolemember|droprolemember|addrole|droprole|adduser|grantdbaccess|addlogin|changedbowner)\b') {
            $problems.Add('user or role management')
        }
    }
    return @($problems | Select-Object -Unique)
}

function Resolve-WorkshopAppSql {
    param([string[]]$SqlPath, [string]$Dialect)
    $guidance = 'The workshop scripts create DB users and grant permissions; keep only tables, indexes and seed data. No SQL was run.'
    $requested = @($SqlPath | Where-Object { $_ })
    if ($requested.Count) {
        $files = @(foreach ($path in $requested) {
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "SQL file not found: $path" }
            $file = (Resolve-Path -LiteralPath $path).ProviderPath
            $problems = @(Get-WorkshopSqlProblems $file $Dialect)
            if ($problems.Count) { throw "Review $(Get-WorkshopRelativePath $file) in workshop step 5 ($($problems -join ', ')). $guidance" }
            $file
        })
        $source = '-SqlPath'
    }
    else {
        $infra = Join-Path (Get-Location).ProviderPath 'infra'
        $candidates = @(if (Test-Path -LiteralPath $infra -PathType Container) {
            Get-ChildItem -LiteralPath $infra -Recurse -File | Where-Object { $_.Extension -eq '.sql' } |
                Sort-Object FullName | ForEach-Object { $_.FullName }
        })
        if (-not $candidates.Count) { throw 'No SQL files were found under infra/. Specify the reviewed schema SQL with -SqlPath.' }
        $valid = [Collections.Generic.List[string]]::new()
        foreach ($candidate in $candidates) {
            $problems = @(Get-WorkshopSqlProblems $candidate $Dialect)
            if ($problems.Count) {
                Write-WorkshopDeploymentMessage WARN "Skipped SQL $(Get-WorkshopRelativePath $candidate): $($problems -join ', ')"
            }
            else { $valid.Add($candidate) }
        }
        if (-not $valid.Count) { throw "No SQL file under infra/ contains only tables, indexes and seed data. Review the SQL in workshop step 5. $guidance" }
        if ($valid.Count -gt 1 -and @($valid | Where-Object { [IO.Path]::GetFileName($_) -notmatch '^\d' }).Count) {
            throw "Multiple SQL files were found: $(($valid | ForEach-Object { Get-WorkshopRelativePath $_ }) -join ', '). Specify the execution order with -SqlPath."
        }
        $files = @($valid | Sort-Object { [IO.Path]::GetFileName($_) })
        $source = if ($files.Count -gt 1) { 'numbered SQL files under infra/' } else { 'only runnable SQL file under infra/' }
    }
    Write-WorkshopDeploymentMessage INFO "Schema SQL: $(($files | ForEach-Object { Get-WorkshopRelativePath $_ }) -join ', ') ($source)"
    return $files
}

function Test-WorkshopClientIp {
    param([string]$ClientIp)
    $parsed = $null
    if ($ClientIp -notmatch '^(0|[1-9]\d{0,2})(\.(0|[1-9]\d{0,2})){3}$' -or
        -not [Net.IPAddress]::TryParse($ClientIp, [ref]$parsed) -or
        $ClientIp -in @('0.0.0.0', '255.255.255.255')) {
        throw 'Supply one unambiguous IPv4 address, not an all-Azure or all-internet address.'
    }
}

function Register-WorkshopFirewallRule {
    param($Context, [string[]]$Command, [string]$ServerArgument, [string]$Server, [string]$ClientIp, [string]$Label)
    $name = 'allow-local-' + $ClientIp.Replace('.', '-')
    $arguments = @('--subscription', $Context.Subscription, '--resource-group', $Context.Group, $ServerArgument, $Server)
    $existing = Invoke-WorkshopDeploymentTool az ($Command + @('list') + $arguments +
        @('--query', "[?name=='$name'].[startIpAddress,endIpAddress]", '--output', 'tsv'))
    if ($existing) {
        if ("$existing" -cne "$ClientIp`t$ClientIp") { throw "Rule $name exists with a different range; it will not be overwritten." }
        Write-WorkshopDeploymentMessage PASS "The individual client IP is already allowed: $ClientIp"
        return
    }
    Confirm-WorkshopDeploymentChange "Add $name on $Label $Server for $ClientIp only? Existing rules will be preserved."
    $null = Invoke-WorkshopDeploymentTool az ($Command + @('create') + $arguments +
        @('--name', $name, '--start-ip-address', $ClientIp, '--end-ip-address', $ClientIp, '--output', 'none'))
    Write-WorkshopDeploymentMessage PASS "Registered client IP: $ClientIp"
}

function Test-WorkshopContainerAppStatus {
    param($Context, [string]$App, [string]$Role)
    $arguments = @('--subscription', $Context.Subscription, '--resource-group', $Context.Group, '--name', $App)
    $json = Invoke-WorkshopDeploymentTool az (@('containerapp', 'show') + $arguments + @('--query',
        '{state:properties.provisioningState,latest:properties.latestRevisionName,ready:properties.latestReadyRevisionName,ingress:properties.configuration.ingress}', '--output', 'json'))
    $state = ConvertFrom-WorkshopJson $json "Container App $App"
    if ($state -isnot [Collections.IDictionary] -or -not $state['latest']) { throw "$App has no latest revision." }
    $json = Invoke-WorkshopDeploymentTool az (@('containerapp', 'revision', 'show') + $arguments + @('--revision', $state['latest'],
        '--query', '{active:properties.active,health:properties.healthState,running:properties.runningState}', '--output', 'json'))
    $revision = ConvertFrom-WorkshopJson $json "revision $($state['latest'])"
    if ($revision -isnot [Collections.IDictionary]) { throw "Could not read revision $($state['latest'])." }
    Write-WorkshopDeploymentMessage INFO "$App`: provisioning=$($state['state']) latest=$($state['latest']) ready=$($state['ready']) active=$($revision['active']) health=$($revision['health']) running=$($revision['running'])"
    $failed = $state['state'] -cne 'Succeeded' -or $state['latest'] -cne $state['ready'] -or $revision['active'] -ne $true -or $revision['health'] -cne 'Healthy'
    # A revision at its replica limit reports RunningAtMaxScale; only the web app may be scaled to zero.
    $runningStates = @('Running', 'RunningAtMaxScale')
    if ($Role -eq 'web') { $runningStates += @('ScaledToZero', 'ScaleToZero') }
    if ($runningStates -cnotcontains "$($revision['running'])") { $failed = $true }
    $url = $null
    $ingress = $state['ingress']
    if ($Role -eq 'web') {
        if ($ingress -isnot [Collections.IDictionary] -or $ingress['external'] -ne $true -or -not $ingress['targetPort'] -or
            "$($ingress['fqdn'])" -notmatch '^[A-Za-z0-9.-]+$') {
            Write-WorkshopDeploymentMessage FAIL "$App must have external ingress with a target port and FQDN."
            $failed = $true
        }
        else {
            Write-WorkshopDeploymentMessage INFO "$App ingress: external, target port $($ingress['targetPort'])"
            $url = 'https://' + $ingress['fqdn']
        }
    }
    elseif ($null -ne $ingress) {
        Write-WorkshopDeploymentMessage FAIL "$App ingress must be disabled."
        $failed = $true
    }
    Invoke-WorkshopDeploymentTool az (@('containerapp', 'logs', 'show') + $arguments + @('--type', 'system', '--tail', '20')) | Out-Host
    return [pscustomobject]@{ Failed = [bool]$failed; Url = $url }
}

function Test-WorkshopWebAvailability {
    param([string]$Url, [int]$Attempts = 6, [int]$DelaySeconds = 10)
    Write-WorkshopDeploymentMessage INFO "Checking web HTTP availability: $Url"
    # Match curl --retry: a web app scaled to zero can take longer than one request to start.
    $transientStatuses = @(408, 429, 500, 502, 503, 504)
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        $problem = $null
        try {
            # Follow redirects such as / to /storage, but only accept a final response from the same host.
            $response = Invoke-WebRequest -Uri $Url -TimeoutSec 30 -MaximumRedirection 5 -SkipHttpErrorCheck -ErrorAction Stop
            $final = $null
            if ($response.BaseResponse -and $response.BaseResponse.RequestMessage) { $final = $response.BaseResponse.RequestMessage.RequestUri }
            if ($final -and $final.Host -ne ([Uri]$Url).Host) {
                Write-WorkshopDeploymentMessage FAIL "Web redirected to another host: $($final.Host)"
                return $false
            }
            $status = [int]$response.StatusCode
            if ($status -ge 200 -and $status -lt 300) {
                if ($final -and $final.AbsoluteUri -ne ([Uri]$Url).AbsoluteUri) { Write-WorkshopDeploymentMessage INFO "Followed redirects to $($final.AbsoluteUri)" }
                return $true
            }
            if ($transientStatuses -notcontains $status) {
                Write-WorkshopDeploymentMessage FAIL "Web returned HTTP $status."
                return $false
            }
            $problem = "HTTP $status"
        }
        catch { $problem = $_.Exception.Message }
        if ($attempt -ge $Attempts) {
            Write-WorkshopDeploymentMessage FAIL "Web HTTP check failed after $Attempts attempts: $problem"
            return $false
        }
        Write-WorkshopDeploymentMessage INFO "Web is not ready yet (attempt $attempt/$Attempts): $problem The app may be starting from zero replicas; retrying in $DelaySeconds seconds."
        Start-Sleep -Seconds $DelaySeconds
    }
    return $false
}
