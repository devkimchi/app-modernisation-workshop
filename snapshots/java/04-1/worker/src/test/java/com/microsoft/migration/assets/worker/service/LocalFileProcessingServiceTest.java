package com.microsoft.migration.assets.worker.service;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.context.annotation.Profile;
import org.springframework.test.util.ReflectionTestUtils;

import java.io.FileNotFoundException;
import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.*;

/** Local (dev profile) implementation; contrasts with BlobFileProcessingService (!dev, DB metadata update). */
class LocalFileProcessingServiceTest {

    @TempDir
    Path tempDir;

    private LocalFileProcessingService service;

    @BeforeEach
    void setUp() throws Exception {
        service = new LocalFileProcessingService();
        ReflectionTestUtils.setField(service, "storageDirectory", tempDir.resolve("store").toString());
        service.init();
    }

    @Test
    void metadata() {
        assertEquals("local", service.getStorageType());
        assertEquals("/storage/k.png", ReflectionTestUtils.invokeMethod(service, "generateUrl", "k.png"));
        assertArrayEquals(new String[]{"dev"}, LocalFileProcessingService.class.getAnnotation(Profile.class).value());
        assertArrayEquals(new String[]{"!dev"}, BlobFileProcessingService.class.getAnnotation(Profile.class).value());
    }

    @Test
    void initCreatesDirectory() {
        assertTrue(Files.isDirectory(tempDir.resolve("store")));
    }

    @Test
    void downloadCopiesFromStorage() throws Exception {
        Files.write(tempDir.resolve("store/a.png"), new byte[]{1, 2});
        Path dest = tempDir.resolve("dest.png");
        service.downloadOriginal("a.png", dest);
        assertArrayEquals(new byte[]{1, 2}, Files.readAllBytes(dest));
    }

    @Test
    void downloadMissingThrows() {
        assertThrows(FileNotFoundException.class,
                () -> service.downloadOriginal("none.png", tempDir.resolve("d.png")));
    }

    @Test
    void uploadThumbnailCopiesIntoStorageWithoutDbAccess() throws Exception {
        Path src = tempDir.resolve("t.png");
        Files.write(src, new byte[]{9});
        service.uploadThumbnail(src, "a_thumbnail.png", "image/png");
        assertArrayEquals(new byte[]{9}, Files.readAllBytes(tempDir.resolve("store/a_thumbnail.png")));
    }
}
