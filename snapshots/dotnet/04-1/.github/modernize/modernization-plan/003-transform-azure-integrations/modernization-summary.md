# 003-transform-azure-integrations – Summary

**Status: success** (build OK on .NET 10; `dotnet test ContosoUniversity.sln` → 66/66 pass: 45 existing + 21 new). No Azure resources created, nothing committed.

## Changes
- **Azure SQL**: `appsettings.json` uses `Authentication=Active Directory Default` (managed identity, no secrets); `UseSqlServer` with `EnableRetryOnFailure`; LocalDB removed. Startup `EnsureCreated`/seeding removed; `DbInitializer` moved to the test project (test-only seed, no EnsureCreated). New `db/schema.sql` (idempotent, generated from `SchoolContext`), `db/seed.sql`, `db/grant-managed-identity.sql`, `db/README.md` (run with `sqlcmd -G` by Entra admin).
- **Service Bus** (replaces in-process queue/MSMQ): `ServiceBusNotificationPublisher` (producer), `NotificationConsumer` (BackgroundService, PeekLock, manual settlement, lock renewal, graceful stop/abandon), `NotificationMessageHandler` (duplicate suppression by MessageId, retry via abandon, dead-letter for malformed/exhausted, processing timeout). `ServiceBusClient` uses `DefaultAzureCredential`. In-process transport only in Development when no namespace is configured; non-Development without config fails fast.
- **Blob**: `ITeachingMaterialStore` + `BlobTeachingMaterialStore` (private container, no SAS/public access). Images are proxied via new `Courses/TeachingMaterial/{id}` action; views updated; `/Uploads` static serving removed. Path validation blocks traversal. Local file fallback (`App_Data`) in Development only. DB path format `~/Uploads/TeachingMaterials/<file>` preserved.
- **Data Protection**: keys persisted to private blob with fixed `ApplicationName=ContosoUniversity` when Blob configured.
- Packages: Azure.Identity, Azure.Messaging.ServiceBus, Azure.Storage.Blobs, Azure.Extensions.AspNetCore.DataProtection.Blobs, Microsoft.Data.SqlClient; Microsoft.Bcl.Cryptography pinned to 10.0.16 (NU1903 fix).
- Tests: `AzureIntegrationTests.cs` (handler rules, producer with fake sender, fake blob container, controller proxy, config hygiene/no legacy deps); `WebFactory` seeds in-memory DB itself.

## Notes
- The notification inbox is per-instance (in-memory); multi-instance admin views would need a shared read model.
- Legacy untracked sample `Uploads/TeachingMaterials/course_9101_*.png` was removed from the working tree (untracked, not served anymore); existing images must be uploaded to the blob container manually.
- Consistency sub-agent was not run; checks done by tests and greps.
