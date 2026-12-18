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
// Public placeholder image: Microsoft's official .NET 10 sample on MCR. Stage 1 of the web app always runs it,
// and stage 2 runs it until azd deploy stores SERVICE_WEB_IMAGE_NAME. It listens on ASPNETCORE_HTTP_PORTS and
// serves /healthz, so it passes the same ingress port and probes as the app.
var placeholderImage = 'mcr.microsoft.com/dotnet/samples:aspnetapp-10.0'

// Built-in role definition IDs
var roleAcrPull = '7f951dda-4ed3-4680-a7ca-43fe172d538d'
var roleSbSender = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
var roleSbReceiver = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
var roleBlobContributor = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'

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

// ---------- Web app (same Container App deployed in two stages by web-app.bicep) ----------
// The system-assigned identity exists only after the app is created, so AcrPull cannot be assigned in advance,
// and Container Apps validates a registry entry when it is applied (ACR token exchange returns 401 and the app
// stays InProgress until it times out). Stage 1 creates or updates the app without a registry entry and always
// with the public placeholder image. The role assignments below then use its principal ID. Stage 2 adds the ACR
// registry entry (identity 'system') and the deployed image. See infra/README.md.
var appName = 'ca-web-${token}'
// Role assignment names need values known at deployment start, so they use the app resource ID.
var appResourceId = resourceId('Microsoft.App/containerApps', appName)

// No AZURE_CLIENT_ID: the app and SqlClient (Managed Identity without User Id) use the system-assigned identity.
var webEnv = [
  { name: 'ASPNETCORE_HTTP_PORTS', value: string(containerPort) }
  { name: 'ASPNETCORE_FORWARDEDHEADERS_ENABLED', value: 'true' }
  { name: 'ConnectionStrings__DefaultConnection', value: 'Server=tcp:${sql.properties.fullyQualifiedDomainName},1433;Database=${databaseName};Authentication=Active Directory Managed Identity;Encrypt=True;TrustServerCertificate=False;MultipleActiveResultSets=True;Connection Timeout=30' }
  { name: 'ServiceBus__FullyQualifiedNamespace', value: '${sb.name}.servicebus.windows.net' }
  { name: 'ServiceBus__QueueName', value: queueName }
  { name: 'ServiceBus__MaxDeliveryAttempts', value: string(maxDeliveryAttempts) }
  { name: 'BlobStorage__ServiceUri', value: st.properties.primaryEndpoints.blob }
  { name: 'BlobStorage__TeachingMaterialsContainer', value: teaching.name }
  { name: 'BlobStorage__DataProtectionContainer', value: dp.name }
]

module webIdentity 'web-app.bicep' = {
  name: 'web-app-stage1-identity'
  params: {
    name: appName
    location: location
    tags: tags
    environmentId: cae.id
    image: placeholderImage
    registryServer: ''
    containerPort: containerPort
    env: webEnv
  }
}

// ---------- Roles of the web app's system-assigned identity (least privilege) ----------
resource acrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: acr
  name: guid(acr.id, appResourceId, roleAcrPull)
  properties: {
    principalId: webIdentity.outputs.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleAcrPull)
  }
}

resource sbSender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: queue
  name: guid(queue.id, appResourceId, roleSbSender)
  properties: {
    principalId: webIdentity.outputs.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSbSender)
  }
}

resource sbReceiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: queue
  name: guid(queue.id, appResourceId, roleSbReceiver)
  properties: {
    principalId: webIdentity.outputs.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSbReceiver)
  }
}

resource blobTeaching 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: teaching
  name: guid(teaching.id, appResourceId, roleBlobContributor)
  properties: {
    principalId: webIdentity.outputs.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBlobContributor)
  }
}

resource blobDp 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: dp
  name: guid(dp.id, appResourceId, roleBlobContributor)
  properties: {
    principalId: webIdentity.outputs.principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleBlobContributor)
  }
}

module web 'web-app.bicep' = {
  name: 'web-app-stage2-registry'
  dependsOn: [acrPull, sbSender, sbReceiver, blobTeaching, blobDp]
  params: {
    name: appName
    location: location
    tags: tags
    environmentId: cae.id
    image: empty(webImageName) ? placeholderImage : webImageName
    registryServer: acr.properties.loginServer
    containerPort: containerPort
    env: webEnv
  }
}

output registryEndpoint string = acr.properties.loginServer
output environmentId string = cae.id
output appName string = web.outputs.name
output appUri string = web.outputs.uri
output sqlFqdn string = sql.properties.fullyQualifiedDomainName
output sbFqdn string = '${sb.name}.servicebus.windows.net'
output blobUri string = st.properties.primaryEndpoints.blob
