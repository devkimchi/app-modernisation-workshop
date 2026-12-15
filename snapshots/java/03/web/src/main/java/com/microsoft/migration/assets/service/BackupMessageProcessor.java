package com.microsoft.migration.assets.service;

import com.azure.messaging.servicebus.ServiceBusClientBuilder;
import com.microsoft.migration.assets.model.ImageProcessingMessage;
import lombok.extern.slf4j.Slf4j;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;

import static com.microsoft.migration.assets.config.ServiceBusConfig.IMAGE_PROCESSING_QUEUE;

/**
 * A backup message processor that serves as a monitoring and logging service.
 *
 * Only enabled when the "backup" profile is active. Requires the Azure Service Bus Data Receiver role.
 */
@Slf4j
@Component
@Profile("backup")
public class BackupMessageProcessor {

    /** Logs the message and completes it; if that fails, abandons it so it is redelivered (requeue semantics). */
    public void processBackupMessage(final ImageProcessingMessage message, MessageAcknowledgement ack) {
        try {
            log.info("[BACKUP] Monitoring message: {}", message.getKey());
            log.info("[BACKUP] Content type: {}, Storage: {}, Size: {}",
                    message.getContentType(), message.getStorageType(), message.getSize());

            ack.complete();
            log.info("[BACKUP] Successfully processed message: {}", message.getKey());
        } catch (Exception e) {
            log.error("[BACKUP] Failed to process message: " + message.getKey(), e);
            try {
                ack.abandon();
                log.warn("[BACKUP] Message abandoned for redelivery: {}", message.getKey());
            } catch (Exception ackEx) {
                log.error("[BACKUP] Error handling Service Bus settlement: {}", message.getKey(), ackEx);
            }
        }
    }

    @Bean
    public ServiceBusQueueConsumer backupQueueConsumer(ServiceBusClientBuilder builder) {
        return new ServiceBusQueueConsumer(builder, IMAGE_PROCESSING_QUEUE, 1, this::processBackupMessage);
    }
}
