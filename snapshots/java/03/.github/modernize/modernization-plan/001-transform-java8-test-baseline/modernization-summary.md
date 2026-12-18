# 001-transform-java8-test-baseline Summary

Final status: success. Build and unit tests pass on JDK 8 (51 tests: web 30, worker 21; 0 failures/skips).

Changes (tests only; no production code modified):
- New web tests: LocalFileStorageServiceTest, AwsS3ServiceTest, BackupMessageProcessorTest, S3ControllerTest.
- New worker tests: StorageUtilTest, AbstractFileProcessingServiceTest, LocalFileProcessingServiceTest; two extra cases in S3FileProcessingServiceTest.
- `worker/src/test/resources/mockito-extensions/org.mockito.plugins.MockMaker` (inline mock maker) to fix a pre-existing failing test.
- Results recorded in `.github/modernize/modernization-plan/baseline-java8-results.md`.

Findings: JDK script path is `../scripts/use-java.sh`; small (<600px) images fail thumbnailing and are dead-lettered (recorded, not fixed).
