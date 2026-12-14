using Azure.Core;
using ContosoUniversity.Data;
using ContosoUniversity.Models;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Xunit.Abstractions;

namespace ContosoUniversity.AzureIntegrationTests;

public class SqlAzureIT
{
    private readonly ITestOutputHelper _output;

    public SqlAzureIT(ITestOutputHelper output) { _output = output; }

    [Fact]
    public async Task WritesAndReadsTestNotificationOverTls()
    {
        var entityId = Guid.NewGuid().ToString();
        _output.WriteLine($"Azure IT retained SQL row: dbo.Notification EntityType=AzureIT EntityId={entityId} (exists only if the insert ran)");
        var settings = AzureItSettings.Load();

        var builder = new SqlConnectionStringBuilder
        {
            DataSource = $"tcp:{settings.SqlServer},1433",
            InitialCatalog = settings.SqlDatabase,
            Encrypt = SqlConnectionEncryptOption.Mandatory,
            TrustServerCertificate = false,
            MultipleActiveResultSets = true,
            ConnectTimeout = 30
        };
        await using var connection = new SqlConnection(builder.ConnectionString)
        {
            // Entra token of the signed-in Azure CLI user; it is kept in memory only.
            AccessTokenCallback = async (_, cancellationToken) =>
            {
                var token = await settings.Credential.GetTokenAsync(
                    new TokenRequestContext(new[] { "https://database.windows.net/.default" }), cancellationToken);
                return new SqlAuthenticationToken(token.Token, token.ExpiresOn);
            },
            // A paused serverless database answers with transient errors such as 40613 while it resumes.
            RetryLogicProvider = SqlConfigurableRetryFactory.CreateFixedRetryProvider(new SqlRetryLogicOption
            {
                NumberOfTries = 6,
                DeltaTime = TimeSpan.FromSeconds(10)
            })
        };
        await connection.OpenAsync();

        await using (var command = connection.CreateCommand())
        {
            command.CommandText = "SELECT encrypt_option FROM sys.dm_exec_connections WHERE session_id = @@SPID";
            Assert.Equal("TRUE", Convert.ToString(await command.ExecuteScalarAsync()), ignoreCase: true);
        }

        // The app does not read dbo.Notification, so the test row never appears on its pages.
        var options = new DbContextOptionsBuilder<SchoolContext>().UseSqlServer(connection).Options;
        var message = $"Azure integration test {entityId}";
        var createdAt = DateTime.UtcNow;
        await using (var db = new SchoolContext(options))
        {
            db.Notifications.Add(new Notification
            {
                EntityType = "AzureIT",
                EntityId = entityId,
                Operation = "CREATE",
                Message = message,
                CreatedAt = createdAt,
                CreatedBy = "AzureIT",
                IsRead = false
            });
            Assert.Equal(1, await db.SaveChangesAsync());
        }

        await using (var db = new SchoolContext(options))
        {
            var saved = await db.Notifications.AsNoTracking()
                .SingleAsync(n => n.EntityType == "AzureIT" && n.EntityId == entityId);
            _output.WriteLine($"Azure IT retained SQL row: dbo.Notification Id={saved.Id} EntityId={entityId}");
            Assert.Equal(message, saved.Message);
            Assert.Equal("CREATE", saved.Operation);
            Assert.Equal(createdAt, saved.CreatedAt);
        }
    }
}
