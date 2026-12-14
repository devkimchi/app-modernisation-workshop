using System.Text.Json;
using Azure.Messaging.ServiceBus;
using ContosoUniversity.Infrastructure;
using ContosoUniversity.Models;

namespace ContosoUniversity.Services
{
    /// <summary>Producer: sends notifications to the Service Bus queue.</summary>
    public class ServiceBusNotificationPublisher : INotificationPublisher
    {
        private readonly ServiceBusSender _sender;
        public ServiceBusNotificationPublisher(ServiceBusSender sender) { _sender = sender; }

        public Task PublishAsync(Notification notification, string messageId, CancellationToken ct = default)
        {
            var message = new ServiceBusMessage(JsonSerializer.Serialize(notification))
            {
                MessageId = messageId,
                ContentType = "application/json",
                Subject = notification.EntityType + "." + notification.Operation
            };
            return _sender.SendMessageAsync(message, ct);
        }
    }

    /// <summary>
    /// Consumer: runs inside the web app, peek-lock with manual settlement,
    /// lock renewal, bounded processing time and graceful shutdown (in-flight messages are abandoned, not lost).
    /// </summary>
    public class NotificationConsumer : BackgroundService
    {
        private readonly ServiceBusClient _client;
        private readonly ServiceBusOptions _options;
        private readonly NotificationMessageHandler _handler;
        private readonly ILogger<NotificationConsumer> _logger;

        public NotificationConsumer(ServiceBusClient client, Microsoft.Extensions.Options.IOptions<ServiceBusOptions> options,
            NotificationMessageHandler handler, ILogger<NotificationConsumer> logger)
        {
            _client = client; _options = options.Value; _handler = handler; _logger = logger;
        }

        protected override async Task ExecuteAsync(CancellationToken stoppingToken)
        {
            await using var processor = _client.CreateProcessor(_options.QueueName, new ServiceBusProcessorOptions
            {
                ReceiveMode = ServiceBusReceiveMode.PeekLock,
                AutoCompleteMessages = false,
                MaxConcurrentCalls = 4,
                MaxAutoLockRenewalDuration = TimeSpan.FromSeconds(_options.MaxAutoLockRenewalSeconds)
            });
            processor.ProcessMessageAsync += OnMessageAsync;
            processor.ProcessErrorAsync += args =>
            {
                _logger.LogError(args.Exception, "Service Bus error from {Source}", args.ErrorSource);
                return Task.CompletedTask;
            };

            await processor.StartProcessingAsync(stoppingToken).ConfigureAwait(false);
            try { await Task.Delay(Timeout.Infinite, stoppingToken).ConfigureAwait(false); }
            catch (OperationCanceledException) { }

            using var grace = new CancellationTokenSource(TimeSpan.FromSeconds(_options.ShutdownGraceSeconds));
            try { await processor.StopProcessingAsync(grace.Token).ConfigureAwait(false); }
            catch (OperationCanceledException) { _logger.LogWarning("Service Bus processor did not stop within the grace period"); }
        }

        private async Task OnMessageAsync(ProcessMessageEventArgs args)
        {
            var m = args.Message;
            var disposition = await _handler.HandleAsync(m.MessageId, m.Body?.ToString(), m.DeliveryCount, args.CancellationToken).ConfigureAwait(false);
            // Settle with CancellationToken.None so shutdown still acknowledges (abandons) the in-flight message.
            switch (disposition)
            {
                case MessageDisposition.Complete:
                    await args.CompleteMessageAsync(m, CancellationToken.None).ConfigureAwait(false); break;
                case MessageDisposition.DeadLetter:
                    await args.DeadLetterMessageAsync(m, null, "ProcessingFailed", "Malformed or retries exhausted", CancellationToken.None).ConfigureAwait(false); break;
                default:
                    await args.AbandonMessageAsync(m, null, CancellationToken.None).ConfigureAwait(false); break;
            }
        }
    }
}


