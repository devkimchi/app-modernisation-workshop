param webPrincipalId string
param workerPrincipalId string
param registryName string
param serviceBusName string
param queueName string
param storageAccountName string
param containerName string

var acrPull = '7f951dda-4ed3-4680-a7ca-43fe172d538d'
var sbSender = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
var sbReceiver = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'
var blobContributor = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = { name: registryName }
resource sb 'Microsoft.ServiceBus/namespaces@2022-10-01-preview' existing = { name: serviceBusName }
resource queue 'Microsoft.ServiceBus/namespaces/queues@2022-10-01-preview' existing = {
  parent: sb
  name: queueName
}
resource sa 'Microsoft.Storage/storageAccounts@2023-05-01' existing = { name: storageAccountName }
resource blob 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' existing = {
  parent: sa
  name: 'default'
}
resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' existing = {
  parent: blob
  name: containerName
}

resource webAcr 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: acr
  name: guid(acr.id, webPrincipalId, acrPull)
  properties: { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPull), principalId: webPrincipalId, principalType: 'ServicePrincipal' }
}
resource workerAcr 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: acr
  name: guid(acr.id, workerPrincipalId, acrPull)
  properties: { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPull), principalId: workerPrincipalId, principalType: 'ServicePrincipal' }
}
resource webSender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: queue
  name: guid(queue.id, webPrincipalId, sbSender)
  properties: { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', sbSender), principalId: webPrincipalId, principalType: 'ServicePrincipal' }
}
resource workerReceiver 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: queue
  name: guid(queue.id, workerPrincipalId, sbReceiver)
  properties: { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', sbReceiver), principalId: workerPrincipalId, principalType: 'ServicePrincipal' }
}
resource webBlob 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: container
  name: guid(container.id, webPrincipalId, blobContributor)
  properties: { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', blobContributor), principalId: webPrincipalId, principalType: 'ServicePrincipal' }
}
resource workerBlob 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: container
  name: guid(container.id, workerPrincipalId, blobContributor)
  properties: { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', blobContributor), principalId: workerPrincipalId, principalType: 'ServicePrincipal' }
}
