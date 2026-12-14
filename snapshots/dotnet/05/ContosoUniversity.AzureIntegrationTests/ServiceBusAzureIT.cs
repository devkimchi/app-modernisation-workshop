using Azure.Messaging.ServiceBus;
using ContosoUniversity.Infrastructure;
using ContosoUniversity.Models;
using ContosoUniversity.Services;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Xunit.Abstractions;

namespace ContosoUniversity.AzureIntegrationTests;

public class ServiceBusAzureIT
{
    private readonly ITestOutputHelper _output;

    public ServiceBusAzureIT(ITestOutputHelper output) { _output = output; }

    [Fact]
    public async Task SendsReceivesAndCompletesOwnSessionMessage()
    {
        var id = Guid.NewGuid().ToString("N");
        _output.WriteLine($"Azure IT message: SessionId={id} MessageId={id} (left in the test queue only if the test fails after sending)");
        var settings = AzureItSettings.Load();
        await using var client = new ServiceBusClient(settings.ServiceBusNamespace, settings.Credential);

        // Lock this run's session before sending so that no other message in the queue is received.
        ServiceBusSessionReceiver receiver;
        try
        {
            receiver = await client.AcceptSessionAsync(settings.ServiceBusQueue, id);
        }
        catch (Exception ex)
        {
            throw new InvalidOperationException(
                $"Could not open session {id} on the test queue {settings.ServiceBusQueue}. The test queue must require sessions " +
                "and the Azure CLI user needs the Azure Service Bus Data Receiver role. Nothing was sent.", ex);
        }

        await using (receiver)
        {
            await using var sender = client.CreateSender(settings.ServiceBusQueue);
            var sent = new Notification
            {
                Id = 1,
                EntityType = "AzureIT",
                EntityId = id,
                Operation = "CREATE",
                Message = $"Azure integration test {id}",
                CreatedAt = DateTime.Now,
                CreatedBy = "AzureIT"
            };
            await new ServiceBusNotificationPublisher(new SessionSender(sender, id)).PublishAsync(sent, id);

            var message = await receiver.ReceiveMessageAsync(TimeSpan.FromSeconds(30));
            Assert.NotNull(message);
            Assert.Equal(id, message.MessageId);
            Assert.Equal(id, message.SessionId);
            Assert.Equal("application/json", message.ContentType);
            Assert.Equal("AzureIT.CREATE", message.Subject);

            var inbox = new NotificationInbox();
            var handler = new NotificationMessageHandler(inbox, Options.Create(new ServiceBusOptions()),
                NullLogger<NotificationMessageHandler>.Instance);
            var body = message.Body.ToString();
            Assert.Equal(MessageDisposition.Complete,
                await handler.HandleAsync(message.MessageId, body, message.DeliveryCount, CancellationToken.None));
            // Same settlement as NotificationConsumer for MessageDisposition.Complete.
            await receiver.CompleteMessageAsync(message);

            var delivered = inbox.TryTake();
            Assert.NotNull(delivered);
            Assert.Equal(sent.Message, delivered.Message);
            Assert.Equal(id, delivered.EntityId);
            Assert.Null(await receiver.PeekMessageAsync());

            // A redelivery of the same MessageId is completed without showing the notification again.
            Assert.Equal(MessageDisposition.Complete,
                await handler.HandleAsync(message.MessageId, body, message.DeliveryCount + 1, CancellationToken.None));
            Assert.Null(inbox.TryTake());
        }
    }

    // The app publisher does not set a session; the test queue requires one so that the test receives only its own message.
    private sealed class SessionSender : ServiceBusSender
    {
        private readonly ServiceBusSender _inner;
        private readonly string _sessionId;

        public SessionSender(ServiceBusSender inner, string sessionId) { _inner = inner; _sessionId = sessionId; }

        public override Task SendMessageAsync(ServiceBusMessage message, CancellationToken cancellationToken = default)
        {
            message.SessionId = _sessionId;
            return _inner.SendMessageAsync(message, cancellationToken);
        }
    }
}
