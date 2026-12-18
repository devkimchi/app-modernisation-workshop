package com.microsoft.migration.assets.worker.service;

import com.azure.core.util.BinaryData;
import com.azure.messaging.servicebus.ServiceBusReceivedMessage;
import com.azure.messaging.servicebus.ServiceBusReceivedMessageContext;
import com.azure.messaging.servicebus.models.DeadLetterOptions;
import com.microsoft.migration.assets.worker.model.ImageProcessingMessage;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class ServiceBusQueueConsumerTest {

    private final List<ImageProcessingMessage> received = new ArrayList<>();
    private final List<MessageAcknowledgement> acks = new ArrayList<>();

    private ServiceBusReceivedMessageContext context(String body) {
        ServiceBusReceivedMessage msg = mock(ServiceBusReceivedMessage.class);
        when(msg.getBody()).thenReturn(BinaryData.fromString(body));
        ServiceBusReceivedMessageContext ctx = mock(ServiceBusReceivedMessageContext.class);
        when(ctx.getMessage()).thenReturn(msg);
        return ctx;
    }

    private ServiceBusQueueConsumer consumer(java.util.function.BiConsumer<ImageProcessingMessage, MessageAcknowledgement> h) {
        return new ServiceBusQueueConsumer(null, "image-processing", 1, h);
    }

    @Test
    void deserializesAndDispatchesMessage() {
        ServiceBusReceivedMessageContext ctx = context("{\"key\":\"k.png\",\"contentType\":\"image/png\",\"storageType\":\"azure-blob\",\"size\":5}");
        consumer((m, a) -> { received.add(m); acks.add(a); a.complete(); }).onMessage(ctx);

        assertEquals(1, received.size());
        assertEquals("k.png", received.get(0).getKey());
        assertEquals(5L, received.get(0).getSize());
        verify(ctx).complete();
    }

    @Test
    void deadLettersUnreadableMessage() {
        ServiceBusReceivedMessageContext ctx = context("not json");
        consumer((m, a) -> fail("handler must not be called")).onMessage(ctx);
        verify(ctx).deadLetter(any(DeadLetterOptions.class));
        verify(ctx, never()).complete();
    }

    @Test
    void abandonsWhenHandlerThrows() {
        ServiceBusReceivedMessageContext ctx = context("{\"key\":\"k.png\",\"size\":1}");
        consumer((m, a) -> { throw new IllegalStateException("boom"); }).onMessage(ctx);
        verify(ctx).abandon();
    }

    @Test
    void abandonDelegatesToContext() {
        ServiceBusReceivedMessageContext ctx = context("{\"key\":\"k.png\",\"size\":1}");
        consumer((m, a) -> a.abandon()).onMessage(ctx);
        verify(ctx).abandon();
        verify(ctx, never()).complete();
    }

    @Test
    void notRunningUntilStartedAndStopIsSafe() {
        ServiceBusQueueConsumer c = consumer((m, a) -> { });
        assertFalse(c.isRunning());
        c.stop();
        assertFalse(c.isRunning());
    }
}
