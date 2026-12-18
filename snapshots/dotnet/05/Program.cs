using Azure.Core;
using Azure.Messaging.ServiceBus;
using Azure.Storage.Blobs;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using ContosoUniversity.Data;
using ContosoUniversity.Infrastructure;
using ContosoUniversity.Services;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllersWithViews()
    .AddJsonOptions(o => o.JsonSerializerOptions.PropertyNamingPolicy = null); // keep PascalCase JSON (notifications.js)

// Azure SQL: Entra authentication from the connection string, no secrets. Active Directory Default locally
// (developer sign-in); Active Directory Managed Identity without User Id in ACA (system-assigned identity).
// Schema/seed are applied out-of-band with the SQL in infra/sql/ (never at app startup).
builder.Services.AddDbContext<SchoolContext>(options =>
    options.UseSqlServer(builder.Configuration.GetConnectionString("DefaultConnection"),
        sql => sql.EnableRetryOnFailure()));

builder.Services.Configure<ServiceBusOptions>(builder.Configuration.GetSection(ServiceBusOptions.Section));
builder.Services.Configure<BlobStorageOptions>(builder.Configuration.GetSection(BlobStorageOptions.Section));

// One credential for Service Bus, Blob Storage and Data Protection: developer sign-in in Development,
// managed identity everywhere else (system-assigned in ACA). Azure SQL authenticates through its connection string.
var azureCredential = AzureCredentialFactory.Create(builder.Environment, builder.Configuration);
builder.Services.AddSingleton<TokenCredential>(azureCredential);

var sbOptions = builder.Configuration.GetSection(ServiceBusOptions.Section).Get<ServiceBusOptions>() ?? new ServiceBusOptions();
var blobOptions = builder.Configuration.GetSection(BlobStorageOptions.Section).Get<BlobStorageOptions>() ?? new BlobStorageOptions();

// Notifications: Azure Service Bus producer + in-app BackgroundService consumer.
// Without ServiceBus:FullyQualifiedNamespace (local dev / tests) an in-process transport is used.
builder.Services.AddSingleton<NotificationInbox>();
if (sbOptions.IsConfigured)
{
    builder.Services.AddSingleton(sp => new ServiceBusClient(sbOptions.FullyQualifiedNamespace, sp.GetRequiredService<TokenCredential>()));
    builder.Services.AddSingleton<INotificationPublisher>(sp =>
        new ServiceBusNotificationPublisher(sp.GetRequiredService<ServiceBusClient>().CreateSender(sbOptions.QueueName)));
    builder.Services.AddSingleton<NotificationMessageHandler>();
    builder.Services.AddHostedService<NotificationConsumer>();
}
else if (!builder.Environment.IsDevelopment())
{
    throw new InvalidOperationException("ServiceBus:FullyQualifiedNamespace must be configured outside Development.");
}
else
{
    builder.Services.AddSingleton<INotificationPublisher, InProcessNotificationPublisher>();
}
builder.Services.AddSingleton<INotificationService>(sp =>
    new NotificationService(sp.GetRequiredService<INotificationPublisher>(), sp.GetRequiredService<NotificationInbox>(),
        TimeSpan.FromSeconds(sbOptions.SendTimeoutSeconds)));

// Teaching materials: private blob container, served through the app.
if (blobOptions.IsConfigured)
{
    builder.Services.AddSingleton<ITeachingMaterialStore>(sp => new BlobTeachingMaterialStore(
        new BlobServiceClient(new Uri(blobOptions.ServiceUri), sp.GetRequiredService<TokenCredential>())
            .GetBlobContainerClient(blobOptions.TeachingMaterialsContainer)));

    // Data Protection keys persisted in a private blob under a fixed application name so all instances share them.
    var keyBlob = new BlobClient(
        new Uri(new Uri(blobOptions.ServiceUri), $"{blobOptions.DataProtectionContainer}/{blobOptions.DataProtectionBlobName}"),
        azureCredential);
    builder.Services.AddDataProtection()
        .SetApplicationName("ContosoUniversity")
        .PersistKeysToAzureBlobStorage(keyBlob);
}
else if (!builder.Environment.IsDevelopment())
{
    throw new InvalidOperationException("BlobStorage:ServiceUri must be configured outside Development.");
}
else
{
    builder.Services.AddSingleton<ITeachingMaterialStore>(sp =>
        new LocalTeachingMaterialStore(Path.Combine(builder.Environment.ContentRootPath, "App_Data", "TeachingMaterials")));
    builder.Services.AddDataProtection().SetApplicationName("ContosoUniversity");
}

var app = builder.Build();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Home/Error");
    app.UseHsts();
    app.UseWhen(ctx => !ctx.Request.Path.StartsWithSegments("/healthz"), b => b.UseHttpsRedirection());
}

// Static content that lived at the web root of the classic project (BundleConfig sources).
// Teaching-material uploads are NOT served statically; they are private and proxied by CoursesController.
foreach (var folder in new[] { "Content", "Scripts" })
{
    var physical = Path.Combine(app.Environment.ContentRootPath, folder);
    Directory.CreateDirectory(physical);
    app.UseStaticFiles(new StaticFileOptions
    {
        FileProvider = new Microsoft.Extensions.FileProviders.PhysicalFileProvider(physical),
        RequestPath = "/" + folder
    });
}
app.UseStaticFiles();

app.UseRouting();

// Liveness/readiness probe: touches no dependencies; HTTPS redirect is skipped for it (probes use plain HTTP).
app.MapGet("/healthz", () => Results.Text("Healthy"));

app.MapControllerRoute(
    name: "Default",
    pattern: "{controller=Home}/{action=Index}/{id?}");

app.Run();

public partial class Program { }
