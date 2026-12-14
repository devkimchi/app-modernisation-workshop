param environmentName string
param location string
param tags object
param deployerObjectId string
param deployerLogin string
param webImageName string
param containerPort int
param databaseName string
param queueName string
param maxDeliveryAttempts int
param testQueueName string
param testContainerName string

var token = toLower(uniqueString(subscription().id, resourceGroup().id, environmentName))
// First-provision placeholder until azd deploy replaces the image: Microsoft's official .NET 10 sample on MCR.
// It listens on ASPNETCORE_HTTP_PORTS and serves /healthz, so it passes the same ingress port and probes as the app.
var placeholderImage = 'mcr.microsoft.com/dotnet/samples:aspnetapp-10.0'

// Built-in role definition IDs
var roleAcrPull = '7f951dda-4ed3-4680-a7ca-43fe172d538d'
var roleSbSender = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
var roleSbReceiver = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
var roleBlobContributor = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'

resource identity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${token}'
  location: location
  tags: tags
}

resource logs 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${token}'
  location: location
  tags: tags
  properties: { sku: { name: 'PerGB2018' }, retentionInDays: 30 }
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: 'cr${token}'
  location: location
  tags: tags
  sku: { name: 'Basic' }
  properties: { adminUserEnabled: false }
}

resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: acr
  name: guid(acr.id, identity.id, roleAcrPull)
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleAcrPull)
  }
}

// ---------- Azure SQL (Entra-only) ----------
// The Entra admin is the user who runs azd provision; it runs ../scripts/initialize-dotnet-db.ps1 with az login.
resource sql 'Microsoft.Sql/servers@2023-08-01-preview' = {
  name: 'sql-${token}'
  location: location
  tags: tags
  properties: {
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
    administrators: {
      administratorType: 'ActiveDirectory'
      login: deployerLogin
      sid: deployerObjectId
      tenantId: tenant().tenantId
      principalType: 'User'
      azureADOnlyAuthentication: true
    }
  }
}

resource sqlDb 'Microsoft.Sql/servers/databases@2023-08-01-preview' = {
  parent: sql
  name: databaseName
  location: location
  tags: tags
  sku: { name: 'GP_S_Gen5_1', tier: 'GeneralPurpose' }
  properties: {
    autoPauseDelay: 60
    minCapacity: json('0.5')
    requestedBackupStorageRedundancy: 'Local'
  }
}

// "Allow Azure services and resources to access this server" (portal name AllowAllWindowsAzureIps).
// Approved for the workshop because Container Apps consumption egress IPs are not fixed. It admits Azure
// services from any subscription or tenant, not only this environment; Entra-only authentication still applies.
// The participant's client IP is added separately by ../scripts/register-dotnet-db-client-ip.ps1.
resource sqlAzureServices 'Microsoft.Sql/servers/firewallRules@2023-08-01-preview' = {
  parent: sql
  name: 'AllowAllWindowsAzureIps'
  properties: { startIpAddress: '0.0.0.0', endIpAddress: '0.0.0.0' }
}

// ---------- Service Bus ----------
resource sb 'Microsoft.ServiceBus/namespaces@2022-10-01-preview' = {
  name: 'sb-${token}'
  location: location
  tags: tags
  sku: { name: 'Standard', tier: 'Standard' }
  properties: { disableLocalAuth: true, minimumTlsVersion: '1.2' }
}

resource queue 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' = {
  parent: sb
  name: queueName
  properties: {
    maxDeliveryCount: maxDeliveryAttempts
    deadLetteringOnMessageExpiration: true
    lockDuration: 'PT1M'
  }
}

resource sbSender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: queue
  name: guid(queue.id, identity.id, roleSbSender)
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSbSender)
  }
}

resource sbReceiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: queue
  name: guid(queue.id, identity.id, roleSbReceiver)
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSbReceiver)
  }
}

// Test-only queue: sessions let each integration test run receive only its own message.
// The web identity has no role here; only the azd user (local test runner) can send and receive.
resource testQueue 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' = {
  parent: sb
  name: testQueueName
  properties: {
    requiresSession: true
    lockDuration: 'PT1M'
  }
}

resource testQueueSender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: testQueue
  name: guid(testQueue.id, deployerObjectId, roleSbSender)
  properties: {
    principalId: deployerObjectId
    principalType: 'User'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSbSender)
  }
}

resource testQueueReceiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: testQueue
  name: guid(testQueue.id, deployerObjectId, roleSbReceiver)
  properties: {
    principalId: deployerObjectId
    principalType: 'User'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSbReceiver)
  }
}

// ---------- Blob storage (private, no keys) ----------
resource st 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'st${token}'
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    defaultToOAuthAuthentication: true
  }
}

resource blobSvc 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: st
  name: 'default'
}

resource teaching 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobSvc
  name: 'teaching-materials'
  properties: { publicAccess: 'None' }
}

resource dp 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobSvc
  name: 'dataprotection'
  properties: { publicAccess: 'None' }
}

resource blobTeaching 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: teaching
  name: guid(teaching.id, identity.id, roleBlobContributor)
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBlobContributor)
  }
}

resource blobDp 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: dp
  name: guid(dp.id, identity.id, roleBlobContributor)
  properties: {
    principalId: identity.properties.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBlobContributor)
  }
}

// Test-only container, separate from the app and Data Protection containers. Only the azd user has access.
resource testContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobSvc
  name: testContainerName
  properties: { publicAccess: 'None' }
}

resource testContainerContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: testContainer
  name: guid(testContainer.id, deployerObjectId, roleBlobContributor)
  properties: {
    principalId: deployerObjectId
    principalType: 'User'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBlobContributor)
  }
}

// ---------- Container Apps (Linux) ----------
resource cae 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: 'cae-${token}'
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logs.properties.customerId
        sharedKey: logs.listKeys().primarySharedKey
      }
    }
  }
}

resource app 'Microsoft.App/containerApps@2024-03-01' = {
  name: 'ca-web-${token}'
  location: location
  tags: union(tags, { 'azd-service-name': 'web' })
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${identity.id}': {} }
  }
  dependsOn: [acrPull]
  properties: {
    managedEnvironmentId: cae.id
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: containerPort
        transport: 'auto'
        allowInsecure: false
      }
      registries: [
        { server: acr.properties.loginServer, identity: identity.id }
      ]
    }
    template: {
      containers: [
        {
          name: 'web'
          image: empty(webImageName) ? placeholderImage : webImageName
          resources: { cpu: json('0.5'), memory: '1Gi' }
          probes: [
            { type: 'Liveness', httpGet: { path: '/healthz', port: containerPort }, initialDelaySeconds: 10, periodSeconds: 30 }
            { type: 'Readiness', httpGet: { path: '/healthz', port: containerPort }, initialDelaySeconds: 5, periodSeconds: 10 }
          ]
          env: [
            { name: 'ASPNETCORE_HTTP_PORTS', value: string(containerPort) }
            { name: 'ASPNETCORE_FORWARDEDHEADERS_ENABLED', value: 'true' }
            { name: 'AZURE_CLIENT_ID', value: identity.properties.clientId }
            { name: 'ConnectionStrings__DefaultConnection', value: 'Server=tcp:${sql.properties.fullyQualifiedDomainName},1433;Database=${databaseName};Authentication=Active Directory Default;Encrypt=True;TrustServerCertificate=False;MultipleActiveResultSets=True;Connection Timeout=30' }
            { name: 'ServiceBus__FullyQualifiedNamespace', value: '${sb.name}.servicebus.windows.net' }
            { name: 'ServiceBus__QueueName', value: queueName }
            { name: 'ServiceBus__MaxDeliveryAttempts', value: string(maxDeliveryAttempts) }
            { name: 'BlobStorage__ServiceUri', value: st.properties.primaryEndpoints.blob }
            { name: 'BlobStorage__TeachingMaterialsContainer', value: teaching.name }
            { name: 'BlobStorage__DataProtectionContainer', value: dp.name }
          ]
        }
      ]
      // Scale to zero when idle (cold start on the next request). One replica at most because received
      // notifications and duplicate tracking are kept in the memory of the replica that processed them.
      scale: { minReplicas: 0, maxReplicas: 1 }
    }
  }
}

output registryEndpoint string = acr.properties.loginServer
output environmentId string = cae.id
output appName string = app.name
output appUri string = 'https://${app.properties.configuration.ingress.fqdn}'
output sqlFqdn string = sql.properties.fullyQualifiedDomainName
output sbFqdn string = '${sb.name}.servicebus.windows.net'
output blobUri string = st.properties.primaryEndpoints.blob
output identityName string = identity.name
