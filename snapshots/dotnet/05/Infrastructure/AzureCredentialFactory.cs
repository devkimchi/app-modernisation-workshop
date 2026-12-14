using Azure.Core;
using Azure.Identity;

namespace ContosoUniversity.Infrastructure
{
    /// <summary>
    /// Credential for Service Bus, Blob Storage and Data Protection.
    /// Development: developer sign-in only (Visual Studio, Visual Studio Code, Azure CLI, Azure PowerShell, Azure Developer CLI).
    /// Other environments: managed identity only. The system-assigned identity is used unless AZURE_CLIENT_ID selects
    /// a user-assigned identity; the Azure Container Apps deployment (infra/) sets no AZURE_CLIENT_ID.
    /// </summary>
    public static class AzureCredentialFactory
    {
        public static TokenCredential Create(IHostEnvironment environment, IConfiguration configuration)
        {
            if (environment.IsDevelopment())
            {
                return new DefaultAzureCredential(new DefaultAzureCredentialOptions
                {
                    ExcludeEnvironmentCredential = true,
                    ExcludeWorkloadIdentityCredential = true,
                    ExcludeManagedIdentityCredential = true
                });
            }

            var clientId = configuration["AZURE_CLIENT_ID"];
            return new ManagedIdentityCredential(string.IsNullOrWhiteSpace(clientId)
                ? ManagedIdentityId.SystemAssigned
                : ManagedIdentityId.FromUserAssignedClientId(clientId));
        }
    }
}
