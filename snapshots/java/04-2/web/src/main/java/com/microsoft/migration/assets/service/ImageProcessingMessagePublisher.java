package com.microsoft.migration.assets.service;

import com.azure.messaging.servicebus.ServiceBusMessage;
import com.azure.messaging.servicebus.ServiceBusSenderClient;
import com.microsoft.migration.assets.model.ImageProcessingMessage;
import org.springframework.stereotype.Component;
import tools.jackson.databind.json.JsonMapper;

/** Publishes image processing requests to the Azure Service Bus "image-processing" queue as JSON. */
@Component
public class ImageProcessingMessagePublisher {

    private static final JsonMapper MAPPER = JsonMapper.builder().build();

    private final ServiceBusSenderClient sender;

    public ImageProcessingMessagePublisher(ServiceBusSenderClient sender) {
        this.sender = sender;
    }

    public void publish(ImageProcessingMessage message) {
        ServiceBusMessage sbMessage = new ServiceBusMessage(MAPPER.writeValueAsBytes(message));
        sbMessage.setContentType("application/json");
        sender.sendMessage(sbMessage);
    }
}
