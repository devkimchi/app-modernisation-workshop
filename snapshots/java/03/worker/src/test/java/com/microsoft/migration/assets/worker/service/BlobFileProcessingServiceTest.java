package com.microsoft.migration.assets.worker.service;

import com.azure.storage.blob.BlobClient;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.models.BlobHttpHeaders;
import com.azure.storage.blob.models.BlobStorageException;
import com.azure.storage.blob.specialized.BlobInputStream;
import com.microsoft.migration.assets.worker.model.ImageMetadata;
import com.microsoft.migration.assets.worker.repository.ImageMetadataRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Collections;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class BlobFileProcessingServiceTest {

    private BlobServiceClient serviceClient;
    private BlobContainerClient containerClient;
    private BlobClient blobClient;
    private ImageMetadataRepository repository;
    private BlobFileProcessingService service;

    private final String testKey = "test-image.jpg";
    private final String thumbnailKey = "test-image_thumbnail.jpg";

    @BeforeEach
    void setUp() {
        serviceClient = mock(BlobServiceClient.class);
        containerClient = mock(BlobContainerClient.class);
        blobClient = mock(BlobClient.class);
        repository = mock(ImageMetadataRepository.class);
        when(serviceClient.getBlobContainerClient("test-container")).thenReturn(containerClient);
        when(containerClient.getBlobClient(anyString())).thenReturn(blobClient);
        service = new BlobFileProcessingService(serviceClient, repository);
        ReflectionTestUtils.setField(service, "containerName", "test-container");
    }

    @Test
    void storageTypeIsAzureBlob() {
        assertEquals("azure-blob", service.getStorageType());
    }

    @Test
    void downloadOriginalCopiesBlobToFile() throws Exception {
        Path tempFile = Files.createTempFile("download-", ".tmp");
        BlobInputStream in = mock(BlobInputStream.class);
        byte[] data = "hello".getBytes();
        when(in.transferTo(any(java.io.OutputStream.class))).thenAnswer(i -> {
            ((java.io.OutputStream) i.getArgument(0)).write(data);
            return (long) data.length;
        });
        when(blobClient.openInputStream()).thenReturn(in);

        service.downloadOriginal(testKey, tempFile);

        verify(containerClient).getBlobClient(testKey);
        assertArrayEquals(data, Files.readAllBytes(tempFile));
        Files.deleteIfExists(tempFile);
    }

    @Test
    void downloadOriginalPropagatesMissingBlob() throws Exception {
        Path tempFile = Files.createTempFile("download-", ".tmp");
        when(blobClient.openInputStream()).thenThrow(mock(BlobStorageException.class));

        assertThrows(BlobStorageException.class, () -> service.downloadOriginal("missing.jpg", tempFile));
        Files.deleteIfExists(tempFile);
    }

    @Test
    void uploadThumbnailUploadsFileWithContentType() throws Exception {
        Path tempFile = Files.createTempFile("thumbnail-", ".tmp");
        when(repository.findAll()).thenReturn(Collections.emptyList());

        service.uploadThumbnail(tempFile, thumbnailKey, "image/jpeg");

        verify(containerClient).getBlobClient(thumbnailKey);
        verify(blobClient).uploadFromFile(tempFile.toString(), true);
        verify(blobClient).setHttpHeaders(any(BlobHttpHeaders.class));
        verify(repository, never()).save(any());
        Files.deleteIfExists(tempFile);
    }

    @Test
    void extractOriginalKeyStripsThumbnailSuffix() {
        assertEquals("image.jpg", ReflectionTestUtils.invokeMethod(service, "extractOriginalKey", "image_thumbnail.jpg"));
        assertEquals("plain.jpg", ReflectionTestUtils.invokeMethod(service, "extractOriginalKey", "plain.jpg"));
    }

    @Test
    void uploadThumbnailUpdatesMetadataOfOriginalWithAppRelativeUrl() throws Exception {
        Path tempFile = Files.createTempFile("thumbnail-", ".tmp");
        ImageMetadata md = new ImageMetadata();
        md.setS3Key(testKey);
        when(repository.findAll()).thenReturn(Collections.singletonList(md));

        service.uploadThumbnail(tempFile, thumbnailKey, "image/jpeg");

        verify(repository).save(md);
        assertEquals(thumbnailKey, md.getThumbnailKey());
        assertEquals("/storage/view/" + thumbnailKey, md.getThumbnailUrl());
        Files.deleteIfExists(tempFile);
    }
}
