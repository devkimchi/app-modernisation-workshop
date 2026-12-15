# Task 003 – RabbitMQ (AMQP) → Azure Service Bus

## Result
Build (`./mvnw -B clean test`, JDK 25) passes; web 36 tests, worker 26 tests, 0 failures.

## Compatibility evidence
Microsoft Spring Versions Mapping: Spring Boot 4.1.x ↔ Spring Cloud Azure **7.5.0** (release train 2025.1.x, 7.4.0+). `spring-cloud-azure-dependencies:7.5.0` BOM imported in web and worker.

## Changes
- `pom.xml` (web, worker): `spring-boot-starter-amqp` → `spring-cloud-azure-starter-servicebus`; BOM import.
- `RabbitConfig` (both) removed → `ServiceBusConfig` (queue `image-processing`; web provides `ServiceBusSenderClient`, worker provides the consumer bean). `@EnableRabbit` removed.
- Web: new `ImageProcessingMessagePublisher` (JSON message to queue) replaces `RabbitTemplate` in `AwsS3Service` / `LocalFileStorageService`.
- Both: new `ServiceBusQueueConsumer` (SmartLifecycle `ServiceBusProcessorClient`, PEEK_LOCK, auto-complete disabled, configurable concurrency; `stop()` closes processor and waits for in-flight messages = graceful shutdown) and `MessageAcknowledgement` abstraction (complete/abandon/dead-letter).
- Worker `AbstractFileProcessingService.processImage(message, ack)`: success/skip → `complete()`; failure → `abandon()` (redelivery up to the queue's max delivery count, then automatic dead-letter; equivalent to requeue=false→DLX). Processing is idempotent, so duplicate deliveries are safe. Unreadable payloads are dead-lettered immediately.
- Web `BackupMessageProcessor` (profile `backup`): complete; on failure abandon (requeue semantics).
- `application.properties`: RabbitMQ settings replaced by `spring.cloud.azure.servicebus.namespace=${AZURE_SERVICEBUS_NAMESPACE}` and `spring.cloud.azure.credential.client-id=${AZURE_CLIENT_ID:}`; no connection strings/keys (DefaultAzureCredential).
- `scripts/start/stopapp`: RabbitMQ container removed.

## Required roles (assigned in the Bicep task)
- web: Azure Service Bus Data Sender (plus Data Receiver only when `backup` profile is used)
- worker: Azure Service Bus Data Receiver
- Queue `image-processing` must be created with max delivery count and dead-lettering on message expiration/max delivery (queue-level config, Bicep task).

## Tests
Updated for new abstractions (no tests removed/relaxed): worker `AbstractFileProcessingServiceTest`, web service tests, `BackupMessageProcessorTest`. New: `ImageProcessingMessagePublisherTest`, `ServiceBusQueueConsumerTest` (web & worker: dispatch, dead-letter on bad payload, abandon on error). All mocked, no Azure connectivity.

## Notes
No consistency subagent run; README historical text still describes the original RabbitMQ app (untouched).
