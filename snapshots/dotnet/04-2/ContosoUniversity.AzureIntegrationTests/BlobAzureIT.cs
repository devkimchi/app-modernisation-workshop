using Azure.Storage.Blobs;
using Azure.Storage.Blobs.Models;
using ContosoUniversity.Services;
using Xunit.Abstractions;

namespace ContosoUniversity.AzureIntegrationTests;

public class BlobAzureIT
{
    // Test blobs get the name course_-1_<GUID>.png; no course uses ID -1.
    private const int TestCourseId = -1;

    // 1x1 PNG image.
    private static readonly byte[] Png = Convert.FromBase64String(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==");

    private readonly ITestOutputHelper _output;

    public BlobAzureIT(ITestOutputHelper output) { _output = output; }

    [Fact]
    public async Task StoresPrivatelyAndReadsThroughAppStore()
    {
        _output.WriteLine($"Azure IT retained blob prefix: course_{TestCourseId}_ (the exact name follows after the upload)");
        var settings = AzureItSettings.Load();
        var container = new BlobContainerClient(new Uri($"{settings.BlobEndpoint}/{settings.BlobContainer}"), settings.Credential);

        var properties = await container.GetPropertiesAsync();
        Assert.True(properties.Value.PublicAccess is null or PublicAccessType.None,
            $"The container allows anonymous access: {properties.Value.PublicAccess}");

        var store = new BlobTeachingMaterialStore(container);
        var path = await store.SaveAsync(TestCourseId, new MemoryStream(Png), ".png", "image/png");
        var blobName = path[(path.LastIndexOf('/') + 1)..];
        _output.WriteLine($"Azure IT retained blob: {settings.BlobContainer}/{blobName}");
        Assert.StartsWith($"~/Uploads/TeachingMaterials/course_{TestCourseId}_", path);

        var read = await store.OpenReadAsync(path);
        Assert.NotNull(read);
        Assert.Equal("image/png", read.ContentType);
        using (var copy = new MemoryStream())
        {
            await using (read.Content)
            {
                await read.Content.CopyToAsync(copy);
            }
            Assert.Equal(Png, copy.ToArray());
        }

        // Anonymous requests are rejected with 401, 403, 404 or 409 depending on the service version and account settings.
        // A connection error fails the test instead of counting as denied access.
        using var anonymous = new HttpClient();
        using var response = await anonymous.GetAsync(container.GetBlobClient(blobName).Uri);
        _output.WriteLine($"Anonymous GET of the test blob: HTTP {(int)response.StatusCode}");
        Assert.Contains((int)response.StatusCode, new[] { 401, 403, 404, 409 });
    }
}
