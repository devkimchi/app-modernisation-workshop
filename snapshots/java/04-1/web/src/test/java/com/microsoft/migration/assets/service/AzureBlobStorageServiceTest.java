package com.microsoft.migration.assets.service;

import com.microsoft.migration.assets.model.ImageMetadata;
import com.microsoft.migration.assets.model.ImageProcessingMessage;
import com.microsoft.migration.assets.model.S3StorageItem;
import com.microsoft.migration.assets.repository.ImageMetadataRepository;
import com.azure.core.http.rest.PagedIterable;
import com.azure.core.util.BinaryData;
import com.azure.storage.blob.BlobClient;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.models.BlobHttpHeaders;
import com.azure.storage.blob.models.BlobItem;
import com.azure.storage.blob.models.BlobItemProperties;
import com.azure.storage.blob.models.BlobStorageException;
import com.azure.storage.blob.specialized.BlobInputStream;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.util.ReflectionTestUtils;
import java.io.IOException;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.Collections;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.*;

/** Unit tests for the non-dev (Azure Blob Storage) implementation, with Blob/Service Bus/DB mocked. */
class AzureBlobStorageServiceTest {

    private BlobContainerClient container;
    private BlobClient blob;
    private ImageProcessingMessagePublisher publisher;
    private ImageMetadataRepository repository;
    private AzureBlobStorageService service;

    @BeforeEach
    void setUp() {
        BlobServiceClient serviceClient = mock(BlobServiceClient.class);
        container = mock(BlobContainerClient.class);
        blob = mock(BlobClient.class);
        publisher = mock(ImageProcessingMessagePublisher.class);
        repository = mock(ImageMetadataRepository.class);
        when(serviceClient.getBlobContainerClient("images")).thenReturn(container);
        when(container.getBlobClient(anyString())).thenReturn(blob);
        service = new AzureBlobStorageService(serviceClient, publisher, repository);
        ReflectionTestUtils.setField(service, "containerName", "images");
    }

    @Test
    void storageTypeIsAzureBlob() {
        assertEquals("azure-blob", service.getStorageType());
    }

    @Test
    void uploadStoresBlobPublishesMessageAndSavesMetadata() throws Exception {
        MockMultipartFile file = new MockMultipartFile("file", "p.png", "image/png", "abc".getBytes());

        service.uploadObject(file);

        ArgumentCaptor<String> key = ArgumentCaptor.forClass(String.class);
        verify(container).getBlobClient(key.capture());
        assertTrue(key.getValue().endsWith("-p.png"));
        var inOrder = inOrder(blob, repository, publisher);
        inOrder.verify(blob).upload(any(BinaryData.class), eq(true));
        ArgumentCaptor<ImageMetadata> meta = ArgumentCaptor.forClass(ImageMetadata.class);
        inOrder.verify(repository).save(meta.capture());
        ArgumentCaptor<ImageProcessingMessage> msg = ArgumentCaptor.forClass(ImageProcessingMessage.class);
        inOrder.verify(publisher).publish(msg.capture());

        ArgumentCaptor<BlobHttpHeaders> headers = ArgumentCaptor.forClass(BlobHttpHeaders.class);
        verify(blob).setHttpHeaders(headers.capture());
        assertEquals("image/png", headers.getValue().getContentType());

        assertEquals(key.getValue(), msg.getValue().getKey());
        assertEquals("azure-blob", msg.getValue().getStorageType());
        assertEquals(3L, msg.getValue().getSize());

        assertEquals("p.png", meta.getValue().getFilename());
        assertEquals(key.getValue(), meta.getValue().getS3Key());
        assertEquals("/storage/view/" + key.getValue(), meta.getValue().getS3Url());
        assertNotNull(meta.getValue().getId());
    }

    private static BlobItem item(String name, long size, OffsetDateTime modified) {
        return new BlobItem().setName(name)
                .setProperties(new BlobItemProperties().setContentLength(size).setLastModified(modified));
    }

    @Test
    @SuppressWarnings("unchecked")
    void listObjectsUsesMetadataUploadTimeWithFallback() {
        OffsetDateTime modified = OffsetDateTime.of(2020, 1, 1, 0, 0, 0, 0, ZoneOffset.UTC);
        PagedIterable<BlobItem> paged = mock(PagedIterable.class);
        when(paged.stream()).thenReturn(java.util.stream.Stream.of(item("dir/k1.png", 5L, modified), item("k2.png", 7L, modified)));
        when(container.listBlobs()).thenReturn(paged);
        ImageMetadata md = new ImageMetadata();
        md.setS3Key("dir/k1.png");
        md.setUploadedAt(LocalDateTime.of(2021, 5, 5, 10, 0));
        when(repository.findAll()).thenReturn(Collections.singletonList(md));

        List<S3StorageItem> items = service.listObjects();

        assertEquals(2, items.size());
        assertEquals("k1.png", items.get(0).getName());
        assertEquals("dir/k1.png", items.get(0).getKey());
        assertEquals(5L, items.get(0).getSize());
        assertEquals(LocalDateTime.of(2021, 5, 5, 10, 0).atZone(java.time.ZoneId.systemDefault()).toInstant(),
                items.get(0).getUploadedAt());
        assertEquals(modified.toInstant(), items.get(1).getUploadedAt());
        assertEquals("/storage/view/k2.png", items.get(1).getUrl());
    }

    @Test
    void getObjectOpensBlobStream() throws Exception {
        BlobInputStream in = mock(BlobInputStream.class);
        when(blob.openInputStream()).thenReturn(in);

        assertSame(in, service.getObject("a.png"));
        verify(container).getBlobClient("a.png");
    }

    @Test
    void getObjectMissingBlobThrowsIOException() {
        when(blob.openInputStream()).thenThrow(mock(BlobStorageException.class));

        assertThrows(IOException.class, () -> service.getObject("missing.png"));
    }

    @Test
    void deleteRemovesObjectThumbnailAndMetadata() throws Exception {
        ImageMetadata md = new ImageMetadata();
        md.setS3Key("a.png");
        when(repository.findAll()).thenReturn(Collections.singletonList(md));

        service.deleteObject("a.png");

        verify(container).getBlobClient("a.png");
        verify(container).getBlobClient("a_thumbnail.png");
        verify(blob, times(2)).deleteIfExists();
        verify(repository).delete(md);
    }

    @Test
    void deleteIgnoresThumbnailFailure() {
        when(blob.deleteIfExists()).thenReturn(true).thenThrow(new RuntimeException("boom"));
        when(repository.findAll()).thenReturn(Collections.emptyList());

        assertDoesNotThrow(() -> service.deleteObject("a.png"));
        verify(repository, never()).delete(any());
    }
}
