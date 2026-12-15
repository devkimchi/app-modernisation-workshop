# 005-transform-storage-to-private-blob — Summary

**Result:** AWS S3 storage replaced with a private Azure Blob Storage container. `./mvnw -B clean test` on JDK 25: BUILD SUCCESS, all tests pass (web + worker).

## Changes
- **poms (web, worker):** removed `software.amazon.awssdk:s3` and `aws-sdk.version`; added `spring-cloud-azure-starter-storage-blob` (version from the Spring Cloud Azure 7.5.0 BOM).
- **web:** `AwsS3Config` deleted; `AwsS3Service` → `AzureBlobStorageService` (`@Profile("!dev")`, `BlobServiceClient`; list/upload with content type/open stream/delete incl. thumbnail + metadata). Storage type is now `azure-blob`.
- **worker:** `AwsS3Config` deleted; `S3FileProcessingService` → `BlobFileProcessingService` (download original, upload thumbnail, update metadata). Thumbnail URLs are app-relative (`/storage/view/{key}`).
- **Config:** `aws.accessKey/accessKeyId/secretKey/region/s3.bucket` removed. Added `spring.cloud.azure.storage.blob.account-name` (`AZURE_STORAGE_ACCOUNT_NAME`) and `azure.storage.container-name` (`AZURE_STORAGE_CONTAINER_NAME`). No keys, connection strings or SAS tokens.
- **UI text** (layout/list/upload) and javadoc updated from S3 to Blob.
- **Tests:** replaced S3 tests with `AzureBlobStorageServiceTest` (upload, list/fallback upload time, get existing/missing, delete + thumbnail key rule, thumbnail-delete failure ignored) and `BlobFileProcessingServiceTest` (download, missing blob, thumbnail upload, key extraction, metadata update); other tests updated for `azure-blob`.

## Design decisions
- **Auth:** Microsoft Entra via `DefaultAzureCredential` (managed identity, auto-configured by Spring Cloud Azure; `spring.cloud.azure.credential.client-id` already set).
- **Private container / retrieval:** no anonymous access and no SAS URLs. Images are streamed through the web app (`/storage/view/{key}`), so the existing URL/endpoint behaviour is preserved.
- **Profiles:** the dev/non-dev split is kept. `LocalFileStorageService` / `LocalFileProcessingService` (dev, local files, no DB writes) remain for local development; Blob is the implementation for all non-dev profiles. In dev, no storage account is configured so the Blob client is not created.
- **Least privilege (to document/provision):** web identity: `Storage Blob Data Contributor` (upload/delete/read) on the container; worker identity: `Storage Blob Data Contributor` scoped to the container (read originals, write thumbnails).
- **Not done (out of scope):** no AWS access and no S3 data migration (separate, approval-gated participant procedure). The DB column/model names `s3Key`/`s3Url`/`S3StorageItem`/`S3Controller` were kept to avoid a schema change (schema is managed outside the app); rename in a later task. README/PROMPTS still mention S3 as historical workshop text. The container itself (private, no public access) must be provisioned by infra; no `infra/` folder exists yet.
