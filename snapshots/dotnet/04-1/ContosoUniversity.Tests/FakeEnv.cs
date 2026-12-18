using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.FileProviders;

namespace ContosoUniversity.Tests;

internal sealed class FakeEnv : IWebHostEnvironment
{
    public FakeEnv()
    {
        ContentRootPath = Path.Combine(Path.GetTempPath(), "contoso-" + Guid.NewGuid());
        Directory.CreateDirectory(ContentRootPath);
        WebRootPath = ContentRootPath;
        ContentRootFileProvider = new NullFileProvider();
        WebRootFileProvider = new NullFileProvider();
    }
    public string ApplicationName { get; set; } = "Test";
    public IFileProvider WebRootFileProvider { get; set; }
    public string WebRootPath { get; set; }
    public string EnvironmentName { get; set; } = "Development";
    public string ContentRootPath { get; set; }
    public IFileProvider ContentRootFileProvider { get; set; }
}
