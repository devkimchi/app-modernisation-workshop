package com.microsoft.migration.assets.service;

import com.azure.core.util.BinaryData;
import com.azure.storage.blob.BlobClient;
import com.azure.storage.blob.BlobContainerClient;
import com.azure.storage.blob.BlobServiceClient;
import com.azure.storage.blob.models.BlobHttpHeaders;
import com.azure.storage.blob.models.BlobItem;
import com.azure.storage.blob.models.BlobStorageException;
import com.microsoft.migration.assets.model.ImageMetadata;
import com.microsoft.migration.assets.model.ImageProcessingMessage;
import com.microsoft.migration.assets.model.S3StorageItem;
import com.microsoft.migration.assets.repository.ImageMetadataRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.io.InputStream;
import java.time.Instant;
import java.util.List;
import java.util.UUID;
import java.util.stream.Collectors;

/**
 * Azure Blob Storage implementation. The container is private (no anonymous access) and the client
 * authenticates with Microsoft Entra ID (DefaultAzureCredential / managed identity) via Spring Cloud Azure.
 * Objects are served through the application ({@code /storage/view/{key}}); no SAS URLs are issued.
 */
@Service
@Profile("!dev") // Active when not in dev profile
public class AzureBlobStorageService implements StorageService {

    private final BlobServiceClient blobServiceClient;
    private final ImageProcessingMessagePublisher messagePublisher;
    private final ImageMetadataRepository imageMetadataRepository;

    @Value("${azure.storage.container-name}")
    private String containerName;

    @Autowired
    public AzureBlobStorageService(BlobServiceClient blobServiceClient,
                                   ImageProcessingMessagePublisher messagePublisher,
                                   ImageMetadataRepository imageMetadataRepository) {
        this.blobServiceClient = blobServiceClient;
        this.messagePublisher = messagePublisher;
        this.imageMetadataRepository = imageMetadataRepository;
    }

    private BlobContainerClient container() {
        return blobServiceClient.getBlobContainerClient(containerName);
    }

    @Override
    public List<S3StorageItem> listObjects() {
        return container().listBlobs().stream()
                .map(this::toItem)
                .collect(Collectors.toList());
    }

    private S3StorageItem toItem(BlobItem blob) {
        String key = blob.getName();
        Long size = blob.getProperties() != null ? blob.getProperties().getContentLength() : null;
        Instant lastModified = blob.getProperties() != null && blob.getProperties().getLastModified() != null
                ? blob.getProperties().getLastModified().toInstant() : Instant.EPOCH;
        // Try to get metadata for upload time, fall back to lastModified if metadata not found
        Instant uploadedAt = imageMetadataRepository.findAll().stream()
                .filter(metadata -> key.equals(metadata.getS3Key()) && metadata.getUploadedAt() != null)
                .map(metadata -> metadata.getUploadedAt().atZone(java.time.ZoneId.systemDefault()).toInstant())
                .findFirst()
                .orElse(lastModified);
        return new S3StorageItem(key, extractFilename(key), size != null ? size : 0L,
                lastModified, uploadedAt, generateUrl(key));
    }

    @Override
    public void uploadObject(MultipartFile file) throws IOException {
        String key = generateKey(file.getOriginalFilename());
        BlobClient blobClient = container().getBlobClient(key);
        try (InputStream in = file.getInputStream()) {
            blobClient.upload(BinaryData.fromStream(in, file.getSize()), true);
        }
        if (file.getContentType() != null) {
            blobClient.setHttpHeaders(new BlobHttpHeaders().setContentType(file.getContentType()));
        }

        // Persist metadata before publishing so the worker finds the row when updating thumbnail info
        ImageMetadata metadata = new ImageMetadata();
        metadata.setId(UUID.randomUUID().toString());
        metadata.setFilename(file.getOriginalFilename());
        metadata.setContentType(file.getContentType());
        metadata.setSize(file.getSize());
        metadata.setS3Key(key);
        metadata.setS3Url(generateUrl(key));

        imageMetadataRepository.save(metadata);

        // Send message to queue for thumbnail generation
        ImageProcessingMessage message = new ImageProcessingMessage(
            key,
            file.getContentType(),
            getStorageType(),
            file.getSize()
        );
        messagePublisher.publish(message);
    }

    @Override
    public InputStream getObject(String key) throws IOException {
        try {
            return container().getBlobClient(key).openInputStream();
        } catch (BlobStorageException e) {
            throw new IOException("Failed to read blob: " + key, e);
        }
    }

    @Override
    public void deleteObject(String key) throws IOException {
        // Delete both original and thumbnail if it exists
        container().getBlobClient(key).deleteIfExists();

        try {
            container().getBlobClient(getThumbnailKey(key)).deleteIfExists();
        } catch (Exception e) {
            // Ignore if thumbnail can't be deleted
        }

        // Delete metadata from database
        imageMetadataRepository.findAll().stream()
                .filter(metadata -> key.equals(metadata.getS3Key()))
                .findFirst()
                .ifPresent(metadata -> imageMetadataRepository.delete(metadata));
    }

    @Override
    public String getStorageType() {
        return "azure-blob";
    }

    private String extractFilename(String key) {
        int lastSlashIndex = key.lastIndexOf('/');
        return lastSlashIndex >= 0 ? key.substring(lastSlashIndex + 1) : key;
    }

    private String generateKey(String filename) {
        return UUID.randomUUID().toString() + "-" + filename;
    }
}
