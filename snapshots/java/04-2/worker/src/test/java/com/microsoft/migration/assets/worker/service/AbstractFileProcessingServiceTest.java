package com.microsoft.migration.assets.worker.service;

import com.microsoft.migration.assets.worker.model.ImageProcessingMessage;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

/** Characterization tests for the shared processing/ack logic and thumbnail generation. */
class AbstractFileProcessingServiceTest {

    @TempDir
    Path dir;

    private MessageAcknowledgement channel;
    private TestService service;

    /** In-memory directory based implementation of the abstract service. */
    static class TestService extends AbstractFileProcessingService {
        Path root;
        final List<String> downloads = new ArrayList<>();
        final List<String> uploads = new ArrayList<>();
        boolean failDownload;

        @Override
        public void downloadOriginal(String key, Path destination) throws Exception {
            downloads.add(key);
            if (failDownload) {
                throw new java.io.FileNotFoundException(key);
            }
            Files.copy(root.resolve(key), destination, StandardCopyOption.REPLACE_EXISTING);
        }

        @Override
        public void uploadThumbnail(Path source, String key, String contentType) throws Exception {
            uploads.add(key);
            Files.copy(source, root.resolve(key), StandardCopyOption.REPLACE_EXISTING);
        }

        @Override
        public String getStorageType() {
            return "local";
        }

        @Override
        protected String generateUrl(String key) {
            return "/storage/" + key;
        }
    }

    @BeforeEach
    void setUp() {
        channel = mock(MessageAcknowledgement.class);
        service = new TestService();
        service.root = dir;
    }

    private void writeImage(String name, int w, int h, String format) throws IOException {
        BufferedImage img = new BufferedImage(w, h, BufferedImage.TYPE_INT_RGB);
        assertTrue(ImageIO.write(img, format, dir.resolve(name).toFile()));
    }

    @Test
    void landscapeImageThumbnailIs600WideAndAckd() throws Exception {
        writeImage("pic.png", 1200, 800, "png");

        service.processImage(new ImageProcessingMessage("pic.png", "image/png", "local", 1L), channel);

        BufferedImage thumb = ImageIO.read(dir.resolve("pic_thumbnail.png").toFile());
        assertEquals(600, thumb.getWidth());
        assertEquals(400, thumb.getHeight());
        verify(channel).complete();
        verify(channel, never()).abandon();
    }

    @Test
    void portraitJpegThumbnailIs600High() throws Exception {
        writeImage("pic.jpg", 800, 1200, "jpg");

        service.processImage(new ImageProcessingMessage("pic.jpg", "image/jpeg", "local", 1L), channel);

        BufferedImage thumb = ImageIO.read(dir.resolve("pic_thumbnail.jpg").toFile());
        assertEquals(400, thumb.getWidth());
        assertEquals(600, thumb.getHeight());
        verify(channel).complete();
    }

    @Test
    void smallImageSkippingScalingFailsConvolveAndIsNacked() throws Exception {
        writeImage("small.png", 100, 50, "png");

        service.processImage(new ImageProcessingMessage("small.png", "image/png", "local", 1L), channel);

        // Observed Java 8 baseline behaviour: images smaller than the target skip scaling, the decoded
        // image type (3BYTE_BGR) cannot be convolved into the INT_RGB sharpen target, so processing
        // fails and the message is rejected with requeue=false. Recorded as-is, not fixed here.
        assertFalse(Files.exists(dir.resolve("small_thumbnail.png")));
        assertTrue(service.uploads.isEmpty());
        verify(channel).abandon();
        verify(channel, never()).complete();
    }

    @Test
    void failureNacksWithoutRequeue() throws Exception {
        service.failDownload = true;

        service.processImage(new ImageProcessingMessage("missing.png", "image/png", "local", 1L), channel);

        verify(channel).abandon();
        verify(channel, never()).complete();
        assertTrue(service.uploads.isEmpty());
    }

    @Test
    void invalidImageNacksWithoutRequeue() throws Exception {
        Files.write(dir.resolve("bad.png"), new byte[]{1, 2, 3});

        service.processImage(new ImageProcessingMessage("bad.png", "image/png", "local", 1L), channel);

        verify(channel).abandon();
        assertTrue(service.uploads.isEmpty());
    }

    @Test
    void messageForOtherStorageTypeIsAckdAndSkipped() throws Exception {
        service.processImage(new ImageProcessingMessage("x.png", "image/png", "azure-blob", 1L), channel);

        assertTrue(service.downloads.isEmpty());
        assertTrue(service.uploads.isEmpty());
        verify(channel).complete();
    }

    @Test
    void duplicateMessagesAreEachProcessedAndAckd() throws Exception {
        writeImage("dup.png", 700, 700, "png");
        ImageProcessingMessage m = new ImageProcessingMessage("dup.png", "image/png", "local", 1L);

        service.processImage(m, channel);
        service.processImage(m, channel);

        assertEquals(2, service.uploads.size());
        verify(channel, times(2)).complete();
        assertTrue(Files.exists(dir.resolve("dup_thumbnail.png")));
    }

    @Test
    void settlementFailureIsSwallowed() throws Exception {
        doThrow(new RuntimeException("closed")).when(channel).complete();
        service.processImage(new ImageProcessingMessage("x.png", "image/png", "azure-blob", 1L), channel);
    }
}
