targetScope = 'resourceGroup'

param environmentName string
param location string
param tags object
@allowed(['userAssigned', 'systemAssigned'])
param managedIdentityType string
param postgresSkuName string
@allowed(['Burstable', 'GeneralPurpose', 'MemoryOptimized'])
param postgresSkuTier string
param deployerObjectId string
param deployerLogin string
param webImageName string
param workerImageName string
param containerPort int
param databaseName string
param storageContainerName string
param testStorageContainerName string
param queueName string
param testQueueName string
param maxDeliveryCount int

var token = toLower(uniqueString(subscription().id, resourceGroup().id, environmentName))
var isUser = managedIdentityType == 'userAssigned'
var placeholderImage = 'mcr.microsoft.com/k8se/quickstart:latest'

var webIdentityName = 'id-web-${token}'
var workerIdentityName = 'id-worker-${token}'
var webName = 'ca-web-${token}'
var workerName = 'ca-worker-${token}'

// Role assignment GUIDs must be computable at deployment start; use deterministic resource IDs as seeds.
var webRoleSeed = isUser
  ? resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', webIdentityName)
  : resourceId('Microsoft.App/containerApps', webName)
var workerRoleSeed = isUser
  ? resourceId('Microsoft.ManagedIdentity/userAssignedIdentities', workerIdentityName)
  : resourceId('Microsoft.App/containerApps', workerName)

module monitoring 'modules/monitoring.bicep' = {
  name: 'monitoring'
  params: { name: 'log-${token}', location: location, tags: tags }
}

module registry 'modules/registry.bicep' = {
  name: 'registry'
  params: { name: 'acr${token}', location: location, tags: tags }
}

module servicebus 'modules/servicebus.bicep' = {
  name: 'servicebus'
  params: {
    name: 'sb-${token}'
    location: location
    tags: tags
    queueName: queueName
    testQueueName: testQueueName
    maxDeliveryCount: maxDeliveryCount
  }
}

module storage 'modules/storage.bicep' = {
  name: 'storage'
  params: {
    name: take('st${token}', 24)
    location: location
    tags: tags
    containerName: storageContainerName
    testContainerName: testStorageContainerName
  }
}

module postgres 'modules/postgres.bicep' = {
  name: 'postgres'
  params: {
    name: 'psql-${token}'
    location: location
    tags: tags
    skuName: postgresSkuName
    skuTier: postgresSkuTier
    databaseName: databaseName
    entraAdminObjectId: deployerObjectId
    entraAdminName: deployerLogin
    entraAdminType: 'User'
  }
}

module env 'modules/containerapps-env.bicep' = {
  name: 'containerapps-env'
  params: {
    name: 'cae-${token}'
    location: location
    tags: tags
    logAnalyticsName: monitoring.outputs.name
  }
}

// ---- User-assigned identities (default mode: userAssigned) ----
module webIdentity 'modules/identity.bicep' = if (isUser) {
  name: 'identity-web'
  params: { name: webIdentityName, location: location, tags: tags }
}

module workerIdentity 'modules/identity.bicep' = if (isUser) {
  name: 'identity-worker'
  params: { name: workerIdentityName, location: location, tags: tags }
}

// Spring Cloud Azure expects the short Service Bus namespace name (without .servicebus.windows.net).
var commonEnv = [
  { name: 'AZURE_STORAGE_ACCOUNT_NAME', value: storage.outputs.name }
  { name: 'AZURE_STORAGE_CONTAINER_NAME', value: storageContainerName }
  { name: 'AZURE_SERVICEBUS_NAMESPACE', value: servicebus.outputs.name }
  { name: 'AZURE_POSTGRESQL_HOST', value: postgres.outputs.fqdn }
  { name: 'AZURE_POSTGRESQL_DATABASE', value: databaseName }
]

var webEnv = concat(
  commonEnv,
  [{ name: 'AZURE_POSTGRESQL_USERNAME', value: isUser ? webIdentity!.outputs.name : webName }],
  isUser ? [{ name: 'AZURE_CLIENT_ID', value: webIdentity!.outputs.clientId }] : []
)

var workerEnv = concat(
  commonEnv,
  [{ name: 'AZURE_POSTGRESQL_USERNAME', value: isUser ? workerIdentity!.outputs.name : workerName }],
  isUser ? [{ name: 'AZURE_CLIENT_ID', value: workerIdentity!.outputs.clientId }] : []
)

// ---- Stage 1 (systemAssigned mode only): create apps without ACR registry so principals exist before AcrPull ----
module webBootstrap 'modules/containerapp.bicep' = if (!isUser) {
  name: 'web-stage1-identity'
  params: {
    name: webName
    location: location
    tags: union(tags, { 'azd-service-name': 'web' })
    environmentId: env.outputs.id
    image: placeholderImage
    identityMode: managedIdentityType
    registryServer: ''
    enableIngress: true
    targetPort: containerPort
    minReplicas: 0
    maxReplicas: 3
    env: webEnv
  }
}

module workerBootstrap 'modules/containerapp.bicep' = if (!isUser) {
  name: 'worker-stage1-identity'
  params: {
    name: workerName
    location: location
    tags: union(tags, { 'azd-service-name': 'worker' })
    environmentId: env.outputs.id
    image: placeholderImage
    identityMode: managedIdentityType
    registryServer: ''
    enableIngress: false
    targetPort: 0
    minReplicas: 1
    maxReplicas: 1
    env: workerEnv
  }
}

var webPrincipalId = isUser ? webIdentity!.outputs.principalId : webBootstrap!.outputs.principalId
var workerPrincipalId = isUser ? workerIdentity!.outputs.principalId : workerBootstrap!.outputs.principalId

// ---- ARM roles (least privilege). DB-internal principals/grants are managed by ../scripts/initialize-java-db-* ----
module roles 'modules/roles.bicep' = {
  name: 'roles'
  params: {
    webPrincipalId: webPrincipalId
    workerPrincipalId: workerPrincipalId
    webRoleSeed: webRoleSeed
    workerRoleSeed: workerRoleSeed
    deployerObjectId: deployerObjectId
    registryName: registry.outputs.name
    serviceBusName: servicebus.outputs.name
    queueName: queueName
    testQueueName: testQueueName
    storageAccountName: storage.outputs.name
    containerName: storageContainerName
    testContainerName: testStorageContainerName
  }
}

// ---- Stage 2 (or single stage in userAssigned mode): apps with ACR registry configured after AcrPull ----
module web 'modules/containerapp.bicep' = {
  name: 'web-stage2-registry'
  dependsOn: [roles]
  params: {
    name: webName
    location: location
    tags: union(tags, { 'azd-service-name': 'web' })
    environmentId: env.outputs.id
    image: empty(webImageName) ? placeholderImage : webImageName
    identityMode: managedIdentityType
    userAssignedIdentityId: isUser ? webIdentity!.outputs.id : ''
    registryServer: registry.outputs.loginServer
    enableIngress: true
    targetPort: containerPort
    minReplicas: 0
    maxReplicas: 3
    env: webEnv
  }
}

module worker 'modules/containerapp.bicep' = {
  name: 'worker-stage2-registry'
  dependsOn: [roles]
  params: {
    name: workerName
    location: location
    tags: union(tags, { 'azd-service-name': 'worker' })
    environmentId: env.outputs.id
    image: empty(workerImageName) ? placeholderImage : workerImageName
    identityMode: managedIdentityType
    userAssignedIdentityId: isUser ? workerIdentity!.outputs.id : ''
    registryServer: registry.outputs.loginServer
    enableIngress: false
    targetPort: 0
    minReplicas: 1
    maxReplicas: 1
    env: workerEnv
  }
}

output registryEndpoint string = registry.outputs.loginServer
output environmentId string = env.outputs.id
output webAppName string = web.outputs.name
output webAppUri string = 'https://${web.outputs.fqdn}'
output workerAppName string = worker.outputs.name
output postgresFqdn string = postgres.outputs.fqdn
output serviceBusFqdn string = servicebus.outputs.fqdn
output blobEndpoint string = storage.outputs.blobEndpoint
