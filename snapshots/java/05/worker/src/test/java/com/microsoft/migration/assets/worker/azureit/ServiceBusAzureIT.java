package com.microsoft.migration.assets.worker.azureit;

import com.azure.core.util.BinaryData;
import com.azure.messaging.servicebus.ServiceBusClientBuilder;
import com.azure.messaging.servicebus.ServiceBusMessage;
import com.microsoft.migration.assets.worker.model.ImageProcessingMessage;
import com.microsoft.migration.assets.worker.repository.ImageMetadataRepository;
import com.microsoft.migration.assets.worker.service.BlobFileProcessingService;
import com.microsoft.migration.assets.worker.service.MessageAcknowledgement;
import com.microsoft.migration.assets.worker.util.StorageUtil;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import tools.jackson.databind.json.JsonMapper;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.time.Duration;
import java.util.Collections;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class ServiceBusAzureIT {
    private static final JsonMapper MAPPER = JsonMapper.builder().build();

    @Test
    void processesOwnSessionMessageAndCompletesIt() throws Exception {
        AzureItContext context = new AzureItContext();
        String id = UUID.randomUUID().toString();
        String key = "azure-it/" + id + "/original.png";
        String thumbnail = StorageUtil.getThumbnailKey(key);
        System.out.println("Azure IT retained original: " + key);
        System.out.println("Azure IT retained thumbnail: " + thumbnail);
        System.out.println("Azure IT message/session ID: " + id);

        var blobServiceClient = context.blobServiceClient();
        var container = blobServiceClient.getBlobContainerClient(context.get("AZURE_IT_BLOB_CONTAINER"));
        assertNull(container.getProperties().getBlobPublicAccess(), "Container permits anonymous access");

        // Use an image larger than 600px so progressiveScaling converts to TYPE_INT_RGB before sharpening
        var image = new BufferedImage(800, 600, BufferedImage.TYPE_INT_RGB);
        var data = new ByteArrayOutputStream();
        assertTrue(ImageIO.write(image, "png", data));
        byte[] bytes = data.toByteArray();
        container.getBlobClient(key).upload(new ByteArrayInputStream(bytes), bytes.length, false);

        var payload = new ImageProcessingMessage(key, "image/png", "azure-blob", bytes.length);
        var message = new ServiceBusMessage(BinaryData.fromBytes(MAPPER.writeValueAsBytes(payload)))
            .setMessageId(id)
            .setSessionId(id)
            .setContentType("application/json");
        var builder = new ServiceBusClientBuilder()
            .fullyQualifiedNamespace(context.namespace())
            .credential(context.credential);

        try (var sender = builder.sender().queueName(context.get("AZURE_IT_SERVICEBUS_QUEUE")).buildClient();
             var sessions = builder.sessionReceiver().queueName(context.get("AZURE_IT_SERVICEBUS_QUEUE"))
                 .disableAutoComplete().buildClient()) {
            sender.sendMessage(message);
            try (var receiver = sessions.acceptSession(id)) {
                var iterator = receiver.receiveMessages(1, Duration.ofSeconds(30)).iterator();
                assertTrue(iterator.hasNext(), "Own test message was not received");
                var received = iterator.next();
                assertEquals(id, received.getMessageId(), "Unexpected message; it was not settled");
                assertEquals(id, received.getSessionId());
                var parsed = MAPPER.readValue(received.getBody().toBytes(), ImageProcessingMessage.class);
                assertEquals(key, parsed.getKey());

                var completeCount = new AtomicInteger();
                var abandonCount = new AtomicInteger();
                var deadLetterCount = new AtomicInteger();
                MessageAcknowledgement ack = new MessageAcknowledgement() {
                    @Override
                    public void complete() {
                        receiver.complete(received);
                        completeCount.incrementAndGet();
                    }

                    @Override
                    public void abandon() {
                        receiver.abandon(received);
                        abandonCount.incrementAndGet();
                    }

                    @Override
                    public void deadLetter(String reason, String description) {
                        receiver.deadLetter(received);
                        deadLetterCount.incrementAndGet();
                    }
                };

                ImageMetadataRepository repo = mock(ImageMetadataRepository.class);
                when(repo.findAll()).thenReturn(Collections.emptyList());
                var processor = new BlobFileProcessingService(blobServiceClient, repo);
                ReflectionTestUtils.setField(processor, "containerName", context.get("AZURE_IT_BLOB_CONTAINER"));
                processor.processImage(parsed, ack);

                assertEquals(1, completeCount.get(), "Worker did not successfully complete the message");
                assertEquals(0, abandonCount.get(), "Worker abandoned the test message");
                assertEquals(0, deadLetterCount.get(), "Worker dead-lettered the test message");

                var output = new ByteArrayOutputStream();
                container.getBlobClient(thumbnail).downloadStream(output);
                assertNotNull(ImageIO.read(new ByteArrayInputStream(output.toByteArray())), "Thumbnail is not a readable image");
            }
        }
    }
}
