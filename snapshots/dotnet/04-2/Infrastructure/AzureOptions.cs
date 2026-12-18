namespace ContosoUniversity.Infrastructure
{
    /// <summary>Azure Service Bus settings. Namespace is a fully-qualified host name (no connection string / secret).</summary>
    public class ServiceBusOptions
    {
        public const string Section = "ServiceBus";
        public string FullyQualifiedNamespace { get; set; }
        public string QueueName { get; set; } = "notifications";
        public int MaxDeliveryAttempts { get; set; } = 5;
        public int ProcessingTimeoutSeconds { get; set; } = 30;
        public int MaxAutoLockRenewalSeconds { get; set; } = 300;
        public int DuplicateWindowMinutes { get; set; } = 10;
        public int ShutdownGraceSeconds { get; set; } = 10;
        /// <summary>Upper bound for publishing one notification so an unreachable namespace cannot hold a CRUD request.</summary>
        public int SendTimeoutSeconds { get; set; } = 10;
        public bool IsConfigured => !string.IsNullOrWhiteSpace(FullyQualifiedNamespace);
    }

    /// <summary>Azure Blob Storage settings (private containers; managed identity only).</summary>
    public class BlobStorageOptions
    {
        public const string Section = "BlobStorage";
        /// <summary>e.g. https://account.blob.core.windows.net</summary>
        public string ServiceUri { get; set; }
        public string TeachingMaterialsContainer { get; set; } = "teaching-materials";
        public string DataProtectionContainer { get; set; } = "dataprotection";
        public string DataProtectionBlobName { get; set; } = "keys.xml";
        public bool IsConfigured => !string.IsNullOrWhiteSpace(ServiceUri);
    }
}

