package com.microsoft.migration.assets.service;

import com.microsoft.migration.assets.model.ImageProcessingMessage;
import org.junit.jupiter.api.Test;
import org.springframework.context.annotation.Profile;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.mockito.Mockito.*;

class BackupMessageProcessorTest {

    private final BackupMessageProcessor processor = new BackupMessageProcessor();
    private final ImageProcessingMessage message = new ImageProcessingMessage("k.png", "image/png", "azure-blob", 10L);

    @Test
    void completesMessage() {
        MessageAcknowledgement ack = mock(MessageAcknowledgement.class);
        processor.processBackupMessage(message, ack);
        verify(ack).complete();
        verify(ack, never()).abandon();
    }

    @Test
    void abandonsWhenCompleteFails() {
        MessageAcknowledgement ack = mock(MessageAcknowledgement.class);
        doThrow(new RuntimeException("complete failed")).when(ack).complete();
        processor.processBackupMessage(message, ack);
        verify(ack).abandon();
    }

    @Test
    void swallowsAbandonFailure() {
        MessageAcknowledgement ack = mock(MessageAcknowledgement.class);
        doThrow(new RuntimeException("complete failed")).when(ack).complete();
        doThrow(new RuntimeException("abandon failed")).when(ack).abandon();
        processor.processBackupMessage(message, ack);
    }

    @Test
    void onlyActiveInBackupProfile() {
        assertArrayEquals(new String[]{"backup"}, BackupMessageProcessor.class.getAnnotation(Profile.class).value());
    }
}
