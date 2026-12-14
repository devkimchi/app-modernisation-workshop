targetScope = 'subscription'

@minLength(1)
@maxLength(20)
@description('azd environment name; used for naming and tags.')
param environmentName string

@minLength(1)
param location string

@description('Container image. azd stores it as SERVICE_WEB_IMAGE_NAME after deploy; empty means the placeholder image (see resources.bicep).')
param webImageName string = ''

@description('Port the ASP.NET Core app listens on (ASPNETCORE_HTTP_PORTS) and the ingress target port.')
param containerPort int = 8080

param databaseName string = 'ContosoUniversity'
param queueName string = 'notifications'
param maxDeliveryAttempts int = 5

@description('Session-enabled queue used only by the Azure integration tests (scripts/run-azure-it.ps1). The web app has no role on it.')
param testQueueName string = 'notifications-it'

@description('Private Blob container used only by the Azure integration tests. The app never references it.')
param testContainerName string = 'azure-it'

var tags = { 'azd-env-name': environmentName }
var rgName = 'rg-${environmentName}'

// The signed-in user who runs azd provision becomes the Azure SQL Entra admin (DB initialization)
// and gets data access to the test-only queue and container (integration tests). No azd values are needed.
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
    deployerObjectId: deployerPrincipal.objectId
    deployerLogin: empty(deployerUpn) ? deployerPrincipal.objectId : deployerUpn
    webImageName: webImageName
    containerPort: containerPort
    databaseName: databaseName
    queueName: queueName
    maxDeliveryAttempts: maxDeliveryAttempts
    testQueueName: testQueueName
    testContainerName: testContainerName
  }
}

output AZURE_LOCATION string = location
output AZURE_RESOURCE_GROUP string = rg.name
output AZURE_CONTAINER_REGISTRY_ENDPOINT string = resources.outputs.registryEndpoint
output AZURE_CONTAINER_APPS_ENVIRONMENT_ID string = resources.outputs.environmentId
output SERVICE_WEB_NAME string = resources.outputs.appName
output SERVICE_WEB_URI string = resources.outputs.appUri
output SQL_SERVER_FQDN string = resources.outputs.sqlFqdn
output SQL_DATABASE_NAME string = databaseName
output APP_IDENTITY_NAME string = resources.outputs.identityName
output SERVICEBUS_FULLY_QUALIFIED_NAMESPACE string = resources.outputs.sbFqdn
output BLOB_SERVICE_URI string = resources.outputs.blobUri
