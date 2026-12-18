package com.microsoft.migration.assets.service;

import com.microsoft.migration.assets.model.ImageProcessingMessage;
import com.microsoft.migration.assets.model.S3StorageItem;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.mockito.ArgumentCaptor;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.util.ReflectionTestUtils;

import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.*;

/** Characterization tests for the dev-profile local storage implementation. */
class LocalFileStorageServiceTest {

    @TempDir
    Path tempDir;

    private ImageProcessingMessagePublisher publisher;
    private LocalFileStorageService service;

    @BeforeEach
    void setUp() throws Exception {
        publisher = mock(ImageProcessingMessagePublisher.class);
        service = new LocalFileStorageService(publisher);
        ReflectionTestUtils.setField(service, "storageDirectory", tempDir.resolve("store").toString());
        service.init();
    }

    @Test
    void initCreatesStorageDirectory() {
        assertTrue(Files.isDirectory(tempDir.resolve("store")));
    }

    @Test
    void storageTypeIsLocal() {
        assertEquals("local", service.getStorageType());
    }

    @Test
    void uploadStoresFileAndPublishesMessage() throws Exception {
        MockMultipartFile file = new MockMultipartFile("file", "a.png", "image/png", "data".getBytes(StandardCharsets.UTF_8));

        service.uploadObject(file);

        assertEquals("data", new String(Files.readAllBytes(tempDir.resolve("store/a.png")), StandardCharsets.UTF_8));
        ArgumentCaptor<ImageProcessingMessage> captor = ArgumentCaptor.forClass(ImageProcessingMessage.class);
        verify(publisher).publish(captor.capture());
        ImageProcessingMessage m = captor.getValue();
        assertEquals("a.png", m.getKey());
        assertEquals("image/png", m.getContentType());
        assertEquals("local", m.getStorageType());
        assertEquals(4L, m.getSize());
    }

    @Test
    void uploadEmptyFileFails() {
        MockMultipartFile file = new MockMultipartFile("file", "a.png", "image/png", new byte[0]);
        IOException ex = assertThrows(IOException.class, () -> service.uploadObject(file));
        assertEquals("Failed to store empty file", ex.getMessage());
        verifyNoInteractions(publisher);
    }

    @Test
    void uploadRelativePathFails() {
        MockMultipartFile file = new MockMultipartFile("file", "../evil.png", "image/png", "x".getBytes());
        assertThrows(IOException.class, () -> service.uploadObject(file));
        verifyNoInteractions(publisher);
    }

    @Test
    void listObjectsReturnsStoredFiles() throws Exception {
        Files.write(tempDir.resolve("store/b.jpg"), new byte[]{1, 2, 3});

        List<S3StorageItem> items = service.listObjects();

        assertEquals(1, items.size());
        S3StorageItem item = items.get(0);
        assertEquals("b.jpg", item.getKey());
        assertEquals("b.jpg", item.getName());
        assertEquals(3L, item.getSize());
        assertEquals("/storage/view/b.jpg", item.getUrl());
    }

    @Test
    void getObjectReadsContentAndMissingThrows() throws Exception {
        Files.write(tempDir.resolve("store/c.txt"), "hello".getBytes(StandardCharsets.UTF_8));
        try (InputStream in = service.getObject("c.txt")) {
            assertEquals("hello", new String(readAll(in), StandardCharsets.UTF_8));
        }
        assertThrows(FileNotFoundException.class, () -> service.getObject("missing.txt"));
    }

    @Test
    void deleteRemovesOriginalAndThumbnail() throws Exception {
        Files.write(tempDir.resolve("store/d.png"), new byte[]{1});
        Files.write(tempDir.resolve("store/d_thumbnail.png"), new byte[]{1});

        service.deleteObject("d.png");

        assertFalse(Files.exists(tempDir.resolve("store/d.png")));
        assertFalse(Files.exists(tempDir.resolve("store/d_thumbnail.png")));
    }

    @Test
    void deleteMissingThrows() {
        assertThrows(FileNotFoundException.class, () -> service.deleteObject("nope.png"));
    }

    @Test
    void thumbnailKeyAndUrlDefaults() {
        assertEquals("x_thumbnail.png", service.getThumbnailKey("x.png"));
        assertEquals("noext_thumbnail", service.getThumbnailKey("noext"));
        assertEquals("/storage/view/k", service.generateUrl("k"));
    }

    private static byte[] readAll(InputStream in) throws IOException {
        java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
        byte[] buf = new byte[1024];
        int n;
        while ((n = in.read(buf)) > 0) {
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }
}
