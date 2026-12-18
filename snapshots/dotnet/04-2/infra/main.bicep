targetScope = 'subscription'

@minLength(1)
@maxLength(20)
@description('azd environment name; used for naming and tags.')
param environmentName string

@minLength(1)
param location string

@description('Object ID of the Entra user/group that administers Azure SQL (runs db/*.sql). No SQL password is used.')
param sqlAdminObjectId string

@description('Display name / UPN of the Entra SQL admin.')
param sqlAdminLogin string

@allowed(['User', 'Group', 'Application'])
param sqlAdminPrincipalType string = 'Group'

@description('Container image. azd supplies it on deploy; the default is a placeholder only (no image is published by this infra).')
param webImageName string = ''

@description('Container port the ASP.NET Core app listens on.')
param containerPort int = 8080

param databaseName string = 'ContosoUniversity'
param queueName string = 'notifications'
param maxDeliveryAttempts int = 5

var tags = { 'azd-env-name': environmentName }
var rgName = 'rg-${environmentName}'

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
    sqlAdminObjectId: sqlAdminObjectId
    sqlAdminLogin: sqlAdminLogin
    sqlAdminPrincipalType: sqlAdminPrincipalType
    webImageName: webImageName
    containerPort: containerPort
    databaseName: databaseName
    queueName: queueName
    maxDeliveryAttempts: maxDeliveryAttempts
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
