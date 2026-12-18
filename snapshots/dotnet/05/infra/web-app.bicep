// Web Container App. resources.bicep deploys this module twice: stage 1 without a registry entry and with the
// placeholder image, stage 2 with the ACR registry entry after the system-assigned identity has AcrPull.
// Every other setting is shared so both stages describe the same app.

@description('Container App name.')
param name string

param location string
param tags object

@description('Container Apps environment resource ID.')
param environmentId string

@description('Image of the web container.')
param image string

@description('ACR login server pulled with the system-assigned identity. Empty deploys without a registry entry.')
param registryServer string

@description('Ingress target port and app listening port (ASPNETCORE_HTTP_PORTS).')
param containerPort int

@description('Environment variables of the web container ({ name, value } objects). Values contain no secrets.')
param env array

resource app 'Microsoft.App/containerApps@2024-03-01' = {
  name: name
  location: location
  tags: union(tags, { 'azd-service-name': 'web' })
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    managedEnvironmentId: environmentId
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: containerPort
        transport: 'auto'
        allowInsecure: false
      }
      registries: empty(registryServer) ? [] : [
        { server: registryServer, identity: 'system' }
      ]
    }
    template: {
      containers: [
        {
          name: 'web'
          image: image
          resources: { cpu: json('0.5'), memory: '1Gi' }
          probes: [
            { type: 'Liveness', httpGet: { path: '/healthz', port: containerPort }, initialDelaySeconds: 10, periodSeconds: 30 }
            { type: 'Readiness', httpGet: { path: '/healthz', port: containerPort }, initialDelaySeconds: 5, periodSeconds: 10 }
          ]
          env: env
        }
      ]
      // Scale to zero when idle (cold start on the next request). One replica at most because received
      // notifications and duplicate tracking are kept in the memory of the replica that processed them.
      scale: { minReplicas: 0, maxReplicas: 1 }
    }
  }
}

output name string = app.name
output principalId string = app.identity.principalId
output uri string = 'https://${app.properties.configuration.ingress.fqdn}'
