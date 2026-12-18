# 005-prepare-azure-infrastructure – Summary

Status: success (Bicep validated only; nothing provisioned, deployed, or committed).

## Files
- `azure.yaml` – azd service `web` (containerapp, remote Docker build).
- `infra/main.bicep` (subscription scope, creates `rg-<env>`), `infra/resources.bicep`, `infra/main.bicepparam`.
- `db/README.md` – added explicit target/auth/backup-restore/stop-on-failure sqlcmd procedure.

## Resources
Linux Container Apps environment + app (external HTTPS ingress, port 8080, `ASPNETCORE_URLS`, forwarded headers), Log Analytics, ACR (admin disabled), user-assigned identity, Azure SQL server (Entra-only, TLS 1.2) + serverless DB `ContosoUniversity`, Service Bus Standard (local auth disabled) + `notifications` queue (maxDeliveryCount 5, dead-lettering), private Storage (no shared key, no public access) with `teaching-materials` and `dataprotection` containers.

## Identity / RBAC (no secrets)
Identity gets AcrPull (ACR), Service Bus Data Sender + Receiver (queue scope), Storage Blob Data Contributor (each container scope). SQL access is T-SQL only (`db_datareader`/`db_datawriter`) via `db/grant-managed-identity.sql`.

## App settings
`ConnectionStrings__DefaultConnection` (Authentication=Active Directory Default), `ServiceBus__FullyQualifiedNamespace/QueueName/MaxDeliveryAttempts`, `BlobStorage__ServiceUri/TeachingMaterialsContainer/DataProtectionContainer`, `AZURE_CLIENT_ID`.

## Validation
`az bicep build` and `az bicep lint` on `infra/main.bicep`, and `build-params` on the bicepparam: no errors/warnings.

## Caveats
- No Dockerfile exists in the repo and none was created (out of scope); azd deploy needs one at `./Dockerfile`. Port 8080 is assumed (.NET container default) since the app sets none; with the placeholder image the app will not match the port until the real image is deployed.
- Required inputs: `SQL_ADMIN_OBJECT_ID`, `SQL_ADMIN_LOGIN` (and optionally `SQL_ADMIN_PRINCIPAL_TYPE`).
- SQL firewall allows only Azure services; add your client IP to run the db scripts.
- Placeholder image used on first provision (`webImageName` empty). No app health probes (app has no health endpoint).
