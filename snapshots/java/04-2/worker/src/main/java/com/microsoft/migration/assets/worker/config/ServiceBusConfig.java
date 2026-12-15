package com.microsoft.migration.assets.worker.config;

import com.azure.messaging.servicebus.ServiceBusClientBuilder;
import com.microsoft.migration.assets.worker.service.AbstractFileProcessingService;
import com.microsoft.migration.assets.worker.service.ServiceBusQueueConsumer;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Azure Service Bus configuration for the worker. The {@link ServiceBusClientBuilder} is auto-configured by
 * Spring Cloud Azure using DefaultAzureCredential (managed identity); no connection string is used.
 * Required role for the worker: Azure Service Bus Data Receiver.
 * Retry/dead-letter behaviour (max delivery count, DLQ) is configured on the queue itself.
 */
@Configuration
public class ServiceBusConfig {
    public static final String IMAGE_PROCESSING_QUEUE = "image-processing";

    @Bean
    public ServiceBusQueueConsumer imageProcessingConsumer(
            ServiceBusClientBuilder builder,
            AbstractFileProcessingService processor,
            @Value("${worker.servicebus.max-concurrent-calls:1}") int maxConcurrentCalls) {
        return new ServiceBusQueueConsumer(builder, IMAGE_PROCESSING_QUEUE, maxConcurrentCalls, processor::processImage);
    }
}
