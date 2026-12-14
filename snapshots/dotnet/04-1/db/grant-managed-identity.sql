-- Grant the web app's managed identity data access only (no DDL). Run as Entra admin.
-- Replace <app-managed-identity-name> with the App Service / Container App identity name.
CREATE USER [<app-managed-identity-name>] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [<app-managed-identity-name>];
ALTER ROLE db_datawriter ADD MEMBER [<app-managed-identity-name>];
