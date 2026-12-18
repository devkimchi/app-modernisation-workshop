
using ContosoUniversity.Models;

namespace ContosoUniversity.Services
{
    /// <summary>
    /// Producer side: builds the notification and publishes it through <see cref="INotificationPublisher"/>
    /// (Azure Service Bus in Azure). Receive side reads what the consumer placed in <see cref="NotificationInbox"/>.
    /// </summary>
    public class NotificationService : INotificationService
    {
        private readonly INotificationPublisher _publisher;
        private readonly NotificationInbox _inbox;
        private readonly TimeSpan _sendTimeout;
        private int _nextId;

        public NotificationService() : this(new NotificationInbox()) { }

        public NotificationService(NotificationInbox inbox) : this(new InProcessNotificationPublisher(inbox), inbox) { }

        public NotificationService(INotificationPublisher publisher, NotificationInbox inbox, TimeSpan? sendTimeout = null)
        {
            _publisher = publisher;
            _inbox = inbox;
            _sendTimeout = sendTimeout ?? TimeSpan.FromSeconds(10);
        }
        public void SendNotification(string entityType, string entityId, EntityOperation operation, string userName = null)
        {
            SendNotification(entityType, entityId, null, operation, userName);
        }

        public void SendNotification(string entityType, string entityId, string entityDisplayName, EntityOperation operation, string userName = null)
        {
            var notification = new Notification
            {
                Id = Interlocked.Increment(ref _nextId),
                EntityType = entityType,
                EntityId = entityId,
                Operation = operation.ToString(),
                Message = GenerateMessage(entityType, entityId, entityDisplayName, operation),
                CreatedAt = DateTime.Now,
                CreatedBy = userName ?? "System",
                IsRead = false
            };
            // The send is bounded so an unreachable broker cannot hold the request; BaseController handles the exception.
            using var timeout = new CancellationTokenSource(_sendTimeout);
            _publisher.PublishAsync(notification, Guid.NewGuid().ToString("N"), timeout.Token).GetAwaiter().GetResult();
        }

        public Notification ReceiveNotification()
        {
            return _inbox.TryTake();
        }

        public void MarkAsRead(int notificationId)
        {
            // Notifications are removed from the queue when received; nothing further to track.
        }

        private string GenerateMessage(string entityType, string entityId, string entityDisplayName, EntityOperation operation)
        {
            var displayText = !string.IsNullOrWhiteSpace(entityDisplayName) 
                ? $"{entityType} '{entityDisplayName}'" 
                : $"{entityType} (ID: {entityId})";

            switch (operation)
            {
                case EntityOperation.CREATE:
                    return $"New {displayText} has been created";
                case EntityOperation.UPDATE:
                    return $"{displayText} has been updated";
                case EntityOperation.DELETE:
                    return $"{displayText} has been deleted";
                default:
                    return $"{displayText} operation: {operation}";
            }
        }
    }
}

