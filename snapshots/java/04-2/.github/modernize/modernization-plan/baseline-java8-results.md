# Java 8 Baseline Test Results

- Command: `source ../scripts/use-java.sh --jdk 8` then `./mvnw -B clean test` (note: the script lives at `../scripts/`, not `./scripts/`)
- JDK: OpenJDK 1.8.0_512 (Zulu 8.0.512); Maven 3.9.9 (Maven Wrapper); Spring Boot 2.7.18
- Exit code: 0 (BUILD SUCCESS)

| Module | Run | Failures | Errors | Skipped |
|---|---|---|---|---|
| web | 30 | 0 | 0 | 0 |
| worker | 21 | 0 | 0 | 0 |
| **Total** | **51** | 0 | 0 | 0 |

## Test classes
- web: `LocalFileStorageServiceTest` (10), `AwsS3ServiceTest` (5, S3/RabbitMQ/DB mocked; separate migration target), `BackupMessageProcessorTest` (4), `S3ControllerTest` (11, incl. home redirect)
- worker: `StorageUtilTest` (2), `AbstractFileProcessingServiceTest` (8), `LocalFileProcessingServiceTest` (5), `S3FileProcessingServiceTest` (6; 4 pre-existing + 2 new)

## Observed behaviours fixed by the tests
- Local upload stores a file, publishes `ImageProcessingMessage(key, contentType, "local", size)` to `image-processing`, writes no DB metadata; empty/`..` filenames throw IOException.
- S3 path (`!dev`) uploads, publishes message (type `s3`), saves `ImageMetadata`; delete removes object, thumbnail, metadata.
- `BackupMessageProcessor` acks; on failure nacks with requeue=true; only in `backup` profile.
- Worker: landscape 1200x800 -> 600x400, portrait -> 400x600; failures/invalid images -> `basicNack(requeue=false)`; messages of other storage type are acked and skipped; duplicates processed independently.
- Local vs S3 processing: Local copies within directory and touches no DB; S3 updates thumbnailKey/thumbnailUrl of matching metadata.
- **Finding (not fixed):** images smaller than 600px skip scaling, and `ConvolveOp` then throws `ImagingOpException` (decoded 3BYTE_BGR vs INT_RGB target), so such messages are nacked (dead-lettered). Recorded as baseline behaviour in `smallImageSkippingScalingFailsConvolveAndIsNacked`.

## Notes
- Pre-existing `S3FileProcessingServiceTest.downloadOriginalCopiesFileFromS3` failed on JDK 8 (Mockito cannot mock final `ResponseInputStream`); fixed by adding test resource `worker/src/test/resources/mockito-extensions/org.mockito.plugins.MockMaker` (`mock-maker-inline`). No production code changed.
