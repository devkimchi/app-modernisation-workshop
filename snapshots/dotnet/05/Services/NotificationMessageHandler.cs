using System.Collections.Concurrent;
using System.Text.Json;
using ContosoUniversity.Infrastructure;
using ContosoUniversity.Models;
using Microsoft.Extensions.Options;

namespace ContosoUniversity.Services
{
    public enum MessageDisposition { Complete, Abandon, DeadLetter }

    /// <summary>
    /// Transport-independent message processing rules for the notification consumer:
    /// malformed -> dead-letter, duplicate (same MessageId, also while the first copy is still in progress)
    /// -> complete without re-delivering to the UI,
    /// delivery count exhausted -> dead-letter, timeout/shutdown/failure -> abandon (retry).
    /// </summary>
    public class NotificationMessageHandler
    {
        private readonly NotificationInbox _inbox;
        private readonly ServiceBusOptions _options;
        private readonly TimeProvider _time;
        private readonly ILogger<NotificationMessageHandler> _logger;
        private readonly Func<Notification, CancellationToken, Task> _sink;
        private readonly ConcurrentDictionary<string, DateTimeOffset> _seen = new();

        public NotificationMessageHandler(NotificationInbox inbox, IOptions<ServiceBusOptions> options,
            ILogger<NotificationMessageHandler> logger, TimeProvider time = null,
            Func<Notification, CancellationToken, Task> sink = null)
        {
            _inbox = inbox;
            _options = options.Value;
            _logger = logger;
            _time = time ?? TimeProvider.System;
            _sink = sink ?? ((n, _) => { _inbox.Add(n); return Task.CompletedTask; });
        }

        public async Task<MessageDisposition> HandleAsync(string messageId, string body, int deliveryCount, CancellationToken shutdown)
        {
            Notification notification;
            try
            {
                notification = JsonSerializer.Deserialize<Notification>(body ?? string.Empty);
                if (notification == null || string.IsNullOrWhiteSpace(messageId)) return MessageDisposition.DeadLetter;
            }
            catch (JsonException ex)
            {
                _logger.LogWarning(ex, "Dead-lettering malformed notification {MessageId}", messageId);
                return MessageDisposition.DeadLetter;
            }

            PruneSeen();
            // Reserve the MessageId before processing so a duplicate delivered concurrently is suppressed as well.
            if (!_seen.TryAdd(messageId, _time.GetUtcNow()))
            {
                _logger.LogInformation("Suppressing duplicate notification {MessageId}", messageId);
                return MessageDisposition.Complete;
            }

            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(shutdown);
            timeout.CancelAfter(TimeSpan.FromSeconds(_options.ProcessingTimeoutSeconds));
            try
            {
                await _sink(notification, timeout.Token).ConfigureAwait(false);
                _seen[messageId] = _time.GetUtcNow();
                return MessageDisposition.Complete;
            }
            catch (OperationCanceledException)
            {
                // Shutdown or processing timeout: release the message so it is redelivered.
                _seen.TryRemove(messageId, out _);
                _logger.LogWarning("Notification {MessageId} processing cancelled/timed out; abandoning", messageId);
                return Exhausted(deliveryCount) && !shutdown.IsCancellationRequested ? MessageDisposition.DeadLetter : MessageDisposition.Abandon;
            }
            catch (Exception ex)
            {
                _seen.TryRemove(messageId, out _);
                _logger.LogError(ex, "Notification {MessageId} failed on attempt {Attempt}", messageId, deliveryCount);
                return Exhausted(deliveryCount) ? MessageDisposition.DeadLetter : MessageDisposition.Abandon;
            }
        }

        private bool Exhausted(int deliveryCount) => deliveryCount >= _options.MaxDeliveryAttempts;

        private void PruneSeen()
        {
            var cutoff = _time.GetUtcNow().AddMinutes(-_options.DuplicateWindowMinutes);
            foreach (var kv in _seen)
                if (kv.Value < cutoff) _seen.TryRemove(kv.Key, out _);
        }
    }
}

