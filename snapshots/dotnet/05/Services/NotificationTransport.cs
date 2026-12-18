using ContosoUniversity.Models;

namespace ContosoUniversity.Services
{
    /// <summary>Publishes notifications to the transport (Azure Service Bus, or in-process for local dev/tests).</summary>
    public interface INotificationPublisher
    {
        Task PublishAsync(Notification notification, string messageId, CancellationToken ct = default);
    }

    /// <summary>Thread-safe inbox of notifications delivered by the consumer, drained by the admin UI.</summary>
    public class NotificationInbox
    {
        private readonly System.Collections.Concurrent.ConcurrentQueue<Notification> _queue = new();
        public void Add(Notification n) => _queue.Enqueue(n);
        public Notification TryTake() => _queue.TryDequeue(out var n) ? n : null;
        public int Count => _queue.Count;
    }

    /// <summary>Local dev / test fallback: delivers straight to the inbox.</summary>
    public class InProcessNotificationPublisher : INotificationPublisher
    {
        private readonly NotificationInbox _inbox;
        public InProcessNotificationPublisher(NotificationInbox inbox) { _inbox = inbox; }
        public Task PublishAsync(Notification notification, string messageId, CancellationToken ct = default)
        {
            _inbox.Add(notification);
            return Task.CompletedTask;
        }
    }
}
