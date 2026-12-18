using System.Text.RegularExpressions;
using Azure.Core;
using Azure.Identity;
using ContosoUniversity.Infrastructure;

[assembly: CollectionBehavior(DisableTestParallelization = true)]

namespace ContosoUniversity.AzureIntegrationTests;

/// <summary>
/// Targets approved by scripts/run-azure-it.ps1, which reads them from the azd environment and sets
/// AZURE_IT_APPROVED=YES. The only credential is the signed-in Azure CLI user. Nothing connects when a
/// value is missing, a placeholder or malformed.
/// </summary>
internal sealed class AzureItSettings
{
    private const string QueuePattern = @"^[A-Za-z0-9][A-Za-z0-9._-]{0,259}$";
    private const string NamespaceSuffix = ".servicebus.windows.net";

    public string SqlServer { get; private init; }
    public string SqlDatabase { get; private init; }
    public string BlobEndpoint { get; private init; }
    public string BlobContainer { get; private init; }
    public string ServiceBusNamespace { get; private init; }
    public string ServiceBusQueue { get; private init; }
    public TokenCredential Credential { get; private init; }

    public static AzureItSettings Load()
    {
        if (Environment.GetEnvironmentVariable("AZURE_IT_APPROVED") != "YES" ||
            !string.IsNullOrEmpty(Environment.GetEnvironmentVariable("CI")))
        {
            throw new InvalidOperationException(
                "Run the Azure integration tests only with scripts/run-azure-it.ps1 after interactive approval; CI is not supported.");
        }

        var testNamespace = Namespace(Required("AZURE_IT_SERVICEBUS_NAMESPACE"));
        var testQueue = Required("AZURE_IT_SERVICEBUS_QUEUE", QueuePattern);
        var appNamespace = Namespace(Required("AZURE_IT_APP_SERVICEBUS_NAMESPACE"));
        var appQueue = Required("AZURE_IT_APP_SERVICEBUS_QUEUE", QueuePattern);
        if (testNamespace == appNamespace && string.Equals(testQueue, appQueue, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException("The test queue is the application queue; the tests never receive from it.");
        }

        var container = Required("AZURE_IT_BLOB_CONTAINER", @"^[a-z0-9](?!.*--)[a-z0-9-]{1,61}[a-z0-9]$", RegexOptions.None);
        if (container == new BlobStorageOptions().DataProtectionContainer)
        {
            throw new InvalidOperationException("The Data Protection key container is not a test target.");
        }

        return new AzureItSettings
        {
            SqlServer = Required("AZURE_IT_SQL_SERVER", @"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.database\.windows\.net$"),
            SqlDatabase = Required("AZURE_IT_SQL_DATABASE", @"^[A-Za-z0-9._-]{1,128}$"),
            BlobEndpoint = Required("AZURE_IT_BLOB_ENDPOINT", @"^https://[a-z0-9]{3,24}\.blob\.core\.windows\.net/?$").TrimEnd('/'),
            BlobContainer = container,
            ServiceBusNamespace = testNamespace,
            ServiceBusQueue = testQueue,
            Credential = new AzureCliCredential(new AzureCliCredentialOptions { ProcessTimeout = TimeSpan.FromSeconds(30) })
        };
    }

    private static string Required(string name, string pattern = null, RegexOptions options = RegexOptions.IgnoreCase)
    {
        var value = Environment.GetEnvironmentVariable(name);
        if (string.IsNullOrWhiteSpace(value) || value != value.Trim() || value.IndexOfAny(new[] { '<', '>', '\r', '\n' }) >= 0)
        {
            throw new InvalidOperationException(
                $"{name} is missing, empty or a placeholder. Run ../scripts/set-dotnet-it-targets.ps1, then scripts/run-azure-it.ps1.");
        }
        if (pattern != null && !Regex.IsMatch(value, pattern, options))
        {
            throw new InvalidOperationException($"{name} has an unsupported format.");
        }
        return value;
    }

    private static string Namespace(string value)
    {
        var name = value.ToLowerInvariant();
        if (name.EndsWith(NamespaceSuffix, StringComparison.Ordinal)) name = name[..^NamespaceSuffix.Length];
        if (!Regex.IsMatch(name, @"^[a-z][a-z0-9-]{4,48}[a-z0-9]$"))
        {
            throw new InvalidOperationException("The Service Bus namespace has an unsupported format.");
        }
        return name + NamespaceSuffix;
    }
}
