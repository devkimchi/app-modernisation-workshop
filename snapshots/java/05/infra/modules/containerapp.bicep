param name string
param location string
param tags object
param environmentId string
param image string
@allowed(['userAssigned', 'systemAssigned'])
param identityMode string
param userAssignedIdentityId string = ''
@description('Empty = no registry configured (systemAssigned stage 1).')
param registryServer string
param enableIngress bool
param targetPort int = 8080
param minReplicas int = 1
param maxReplicas int = 1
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
      ingress: enableIngress ? {
        external: true
        targetPort: targetPort
        transport: 'auto'
        allowInsecure: false
      } : null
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
          probes: enableIngress ? [
            { type: 'Liveness', tcpSocket: { port: targetPort }, initialDelaySeconds: 15, periodSeconds: 30 }
            { type: 'Readiness', tcpSocket: { port: targetPort }, initialDelaySeconds: 5, periodSeconds: 10 }
          ] : []
          env: env
        }
      ]
      scale: { minReplicas: minReplicas, maxReplicas: maxReplicas }
    }
  }
}

output name string = app.name
output fqdn string = enableIngress ? app.properties.configuration.ingress.fqdn : ''
output principalId string = isUser ? '' : app.identity.principalId
