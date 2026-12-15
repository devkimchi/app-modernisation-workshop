targetScope = 'subscription'

@minLength(1)
@maxLength(20)
@description('azd environment name; used for naming and tags.')
param environmentName string

@minLength(1)
param location string

@description('userAssigned (default): separate user-assigned managed identities for web and worker. systemAssigned: system-assigned identities with two-stage registry wiring.')
@allowed(['userAssigned', 'systemAssigned'])
param managedIdentityType string = 'userAssigned'

@description('PostgreSQL Flexible Server SKU name and tier.')
param postgresSkuName string = 'Standard_B1ms'
@allowed(['Burstable', 'GeneralPurpose', 'MemoryOptimized'])
param postgresSkuTier string = 'Burstable'

@description('Container images. azd stores them as SERVICE_WEB_IMAGE_NAME / SERVICE_WORKER_IMAGE_NAME after deploy; empty uses the placeholder image.')
param webImageName string = ''
param workerImageName string = ''

@description('Port the web Spring Boot app listens on and the ingress target port.')
param containerPort int = 8080

param databaseName string = 'assets_manager'
param storageContainerName string = 'images'
@description('Private Blob container used only by the Azure integration tests (scripts/run-azure-it.*). The app has no role on it.')
param testStorageContainerName string = 'images-it'

param queueName string = 'image-processing'
@description('Session-enabled queue used only by the Azure integration tests (scripts/run-azure-it.*). The app has no role on it.')
param testQueueName string = 'image-processing-it'

@description('Max delivery count before a message is dead-lettered.')
param maxDeliveryCount int = 5

var tags = { 'azd-env-name': environmentName }
var rgName = 'rg-${environmentName}'

// The signed-in user who runs azd provision becomes the PostgreSQL Entra admin (for ../scripts/initialize-java-db-*)
// and gets data access to the test-only queue and container (for scripts/run-azure-it.*).
var deployerPrincipal = deployer()
var deployerUpn = deployerPrincipal.?userPrincipalName ?? ''

resource rg 'Microsoft.Resources/resourceGroups@2022-09-01' = {
  name: rgName
  location: location
  tags: tags
}

module resources 'resources.bicep' = {
  name: 'resources'
  scope: rg
  params: {
    environmentName: environmentName
    location: location
    tags: tags
    managedIdentityType: managedIdentityType
    postgresSkuName: postgresSkuName
    postgresSkuTier: postgresSkuTier
    deployerObjectId: deployerPrincipal.objectId
    deployerLogin: empty(deployerUpn) ? deployerPrincipal.objectId : deployerUpn
    webImageName: webImageName
    workerImageName: workerImageName
    containerPort: containerPort
    databaseName: databaseName
    storageContainerName: storageContainerName
    testStorageContainerName: testStorageContainerName
    queueName: queueName
    testQueueName: testQueueName
    maxDeliveryCount: maxDeliveryCount
  }
}

output AZURE_LOCATION string = location
output AZURE_RESOURCE_GROUP string = rg.name
output AZURE_CONTAINER_REGISTRY_ENDPOINT string = resources.outputs.registryEndpoint
output AZURE_CONTAINER_APPS_ENVIRONMENT_ID string = resources.outputs.environmentId
output AZURE_MANAGED_IDENTITY_TYPE string = managedIdentityType
output SERVICE_WEB_NAME string = resources.outputs.webAppName
output SERVICE_WEB_URI string = resources.outputs.webAppUri
output SERVICE_WORKER_NAME string = resources.outputs.workerAppName
output POSTGRESQL_FQDN string = resources.outputs.postgresFqdn
output POSTGRESQL_DATABASE string = databaseName
output SERVICEBUS_FQDN string = resources.outputs.serviceBusFqdn
output BLOB_ENDPOINT string = resources.outputs.blobEndpoint
