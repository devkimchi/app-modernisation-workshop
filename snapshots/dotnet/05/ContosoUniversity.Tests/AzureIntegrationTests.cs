using System.Text.Json;
using System.Text.RegularExpressions;
using Azure;
using Azure.Identity;
using Azure.Messaging.ServiceBus;
using Azure.Storage.Blobs;
using Azure.Storage.Blobs.Models;
using ContosoUniversity.Controllers;
using ContosoUniversity.Data;
using ContosoUniversity.Infrastructure;
using ContosoUniversity.Models;
using ContosoUniversity.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;

namespace ContosoUniversity.Tests;

public class NotificationHandlerTests
{
    private static string Body(string msg = "m") => JsonSerializer.Serialize(new Notification
    { Id = 1, EntityType = "Course", EntityId = "1", Operation = "CREATE", Message = msg, CreatedAt = DateTime.UtcNow });

    private static NotificationMessageHandler Make(NotificationInbox inbox, Func<Notification, CancellationToken, Task> sink = null, int timeout = 30, int max = 3)
        => new(inbox, Options.Create(new ServiceBusOptions { ProcessingTimeoutSeconds = timeout, MaxDeliveryAttempts = max }),
               NullLogger<NotificationMessageHandler>.Instance, null, sink);

    [Fact]
    public async Task ValidMessage_IsCompleted_AndDeliveredToInbox()
    {
        var inbox = new NotificationInbox();
        Assert.Equal(MessageDisposition.Complete, await Make(inbox).HandleAsync("a", Body("hi"), 1, CancellationToken.None));
        Assert.Equal("hi", inbox.TryTake().Message);
    }

    [Fact]
    public async Task DuplicateMessageId_IsSuppressed()
    {
        var inbox = new NotificationInbox();
        var h = Make(inbox);
        await h.HandleAsync("dup", Body(), 1, CancellationToken.None);
        Assert.Equal(MessageDisposition.Complete, await h.HandleAsync("dup", Body(), 2, CancellationToken.None));
        Assert.Equal(1, inbox.Count);
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("")]
    [InlineData("null")]
    public async Task MalformedMessage_IsDeadLettered(string body)
        => Assert.Equal(MessageDisposition.DeadLetter, await Make(new NotificationInbox()).HandleAsync("x", body, 1, CancellationToken.None));

    [Fact]
    public async Task Failure_IsAbandonedForRetry_ThenDeadLetteredWhenExhausted()
    {
        var h = Make(new NotificationInbox(), (_, _) => throw new InvalidOperationException("boom"), max: 3);
        Assert.Equal(MessageDisposition.Abandon, await h.HandleAsync("f", Body(), 1, CancellationToken.None));
        Assert.Equal(MessageDisposition.Abandon, await h.HandleAsync("f", Body(), 2, CancellationToken.None));
        Assert.Equal(MessageDisposition.DeadLetter, await h.HandleAsync("f", Body(), 3, CancellationToken.None));
    }

    [Fact]
    public async Task ConcurrentDuplicate_IsDeliveredOnce()
    {
        var inbox = new NotificationInbox();
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var h = Make(inbox, async (n, _) => { await gate.Task; inbox.Add(n); });
        var first = h.HandleAsync("same", Body(), 1, CancellationToken.None);
        var second = h.HandleAsync("same", Body(), 1, CancellationToken.None);
        gate.SetResult();
        Assert.All(await Task.WhenAll(first, second), d => Assert.Equal(MessageDisposition.Complete, d));
        Assert.Equal(1, inbox.Count);
    }

    [Fact]
    public async Task Failure_DoesNotMarkAsSeen_SoRetrySucceeds()
    {
        var inbox = new NotificationInbox(); int calls = 0;
        var h = Make(inbox, (n, _) => { if (calls++ == 0) throw new Exception("once"); inbox.Add(n); return Task.CompletedTask; });
        Assert.Equal(MessageDisposition.Abandon, await h.HandleAsync("r", Body(), 1, CancellationToken.None));
        Assert.Equal(MessageDisposition.Complete, await h.HandleAsync("r", Body(), 2, CancellationToken.None));
        Assert.Equal(1, inbox.Count);
    }

    [Fact]
    public async Task ProcessingTimeout_AbandonsMessage()
    {
        var h = Make(new NotificationInbox(), async (_, ct) => await Task.Delay(Timeout.Infinite, ct), timeout: 1);
        Assert.Equal(MessageDisposition.Abandon, await h.HandleAsync("t", Body(), 1, CancellationToken.None));
    }

    [Fact]
    public async Task Shutdown_AbandonsInFlightMessage_EvenOnLastAttempt()
    {
        using var cts = new CancellationTokenSource();
        var h = Make(new NotificationInbox(), async (_, ct) => { cts.Cancel(); await Task.Delay(Timeout.Infinite, ct); }, max: 1);
        Assert.Equal(MessageDisposition.Abandon, await h.HandleAsync("s", Body(), 1, cts.Token));
    }
}

public class NotificationProducerTests
{
    private sealed class FakeSender : ServiceBusSender
    {
        public ServiceBusMessage Sent;
        public override Task SendMessageAsync(ServiceBusMessage message, CancellationToken cancellationToken = default)
        { Sent = message; return Task.CompletedTask; }
    }

    [Fact]
    public async Task Publisher_SendsJsonWithMessageId()
    {
        var sender = new FakeSender();
        await new ServiceBusNotificationPublisher(sender).PublishAsync(
            new Notification { EntityType = "Student", Operation = "CREATE", Message = "x" }, "id-1");
        Assert.Equal("id-1", sender.Sent.MessageId);
        Assert.Equal("application/json", sender.Sent.ContentType);
        Assert.Equal("x", JsonSerializer.Deserialize<Notification>(sender.Sent.Body.ToString()).Message);
    }

    [Fact]
    public void Service_PublishesThroughPublisher_AndReadsFromInbox()
    {
        var inbox = new NotificationInbox();
        var pub = new CapturingPublisher();
        var svc = new NotificationService(pub, inbox);
        svc.SendNotification("Course", "5", "Algebra", EntityOperation.UPDATE, "bob");
        Assert.Equal("Course 'Algebra' has been updated", pub.Last.Message);
        Assert.False(string.IsNullOrEmpty(pub.LastMessageId));
        Assert.Null(svc.ReceiveNotification());           // nothing consumed yet
        inbox.Add(pub.Last);
        Assert.Equal("bob", svc.ReceiveNotification().CreatedBy);
    }

    private sealed class CapturingPublisher : INotificationPublisher
    {
        public Notification Last; public string LastMessageId;
        public Task PublishAsync(Notification n, string id, CancellationToken ct = default) { Last = n; LastMessageId = id; return Task.CompletedTask; }
    }
}

public class TeachingMaterialStoreTests
{
    private sealed class FakeBlob : BlobClient
    {
        private readonly Dictionary<string, (byte[] data, string type)> _s; private readonly string _name;
        public FakeBlob(Dictionary<string, (byte[], string)> s, string name) { _s = s; _name = name; }
        public override async Task<Response<BlobContentInfo>> UploadAsync(Stream content, BlobUploadOptions options, CancellationToken ct = default)
        { var ms = new MemoryStream(); await content.CopyToAsync(ms, ct); _s[_name] = (ms.ToArray(), options.HttpHeaders?.ContentType); return null; }
        public override Task<Response<BlobDownloadStreamingResult>> DownloadStreamingAsync(BlobDownloadOptions options = null, CancellationToken ct = default)
        {
            if (!_s.TryGetValue(_name, out var v)) throw new RequestFailedException(404, "nf");
            var r = BlobsModelFactory.BlobDownloadStreamingResult(new MemoryStream(v.data), BlobsModelFactory.BlobDownloadDetails(contentType: v.type));
            return Task.FromResult(Response.FromValue(r, null));
        }
        public override Task<Response<bool>> DeleteIfExistsAsync(DeleteSnapshotsOption s = default, BlobRequestConditions c = null, CancellationToken ct = default)
            => Task.FromResult(Response.FromValue(_s.Remove(_name), null));
    }
    private sealed class FakeContainer : BlobContainerClient
    {
        public readonly Dictionary<string, (byte[], string)> Store = new();
        public override BlobClient GetBlobClient(string blobName) => new FakeBlob(Store, blobName);
    }

    [Fact]
    public async Task Blob_SaveReadDelete_RoundTrip()
    {
        var c = new FakeContainer(); var store = new BlobTeachingMaterialStore(c);
        var path = await store.SaveAsync(7, new MemoryStream(new byte[] { 1, 2, 3 }), ".png", "image/png");
        Assert.StartsWith("~/Uploads/TeachingMaterials/course_7_", path);
        Assert.Single(c.Store);
        var read = await store.OpenReadAsync(path);
        Assert.Equal("image/png", read.ContentType);
        await store.DeleteAsync(path);
        Assert.Empty(c.Store);
        Assert.Null(await store.OpenReadAsync(path));    // 404 -> null
    }

    [Theory]
    [InlineData("~/Uploads/TeachingMaterials/../secret.png")]
    [InlineData("~/Uploads/TeachingMaterials/a/b.png")]
    [InlineData("C:\\windows\\x.png")]
    [InlineData("https://evil/x.png")]
    [InlineData(null)]
    public async Task Store_RejectsUnsafePaths(string path)
    {
        Assert.Null(await new BlobTeachingMaterialStore(new FakeContainer()).OpenReadAsync(path));
        var local = new LocalTeachingMaterialStore(Path.Combine(Path.GetTempPath(), "tm-" + Guid.NewGuid()));
        Assert.Null(await local.OpenReadAsync(path));
    }

    [Fact]
    public async Task Controller_ProxiesImage_AndReturns404WhenMissing()
    {
        var db = TestDb.Create();
        var store = new BlobTeachingMaterialStore(new FakeContainer());
        var c = new CoursesController(db, new NotificationService(), store);
        c.ControllerContext = new ControllerContext { HttpContext = new Microsoft.AspNetCore.Http.DefaultHttpContext() };
        var path = await store.SaveAsync(1050, new MemoryStream(new byte[] { 9 }), ".jpg", "image/jpeg");
        db.Courses.Find(1050).TeachingMaterialImagePath = path; db.SaveChanges();
        var ok = Assert.IsType<FileStreamResult>(await c.TeachingMaterial(1050));
        Assert.Equal("image/jpeg", ok.ContentType);
        Assert.IsType<NotFoundResult>(await c.TeachingMaterial(4022));
        Assert.IsType<NotFoundResult>(await c.TeachingMaterial(99999));
    }
}

public class ConfigurationHygieneTests
{
    private static string Root()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !File.Exists(Path.Combine(d.FullName, "ContosoUniversity.csproj"))) d = d.Parent;
        return d.FullName;
    }

    [Fact]
    public void AppSettings_UseManagedIdentity_NoSecrets_NoLocalDb()
    {
        var s = File.ReadAllText(Path.Combine(Root(), "appsettings.json"));
        Assert.Contains("Authentication=Active Directory Default", s);
        Assert.DoesNotContain("LocalDb", s, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Password", s, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("AccountKey", s, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("SharedAccessKey", s, StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void Source_HasNoLegacyWindowsDependencies()
    {
        var root = Root();
        foreach (var f in Directory.EnumerateFiles(root, "*.cs", SearchOption.AllDirectories)
                     .Where(f => !f.Contains(Path.DirectorySeparatorChar + "obj" + Path.DirectorySeparatorChar)
                              && !f.Contains(Path.DirectorySeparatorChar + "bin" + Path.DirectorySeparatorChar)
                              && !f.Contains("ContosoUniversity.Tests")))
        {
            var t = File.ReadAllText(f);
            Assert.DoesNotContain("System.Messaging", t);
            Assert.DoesNotContain("using System.Web", t);
            Assert.DoesNotContain("Microsoft.Win32", t);
            Assert.DoesNotContain("EnsureCreated", t);
            Assert.DoesNotContain("EnsureDeleted", t);
        }
        foreach (var f in Directory.EnumerateFiles(Path.Combine(root, "Views"), "*.cshtml", SearchOption.AllDirectories))
        {
            var t = File.ReadAllText(f);
            Assert.DoesNotContain("Private$", t);   // MSMQ queue path
            Assert.DoesNotContain("System.Messaging", t);
        }
    }

    [Fact]
    public void InfraSql_IsNumberedAndHasOnlyTablesIndexesAndSeedData()
    {
        var files = InfraSql();
        var names = files.Select(Path.GetFileName).ToArray();
        Assert.Contains("001-schema.sql", names);
        Assert.Contains("002-seed.sql", names);
        Assert.All(names, n => Assert.Matches(@"^\d{3}-[a-z0-9-]+\.sql$", n));
        foreach (var f in files)
        {
            var raw = File.ReadAllText(f);
            var code = SqlCode(f);
            // ../scripts/initialize-dotnet-db.ps1 creates the DB user and grants; these files must not.
            Assert.DoesNotMatch(@"(?i)\b(CREATE|ALTER|DROP)\s+(USER|ROLE|LOGIN|GROUP)\b|\b(GRANT|REVOKE|DENY)\b|\bsp_(addrolemember|adduser|addlogin)\b", code);
            Assert.DoesNotMatch(@"(?i)\bDROP\s+(DATABASE|SCHEMA|TABLE|VIEW)\b|\bTRUNCATE\b|\b(CREATE|ALTER)\s+DATABASE\b", code);
            Assert.DoesNotMatch(@"(?im)^\s*(USE\s|:[A-Za-z]|!!)", code);
            Assert.DoesNotContain("$(", raw);
            Assert.DoesNotMatch(@"<[A-Za-z][A-Za-z0-9_.-]*>", code);
            if (Regex.IsMatch(code, @"(?i)\bBEGIN\s+TRAN"))
                Assert.Matches(@"(?i)\bSET\s+XACT_ABORT\s+ON\b", code);
        }
    }

    [Fact]
    public void InfraSchema_CreatesEveryEfCoreTableOnlyWhenMissing()
    {
        // The connection string is never opened; the SQL Server provider only builds the model.
        var options = new DbContextOptionsBuilder<SchoolContext>()
            .UseSqlServer("Server=tcp:localhost;Database=ContosoUniversity;Encrypt=True").Options;
        using var context = new SchoolContext(options);
        var tables = context.Model.GetEntityTypes().Select(e => e.GetTableName()).Where(t => t != null).Distinct().ToList();
        var schema = SqlCode(Path.Combine(Root(), "infra", "sql", "001-schema.sql"));

        Assert.NotEmpty(tables);
        foreach (var table in tables)
            Assert.Contains($"IF OBJECT_ID(N'dbo.{table}', N'U') IS NULL CREATE TABLE [dbo].[{table}]", schema);
    }

    private static string[] InfraSql() =>
        Directory.GetFiles(Path.Combine(Root(), "infra"), "*.sql", SearchOption.AllDirectories)
            .OrderBy(Path.GetFileName, StringComparer.Ordinal).ToArray();

    private static string SqlCode(string path) =>
        Regex.Replace(File.ReadAllText(path), @"--[^\n]*|/\*.*?\*/", " ", RegexOptions.Singleline);
}

public class SqlEntraAuthenticationTests
{
    // SqlClient 7.0+ resolves Entra authentication only when the Azure extension package is present.
    // Default: local development (appsettings.json). ManagedIdentity: the ACA connection string (system-assigned identity).
    [Theory]
    [InlineData(Microsoft.Data.SqlClient.SqlAuthenticationMethod.ActiveDirectoryDefault)]
    [InlineData(Microsoft.Data.SqlClient.SqlAuthenticationMethod.ActiveDirectoryManagedIdentity)]
    public void EntraAuthenticationMethod_HasAuthenticationProvider(Microsoft.Data.SqlClient.SqlAuthenticationMethod method)
        => Assert.NotNull(Microsoft.Data.SqlClient.SqlAuthenticationProvider.GetProvider(method));
}

public class AzureCredentialFactoryTests
{
    private static IConfiguration Config(string clientId) => new ConfigurationBuilder()
        .AddInMemoryCollection(new Dictionary<string, string> { ["AZURE_CLIENT_ID"] = clientId }).Build();

    [Fact]
    public void Development_UsesDeveloperSignIn_OtherEnvironmentsUseManagedIdentityOnly()
    {
        var config = Config("00000000-0000-0000-0000-000000000001");
        Assert.IsType<DefaultAzureCredential>(AzureCredentialFactory.Create(new FakeEnv { EnvironmentName = "Development" }, config));
        Assert.IsType<ManagedIdentityCredential>(AzureCredentialFactory.Create(new FakeEnv { EnvironmentName = "Production" }, config));
        Assert.IsType<ManagedIdentityCredential>(AzureCredentialFactory.Create(new FakeEnv { EnvironmentName = "Production" }, Config(null)));
    }
}
