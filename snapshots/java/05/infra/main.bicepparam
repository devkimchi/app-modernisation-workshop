using 'main.bicep'

param environmentName = readEnvironmentVariable('AZURE_ENV_NAME', 'assets-manager')
param location = readEnvironmentVariable('AZURE_LOCATION', 'koreacentral')
param managedIdentityType = readEnvironmentVariable('AZURE_MANAGED_IDENTITY_TYPE', 'userAssigned')
param postgresSkuName = readEnvironmentVariable('AZURE_POSTGRES_SKU_NAME', 'Standard_B1ms')
param postgresSkuTier = readEnvironmentVariable('AZURE_POSTGRES_SKU_TIER', 'Burstable')
param webImageName = readEnvironmentVariable('SERVICE_WEB_IMAGE_NAME', '')
param workerImageName = readEnvironmentVariable('SERVICE_WORKER_IMAGE_NAME', '')
