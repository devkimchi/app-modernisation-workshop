# Infra (Bicep) – Azure Container Apps

Files: `main.bicep`, `main.parameters.json`, `modules/*.bicep`, `sql/001-schema.sql`.
Resources: Log Analytics, Container Apps environment, web/worker Container Apps (Linux), ACR, PostgreSQL Flexible Server (Entra auth only, TLS required), Service Bus namespace + `image-processing` queue (dead-lettering, max delivery count), private Storage account + `images` container (no public/shared-key access).

## Identity mode
`identityMode` parameter (env `AZURE_IDENTITY_MODE`):
- `userAssigned` (default): separate user-assigned identities for web and worker.
- `systemAssigned`: apps are created first without a registry, AcrPull is granted, then the registry is configured.

ARM roles (least privilege): ACR=AcrPull (both); web=Service Bus Data Sender (queue) + Storage Blob Data Contributor (container); worker=Service Bus Data Receiver (queue) + Storage Blob Data Contributor (container).

## Participant steps
1. Prereqs: `az login`, a resource group. Set `AZURE_ENV_NAME`, `AZURE_LOCATION`, `AZURE_POSTGRES_ADMIN_OBJECT_ID`, `AZURE_POSTGRES_ADMIN_NAME` (your Entra user; no secrets).
2. Deploy: `az deployment group create -g <rg> -f infra/main.bicep -p environmentName=... postgresEntraAdminObjectId=... postgresEntraAdminName=... [identityMode=systemAssigned]`.
3. Build/push web and worker images to the ACR (`AZURE_CONTAINER_REGISTRY_ENDPOINT` output), then redeploy with `webImage`/`workerImage`.
4. Apply schema: run `infra/sql/001-schema.sql` against database `assets_manager` as the Entra admin.
5. Create DB users and grants for the app identities with the workshop scripts (`../scripts/initialize-java-db-users`, `java-db-grants.sql`). These are intentionally not part of Bicep/SQL here. DB user = identity name (`id-<env>-web`/`id-<env>-worker`, or the Container App name in systemAssigned mode).
