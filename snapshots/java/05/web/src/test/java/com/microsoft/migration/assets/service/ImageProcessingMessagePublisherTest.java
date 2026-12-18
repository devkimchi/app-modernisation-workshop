package com.microsoft.migration.assets.service;

import com.azure.messaging.servicebus.ServiceBusMessage;
import com.azure.messaging.servicebus.ServiceBusSenderClient;
import com.microsoft.migration.assets.model.ImageProcessingMessage;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.*;

class ImageProcessingMessagePublisherTest {

    @Test
    void sendsJsonMessageToQueue() {
        ServiceBusSenderClient sender = mock(ServiceBusSenderClient.class);
        new ImageProcessingMessagePublisher(sender).publish(new ImageProcessingMessage("a.png", "image/png", "local", 4L));

        ArgumentCaptor<ServiceBusMessage> captor = ArgumentCaptor.forClass(ServiceBusMessage.class);
        verify(sender).sendMessage(captor.capture());
        assertEquals("application/json", captor.getValue().getContentType());
        String body = captor.getValue().getBody().toString();
        assertTrue(body.contains("\"key\":\"a.png\""));
        assertTrue(body.contains("\"storageType\":\"local\""));
    }
}
