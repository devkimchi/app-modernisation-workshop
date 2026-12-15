targetScope = 'resourceGroup'

@description('Base name used to derive resource names.')
@minLength(3)
@maxLength(16)
param environmentName string

param location string = resourceGroup().location

@description('userAssigned: separate user-assigned managed identities for web and worker (default). systemAssigned: system-assigned identities.')
@allowed(['userAssigned', 'systemAssigned'])
param identityMode string = 'userAssigned'

@description('Container images. Placeholder default is replaced when the app images are built and pushed to ACR.')
param webImage string = 'mcr.microsoft.com/k8se/quickstart:latest'
param workerImage string = 'mcr.microsoft.com/k8se/quickstart:latest'

@description('Entra principal (user/group/service principal) set as PostgreSQL administrator, used by the workshop scripts to create DB users.')
param postgresEntraAdminObjectId string
param postgresEntraAdminName string
@allowed(['User', 'Group', 'ServicePrincipal'])
param postgresEntraAdminType string = 'User'

param databaseName string = 'assets_manager'
param storageContainerName string = 'images'
param queueName string = 'image-processing'
@description('Max delivery count before a message is dead-lettered.')
param maxDeliveryCount int = 5

var token = toLower(uniqueString(subscription().id, resourceGroup().id, environmentName))
var prefix = toLower(environmentName)
var tags = { 'azd-env-name': environmentName }
var webName = 'ca-${prefix}-web'
var workerName = 'ca-${prefix}-worker'

module monitoring 'modules/monitoring.bicep' = {
  name: 'monitoring'
  params: { name: 'log-${prefix}-${token}', location: location, tags: tags }
}

module registry 'modules/registry.bicep' = {
  name: 'registry'
  params: { name: 'acr${take(replace(prefix, '-', ''), 12)}${take(token, 8)}', location: location, tags: tags }
}

module servicebus 'modules/servicebus.bicep' = {
  name: 'servicebus'
  params: {
    name: 'sb-${prefix}-${token}'
    location: location
    tags: tags
    queueName: queueName
    maxDeliveryCount: maxDeliveryCount
  }
}

module storage 'modules/storage.bicep' = {
  name: 'storage'
  params: {
    name: 'st${take(replace(prefix, '-', ''), 12)}${take(token, 8)}'
    location: location
    tags: tags
    containerName: storageContainerName
  }
}

module postgres 'modules/postgres.bicep' = {
  name: 'postgres'
  params: {
    name: 'psql-${prefix}-${token}'
    location: location
    tags: tags
    databaseName: databaseName
    entraAdminObjectId: postgresEntraAdminObjectId
    entraAdminName: postgresEntraAdminName
    entraAdminType: postgresEntraAdminType
  }
}

module env 'modules/containerapps-env.bicep' = {
  name: 'containerapps-env'
  params: {
    name: 'cae-${prefix}'
    location: location
    tags: tags
    logAnalyticsName: monitoring.outputs.name
  }
}

// ---- User-assigned identities (only in userAssigned mode) ----
module webIdentity 'modules/identity.bicep' = if (identityMode == 'userAssigned') {
  name: 'identity-web'
  params: { name: 'id-${prefix}-web', location: location, tags: tags }
}
module workerIdentity 'modules/identity.bicep' = if (identityMode == 'userAssigned') {
  name: 'identity-worker'
  params: { name: 'id-${prefix}-worker', location: location, tags: tags }
}

var isUser = identityMode == 'userAssigned'
var commonEnv = [
  { name: 'AZURE_STORAGE_ACCOUNT_NAME', value: storage.outputs.name }
  { name: 'AZURE_STORAGE_CONTAINER_NAME', value: storageContainerName }
  { name: 'AZURE_SERVICEBUS_NAMESPACE', value: servicebus.outputs.fqdn }
  { name: 'AZURE_POSTGRESQL_HOST', value: postgres.outputs.fqdn }
  { name: 'AZURE_POSTGRESQL_DATABASE', value: databaseName }
]

// ---- Stage 1 (systemAssigned only): create apps WITHOUT registry so principals exist before AcrPull ----
module webBootstrap 'modules/containerapp.bicep' = if (!isUser) {
  name: 'web-bootstrap'
  params: {
    name: webName
    location: location
    tags: union(tags, { 'azd-service-name': 'web' })
    environmentId: env.outputs.id
    image: 'mcr.microsoft.com/k8se/quickstart:latest'
    identityMode: identityMode
    registryServer: ''
    external: true
    targetPort: 8080
    env: concat(commonEnv, [{ name: 'AZURE_POSTGRESQL_USERNAME', value: webName }])
  }
}
module workerBootstrap 'modules/containerapp.bicep' = if (!isUser) {
  name: 'worker-bootstrap'
  params: {
    name: workerName
    location: location
    tags: union(tags, { 'azd-service-name': 'worker' })
    environmentId: env.outputs.id
    image: 'mcr.microsoft.com/k8se/quickstart:latest'
    identityMode: identityMode
    registryServer: ''
    external: false
    targetPort: 8080
    env: concat(commonEnv, [{ name: 'AZURE_POSTGRESQL_USERNAME', value: workerName }])
  }
}

var webPrincipalId = isUser ? webIdentity!.outputs.principalId : webBootstrap!.outputs.principalId
var workerPrincipalId = isUser ? workerIdentity!.outputs.principalId : workerBootstrap!.outputs.principalId

// ---- ARM roles (least privilege). DB-internal principals/grants are NOT handled here. ----
module roles 'modules/roles.bicep' = {
  name: 'roles'
  params: {
    webPrincipalId: webPrincipalId
    workerPrincipalId: workerPrincipalId
    registryName: registry.outputs.name
    serviceBusName: servicebus.outputs.name
    queueName: queueName
    storageAccountName: storage.outputs.name
    containerName: storageContainerName
  }
}

// ---- Stage 2: final apps with registry configured (after AcrPull) ----
module web 'modules/containerapp.bicep' = {
  name: 'web'
  dependsOn: [roles]
  params: {
    name: webName
    location: location
    tags: union(tags, { 'azd-service-name': 'web' })
    environmentId: env.outputs.id
    image: webImage
    identityMode: identityMode
    userAssignedIdentityId: isUser ? webIdentity!.outputs.id : ''
    registryServer: registry.outputs.loginServer
    external: true
    targetPort: 8080
    env: concat(commonEnv, [
      { name: 'AZURE_POSTGRESQL_USERNAME', value: isUser ? webIdentity!.outputs.name : webName }
    ], isUser ? [{ name: 'AZURE_CLIENT_ID', value: webIdentity!.outputs.clientId }] : [])
  }
}

module worker 'modules/containerapp.bicep' = {
  name: 'worker'
  dependsOn: [roles]
  params: {
    name: workerName
    location: location
    tags: union(tags, { 'azd-service-name': 'worker' })
    environmentId: env.outputs.id
    image: workerImage
    identityMode: identityMode
    userAssignedIdentityId: isUser ? workerIdentity!.outputs.id : ''
    registryServer: registry.outputs.loginServer
    external: false
    targetPort: 8080
    env: concat(commonEnv, [
      { name: 'AZURE_POSTGRESQL_USERNAME', value: isUser ? workerIdentity!.outputs.name : workerName }
    ], isUser ? [{ name: 'AZURE_CLIENT_ID', value: workerIdentity!.outputs.clientId }] : [])
  }
}

output AZURE_CONTAINER_REGISTRY_ENDPOINT string = registry.outputs.loginServer
output AZURE_POSTGRESQL_HOST string = postgres.outputs.fqdn
output AZURE_POSTGRESQL_DATABASE string = databaseName
output AZURE_SERVICEBUS_NAMESPACE string = servicebus.outputs.fqdn
output AZURE_STORAGE_ACCOUNT_NAME string = storage.outputs.name
output WEB_URL string = web.outputs.fqdn
output WEB_APP_NAME string = webName
output WORKER_APP_NAME string = workerName
