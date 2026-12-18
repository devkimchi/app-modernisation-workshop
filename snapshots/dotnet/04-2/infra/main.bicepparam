using 'main.bicep'

param environmentName = readEnvironmentVariable('AZURE_ENV_NAME', 'contoso')
param location = readEnvironmentVariable('AZURE_LOCATION', 'koreacentral')
param sqlAdminObjectId = readEnvironmentVariable('SQL_ADMIN_OBJECT_ID', '')
param sqlAdminLogin = readEnvironmentVariable('SQL_ADMIN_LOGIN', '')
param sqlAdminPrincipalType = readEnvironmentVariable('SQL_ADMIN_PRINCIPAL_TYPE', 'Group')
param webImageName = readEnvironmentVariable('SERVICE_WEB_IMAGE_NAME', '')
