using System.Net;
using System.Text.RegularExpressions;
using ContosoUniversity.Data;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

namespace ContosoUniversity.Tests;

public class WebFactory : WebApplicationFactory<Program>
{
    private readonly string _db = "web-" + Guid.NewGuid();
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Development");
        builder.ConfigureServices(services =>
        {
            foreach (var d in services.Where(d => d.ServiceType.FullName.Contains("SchoolContext")
                        || d.ServiceType == typeof(DbContextOptions)).ToList())
                services.Remove(d);
            services.AddDbContext<SchoolContext>(o => o.UseInMemoryDatabase(_db));
        });
    }

    protected override IHost CreateHost(IHostBuilder builder)
    {
        var host = base.CreateHost(builder);
        using var scope = host.Services.CreateScope();
        DbInitializer.Initialize(scope.ServiceProvider.GetRequiredService<SchoolContext>());
        return host;
    }
}

public class WebIntegrationTests : IClassFixture<WebFactory>
{
    private readonly WebFactory _factory;
    public WebIntegrationTests(WebFactory f) { _factory = f; }

    [Theory]
    [InlineData("/")]
    [InlineData("/Home/About")]
    [InlineData("/Home/Contact")]
    [InlineData("/Students")]
    [InlineData("/Students?sortOrder=Date&searchString=a")]
    [InlineData("/Students/Create")]
    [InlineData("/Students/Details/1")]
    [InlineData("/Students/Edit/1")]
    [InlineData("/Students/Delete/1")]
    [InlineData("/Courses")]
    [InlineData("/Courses/Create")]
    [InlineData("/Courses/Details/1050")]
    [InlineData("/Instructors")]
    [InlineData("/Instructors/Create")]
    [InlineData("/Departments")]
    [InlineData("/Departments/Create")]
    [InlineData("/Notifications")]
    [InlineData("/Notifications/GetNotifications")]
    public async Task Pages_RenderOk(string url)
    {
        var client = _factory.CreateClient();
        var resp = await client.GetAsync(url);
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
    }

    [Fact]
    public async Task StaticFiles_AreServed()
    {
        var client = _factory.CreateClient();
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/Scripts/jquery-3.4.1.js")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/Content/Site.css")).StatusCode);
    }

    [Fact]
    public async Task AzureItScript_InScriptsFolder_IsNotServed()
    {
        // On Windows scripts/run-azure-it.ps1 lives in the static Scripts folder.
        var root = AppContext.BaseDirectory;
        while (root != null && !File.Exists(Path.Combine(root, "ContosoUniversity.csproj"))) root = Path.GetDirectoryName(root);
        Assert.True(File.Exists(Path.Combine(root, "Scripts", "run-azure-it.ps1")));
        Assert.Equal(HttpStatusCode.NotFound, (await _factory.CreateClient().GetAsync("/Scripts/run-azure-it.ps1")).StatusCode);
    }

    [Fact]
    public async Task Layout_UsesLocalAssetsNotBundles()
    {
        var html = await _factory.CreateClient().GetStringAsync("/");
        Assert.Contains("/Scripts/jquery-3.4.1.js", html);
        Assert.DoesNotContain("bundles/", html);
    }

    [Fact]
    public async Task Students_Create_Post_WithAntiForgery_Redirects_AndListed()
    {
        var client = _factory.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        var page = await client.GetStringAsync("/Students/Create");
        var token = Regex.Match(page, "name=\"__RequestVerificationToken\"[^>]*value=\"([^\"]+)\"").Groups[1].Value;
        Assert.False(string.IsNullOrEmpty(token));
        var resp = await client.PostAsync("/Students/Create", new FormUrlEncodedContent(new Dictionary<string, string>
        {
            ["LastName"] = "Zzyzx",
            ["FirstMidName"] = "Test",
            ["EnrollmentDate"] = "2021-05-05",
            ["__RequestVerificationToken"] = token
        }));
        Assert.Equal(HttpStatusCode.Redirect, resp.StatusCode);
        var list = await client.GetStringAsync("/Students?searchString=Zzyzx");
        Assert.Contains("Zzyzx", list);
    }

    [Fact]
    public async Task Students_Create_Post_WithoutToken_IsRejected()
    {
        var client = _factory.CreateClient();
        var resp = await client.PostAsync("/Students/Create", new FormUrlEncodedContent(new Dictionary<string, string>
        {
            ["LastName"] = "A", ["FirstMidName"] = "B", ["EnrollmentDate"] = "2021-05-05"
        }));
        Assert.Equal(HttpStatusCode.BadRequest, resp.StatusCode);
    }

    [Fact]
    public async Task CourseImageUrl_ChangesWhenImageIsReplaced()
    {
        var client = _factory.CreateClient();
        SetImagePath(4041, "~/Uploads/TeachingMaterials/course_4041_old.png");
        var before = ImageSrc(await client.GetStringAsync("/Courses/Details/4041"));
        SetImagePath(4041, "~/Uploads/TeachingMaterials/course_4041_new.png");
        var after = ImageSrc(await client.GetStringAsync("/Courses/Details/4041"));
        Assert.StartsWith("/Courses/TeachingMaterial/4041?v=", before);
        Assert.NotEqual(before, after);
    }

    private void SetImagePath(int courseId, string path)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<SchoolContext>();
        db.Courses.Find(courseId).TeachingMaterialImagePath = path;
        db.SaveChanges();
    }

    private static string ImageSrc(string html) =>
        Regex.Match(html, "<img src=\"([^\"]*TeachingMaterial[^\"]*)\"").Groups[1].Value;
}

