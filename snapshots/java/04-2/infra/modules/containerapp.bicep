param name string
param location string
param tags object
param environmentId string
param image string
@allowed(['userAssigned', 'systemAssigned'])
param identityMode string
param userAssignedIdentityId string = ''
@description('Empty = no registry configured (systemAssigned bootstrap stage).')
param registryServer string
param external bool
param targetPort int
param env array

var isUser = identityMode == 'userAssigned'

resource app 'Microsoft.App/containerApps@2024-03-01' = {
  name: name
  location: location
  tags: tags
  identity: isUser ? {
    type: 'UserAssigned'
    userAssignedIdentities: { '${userAssignedIdentityId}': {} }
  } : {
    type: 'SystemAssigned'
  }
  properties: {
    managedEnvironmentId: environmentId
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: external
        targetPort: targetPort
        transport: 'auto'
        allowInsecure: false
      }
      registries: empty(registryServer) ? [] : [
        {
          server: registryServer
          identity: isUser ? userAssignedIdentityId : 'system'
        }
      ]
    }
    template: {
      containers: [
        {
          name: name
          image: image
          resources: { cpu: json('0.5'), memory: '1Gi' }
          env: env
        }
      ]
      scale: { minReplicas: 1, maxReplicas: 3 }
    }
  }
}

output name string = app.name
output fqdn string = app.properties.configuration.ingress.fqdn
output principalId string = isUser ? '' : app.identity.principalId
