# Database provisioning (run outside the app)

The app never runs `EnsureCreated`/seeding. An Entra admin applies the scripts with `sqlcmd` (`-G` = Entra auth):

```
sqlcmd -S <server>.database.windows.net -d ContosoUniversity -G -i db/schema.sql
sqlcmd -S <server>.database.windows.net -d ContosoUniversity -G -i db/seed.sql              # optional sample data
sqlcmd -S <server>.database.windows.net -d ContosoUniversity -G -i db/grant-managed-identity.sql
```

Other Azure settings (all passwordless):
- `ConnectionStrings:DefaultConnection` – `Authentication=Active Directory Default`, handled by `Microsoft.Data.SqlClient.Extensions.Azure` (same version as `Microsoft.Data.SqlClient`; set `AZURE_CLIENT_ID` for a user-assigned identity).
- Service Bus, Blob and Data Protection use `ManagedIdentityCredential` outside Development (`AZURE_CLIENT_ID` selects the user-assigned identity) and developer sign-in in Development (`Infrastructure/AzureCredentialFactory.cs`).
- `ServiceBus:FullyQualifiedNamespace`, `ServiceBus:QueueName` – identity needs *Azure Service Bus Data Sender/Receiver* (queue needs MaxDeliveryCount >= `MaxDeliveryAttempts`, dead-lettering enabled). `ServiceBus:SendTimeoutSeconds` (default 10) bounds each send.
- `BlobStorage:ServiceUri` – identity needs *Storage Blob Data Contributor*; containers `teaching-materials` and `dataprotection` must exist with public access disabled.
- Existing local images under `Uploads/TeachingMaterials` must be uploaded to the `teaching-materials` container (same file names) manually.

## Security and least privilege

No connection strings with secrets, keys, SAS tokens or passwords are stored in code, config or Git (`appsettings.json` uses `Authentication=Active Directory Default`; `AzureIntegrationTests` asserts this). Transport is TLS only: `Encrypt=True;TrustServerCertificate=False` for SQL, HTTPS endpoints for Service Bus and Blob, and HSTS + HTTPS redirection outside Development (behind a TLS-terminating proxy, set `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true`).

Two separate permission layers apply to the app's managed identity:

| Resource | Layer | Grant |
|---|---|---|
| Azure SQL | Database-internal user (T-SQL, `db/grant-managed-identity.sql`) | `db_datareader`, `db_datawriter` only; no DDL, no `db_owner` |
| Service Bus | ARM RBAC on the queue | `Azure Service Bus Data Sender` + `Azure Service Bus Data Receiver` |
| Blob (`teaching-materials`, `dataprotection`) | ARM RBAC scoped to the storage account or containers | `Storage Blob Data Contributor` (Data Protection key blob needs read/write); no account keys or SAS |

ARM roles do not grant SQL access, and SQL users are not ARM roles. The Entra admin configured on the SQL server (the "init admin") is used only to run `db/schema.sql`, `db/seed.sql` and `db/grant-managed-identity.sql`; the app never uses it. Prefer a group or deployment identity as the admin and disable SQL authentication (Entra-only).

## Azure SQL schema/seed procedure (explicit target, auth, backup, stop-on-failure)

Run manually, outside the app and outside azd provisioning. Never run at app startup.

1. **Set the explicit target** (values from `azd env get-values`: `SQL_SERVER_FQDN`, `SQL_DATABASE_NAME`, `APP_IDENTITY_NAME`). Verify them before every run; abort if the server/db are not the intended environment:
   ```
   $S = "<SQL_SERVER_FQDN>"; $D = "<SQL_DATABASE_NAME>"
   ```
2. **Authentication**: Entra only (`-G`), signed in as the Entra admin set in `sqlAdminObjectId` (`az login`; `sqlcmd` uses the Azure CLI/interactive Entra credential). SQL logins/passwords do not exist (Entra-only auth is enforced). Your client IP must be allowed on the server firewall (add temporarily, remove afterwards).
3. **Pre-run backup / restore point**: record the UTC time (`Get-Date -AsUTC`) and confirm point-in-time restore is available (`az sql db show`/portal). For a database that already holds data, additionally export a BACPAC (`az sql db export` with Entra auth to a private storage container) or copy it (`az sql db copy` to `<db>-pre<yyyyMMdd>`). **Restore** on failure: `az sql db restore --dest-name <db>-restored --time <recorded UTC>` (or restore the copy/BACPAC), validate it, then swap names/point the app to it. Do not proceed without a verified restore path.
4. **Execute in order with stop-on-failure** (`-b` aborts on error, `-V 11` treats severity >= 11 as failure, `-I` quoted identifiers):
   ```
   sqlcmd -S $S -d $D -G -b -V 11 -I -i db/schema.sql;                 if ($LASTEXITCODE -ne 0) { throw "schema failed" }
   sqlcmd -S $S -d $D -G -b -V 11 -I -i db/seed.sql;                   if ($LASTEXITCODE -ne 0) { throw "seed failed" }   # optional
   sqlcmd -S $S -d $D -G -b -V 11 -I -i db/grant-managed-identity.sql; if ($LASTEXITCODE -ne 0) { throw "grant failed" }
   ```
   Replace `<app-managed-identity-name>` in `grant-managed-identity.sql` with `APP_IDENTITY_NAME` first.
5. **Stop criteria**: stop immediately and do not run later scripts or deploy the app if any step returns a non-zero exit code, prints an error, the target server/db differs from step 1, or post-checks fail (expected tables exist; `SELECT USER_NAME()`-style check that the identity user has only `db_datareader`/`db_datawriter`). On failure, restore per step 3, fix, and rerun from step 1.
