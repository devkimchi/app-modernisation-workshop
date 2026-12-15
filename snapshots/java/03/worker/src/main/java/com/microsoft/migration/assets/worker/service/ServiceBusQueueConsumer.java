package com.microsoft.migration.assets.worker.service;

import com.microsoft.migration.assets.worker.model.ImageProcessingMessage;
import com.azure.messaging.servicebus.ServiceBusClientBuilder;
import com.azure.messaging.servicebus.ServiceBusErrorContext;
import com.azure.messaging.servicebus.ServiceBusProcessorClient;
import com.azure.messaging.servicebus.ServiceBusReceivedMessage;
import com.azure.messaging.servicebus.ServiceBusReceivedMessageContext;
import com.azure.messaging.servicebus.models.DeadLetterOptions;
import com.azure.messaging.servicebus.models.ServiceBusReceiveMode;
import lombok.extern.slf4j.Slf4j;
import org.springframework.context.SmartLifecycle;
import tools.jackson.databind.json.JsonMapper;

import java.util.function.BiConsumer;

/**
 * Receives messages from an Azure Service Bus queue in PEEK_LOCK mode (manual settlement) and
 * dispatches them to a handler. Authentication is delegated to the injected {@link ServiceBusClientBuilder},
 * which uses DefaultAzureCredential (managed identity) via Spring Cloud Azure.
 * On stop, the processor is closed which waits for in-flight handlers to finish (graceful shutdown).
 */
@Slf4j
public class ServiceBusQueueConsumer implements SmartLifecycle {

    private static final JsonMapper MAPPER = JsonMapper.builder().build();

    private final ServiceBusClientBuilder clientBuilder;
    private final String queueName;
    private final int maxConcurrentCalls;
    private final BiConsumer<ImageProcessingMessage, MessageAcknowledgement> handler;
    private volatile ServiceBusProcessorClient processor;

    public ServiceBusQueueConsumer(ServiceBusClientBuilder clientBuilder, String queueName, int maxConcurrentCalls,
                                   BiConsumer<ImageProcessingMessage, MessageAcknowledgement> handler) {
        this.clientBuilder = clientBuilder;
        this.queueName = queueName;
        this.maxConcurrentCalls = maxConcurrentCalls;
        this.handler = handler;
    }

    /** Handles one received message; never throws. */
    void onMessage(ServiceBusReceivedMessageContext context) {
        ServiceBusReceivedMessage received = context.getMessage();
        MessageAcknowledgement ack = new MessageAcknowledgement() {
            @Override
            public void complete() {
                context.complete();
            }

            @Override
            public void abandon() {
                context.abandon();
            }

            @Override
            public void deadLetter(String reason, String description) {
                context.deadLetter(new DeadLetterOptions()
                        .setDeadLetterReason(reason).setDeadLetterErrorDescription(description));
            }
        };
        ImageProcessingMessage message;
        try {
            message = MAPPER.readValue(received.getBody().toBytes(), ImageProcessingMessage.class);
        } catch (Exception e) {
            log.error("Unreadable message {} moved to dead-letter queue", received.getMessageId(), e);
            ack.deadLetter("DeserializationFailed", String.valueOf(e.getMessage()));
            return;
        }
        try {
            handler.accept(message, ack);
        } catch (Exception e) {
            log.error("Unexpected error handling message {}; abandoning for redelivery", received.getMessageId(), e);
            ack.abandon();
        }
    }

    void onError(ServiceBusErrorContext errorContext) {
        log.error("Service Bus error on {} (source: {})", errorContext.getEntityPath(),
                errorContext.getErrorSource(), errorContext.getException());
    }

    @Override
    public synchronized void start() {
        if (processor != null) {
            return;
        }
        processor = clientBuilder.processor()
                .queueName(queueName)
                .receiveMode(ServiceBusReceiveMode.PEEK_LOCK)
                .disableAutoComplete()
                .maxConcurrentCalls(maxConcurrentCalls)
                .processMessage(this::onMessage)
                .processError(this::onError)
                .buildProcessorClient();
        processor.start();
        log.info("Started Service Bus processor for queue {}", queueName);
    }

    @Override
    public synchronized void stop() {
        if (processor != null) {
            processor.close(); // waits for in-flight message handlers to complete
            processor = null;
            log.info("Stopped Service Bus processor for queue {}", queueName);
        }
    }

    @Override
    public boolean isRunning() {
        return processor != null;
    }
}
