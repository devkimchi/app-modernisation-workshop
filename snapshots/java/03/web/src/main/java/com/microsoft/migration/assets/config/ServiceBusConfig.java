package com.microsoft.migration.assets.config;

import com.azure.messaging.servicebus.ServiceBusClientBuilder;
import com.azure.messaging.servicebus.ServiceBusSenderClient;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Azure Service Bus configuration. The {@link ServiceBusClientBuilder} is auto-configured by Spring Cloud Azure
 * using the namespace and DefaultAzureCredential (managed identity); no connection string is used.
 * Required role for the web app: Azure Service Bus Data Sender (plus Data Receiver for the "backup" profile).
 */
@Configuration
public class ServiceBusConfig {
    public static final String IMAGE_PROCESSING_QUEUE = "image-processing";

    @Bean(destroyMethod = "close")
    public ServiceBusSenderClient imageProcessingSender(ServiceBusClientBuilder builder) {
        return builder.sender().queueName(IMAGE_PROCESSING_QUEUE).buildClient();
    }
}
