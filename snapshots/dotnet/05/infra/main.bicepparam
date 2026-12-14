using 'main.bicep'

param environmentName = readEnvironmentVariable('AZURE_ENV_NAME', 'contoso')
param location = readEnvironmentVariable('AZURE_LOCATION', 'koreacentral')
param webImageName = readEnvironmentVariable('SERVICE_WEB_IMAGE_NAME', '')
