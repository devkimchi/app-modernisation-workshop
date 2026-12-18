# Infra (Bicep) - Azure Container Apps

Files: `main.bicep`, `main.bicepparam`, `resources.bicep`, `modules/*.bicep`, `sql/001-schema.sql`, `azure-it.md`.

Resources provisioned in `rg-<environmentName>`:
- Log Analytics workspace, Azure Container Registry (Basic, admin disabled), Container Apps environment
- Linux Container Apps: `web` (external HTTPS ingress on port 8080, `minReplicas: 0`, `maxReplicas: 3`) and `worker` (ingress disabled, `minReplicas: 1`, `maxReplicas: 1`)
- Azure Database for PostgreSQL Flexible Server (Entra-only auth, TLS 1.2+, `AllowAzureServices` rule for ACA egress; signed-in `deployer()` user is automatically registered as the Entra administrator)
- Azure Service Bus Standard namespace (`disableLocalAuth: true`) with app queue `image-processing` (dead-lettering, max delivery count 5) and session-enabled integration test queue `image-processing-it`
- Private Azure Storage account (`allowBlobPublicAccess: false`, `allowSharedKeyAccess: false`) with app container `images` and test-only container `images-it`

## Managed Identity mode (`managedIdentityType`)

Controlled by `managedIdentityType` in `main.bicepparam` (environment variable `AZURE_MANAGED_IDENTITY_TYPE`):
- `userAssigned` (default): creates separate user-assigned managed identities for `web` and `worker` (`id-web-<token>`, `id-worker-<token>`) and sets `AZURE_CLIENT_ID` and `AZURE_POSTGRESQL_USERNAME`.
- `systemAssigned`: switches both apps to system-assigned managed identities via a two-stage deployment (stage 1 creates apps without ACR registry using a public placeholder image -> assigns `AcrPull`, Service Bus and Blob roles -> stage 2 configures ACR registry with `identity: 'system'`). `AZURE_CLIENT_ID` is omitted and `AZURE_POSTGRESQL_USERNAME` is set to each Container App name.

To switch before provisioning:
```bash
azd env set AZURE_MANAGED_IDENTITY_TYPE systemAssigned
```

If the default PostgreSQL Flexible Server SKU (`Standard_B1ms` / `Burstable`) is unavailable in the selected region, override it before provisioning:
```bash
azd env set AZURE_POSTGRES_SKU_NAME Standard_D2ads_v5
azd env set AZURE_POSTGRES_SKU_TIER GeneralPurpose
```

Least-privilege ARM roles:
- `web`: `AcrPull` (ACR), `Azure Service Bus Data Sender` (`image-processing`), `Storage Blob Data Contributor` (`images`)
- `worker`: `AcrPull` (ACR), `Azure Service Bus Data Receiver` (`image-processing`), `Storage Blob Data Contributor` (`images`)
- Local deployer (`deployer()`): PostgreSQL Entra administrator, `Azure Service Bus Data Sender`/`Receiver` (`image-processing-it`), `Storage Blob Data Contributor` (`images-it`)

## Participant steps (from `java/` app root)

1. `azd auth login` and `azd env new <env-name>` (optionally `azd env set AZURE_MANAGED_IDENTITY_TYPE systemAssigned`).
2. `azd provision`
3. Register local client IP (`../scripts/register-java-db-client-ip.sh` or `.ps1`) and prepare PostgreSQL root CA (`PGSSLROOTCERT=$(../scripts/prepare-java-db-root-cert.sh)`).
4. Verify targets (`../scripts/get-java-db-info.sh`), initialize DB users (`../scripts/initialize-java-db-users.sh`), and initialize schema (`../scripts/initialize-java-db-schema.sh`, which runs `infra/sql/001-schema.sql` and grants least-privilege table permissions).
5. Build locally and deploy: `AZD_CONTAINER_RUNTIME=docker azd package` and `azd deploy`.
6. Check deployment (`../scripts/check-java-deployment.sh`), save integration test targets (`../scripts/set-java-it-targets.sh`), and run `./scripts/run-azure-it.sh`.
