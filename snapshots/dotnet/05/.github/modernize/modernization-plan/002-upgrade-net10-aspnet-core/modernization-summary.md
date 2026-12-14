# Modernization Summary - 002-upgrade-net10-aspnet-core

finalStatus: success
successCriteriaStatus:
  passBuild: true
  passUnitTests: true

## Summary
ContosoUniversity was converted from a .NET Framework 4.8 classic project (ASP.NET MVC 5, packages.config) to an SDK-style `Microsoft.NET.Sdk.Web` project targeting net10.0 (ASP.NET Core MVC).

- Tools: .NET SDK 10.0.405 (pinned via `dotnet/global.json`, rollForward latestFeature). Build `dotnet build ContosoUniversity.sln -warnaserror`: exit 0, 0 warnings/0 errors. `dotnet test`: exit 0, **45 passed, 0 failed, 0 skipped (45 total)**.
- Startup: Global.asax/RouteConfig/FilterConfig/BundleConfig replaced by `Program.cs` (controllers+views, default route `{controller=Home}/{action=Index}/{id?}`, static files for /Content, /Scripts, /Uploads, DI for DbContext and notifications, DbInitializer on start, PascalCase JSON preserved). Bundles replaced by explicit script/link tags in views. Web.config -> `appsettings.json` (same LocalDB connection string).
- Controllers: DI-based (SchoolContext, INotificationService, IWebHostEnvironment); IActionResult, Bind attribute syntax, IFormFile uploads saved under ContentRoot/Uploads, TryUpdateModelAsync for instructor edit. Razor views kept; added `_ViewImports.cshtml`, Error view uses ErrorViewModel.
- EF Core 3.1.32 -> 10.0.16 (Microsoft.EntityFrameworkCore.SqlServer only). Removed Microsoft.Data.SqlClient 2.1.4 direct ref, binding redirects, System.Messaging, Newtonsoft.Json, WebGrease/Antlr, etc. TPH Person discriminator, CourseAssignment composite key, Instructor-OfficeAssignment one-to-one, money/datetime2 mappings and RowVersion concurrency token verified by tests. Rationale: latest stable 10.0.x servicing release (security/compat with net10.0).
- Notifications: Windows-only MSMQ replaced by temporary in-process `NotificationService : INotificationService` (ConcurrentQueue); Azure replacement planned in a later task. LocalDB connection string unchanged.
- Fix: RangeAttribute date limits made culture-invariant (ISO strings) for Student/Instructor (otherwise client-side adapter crashed on invariant cultures).
- Tests: new project `ContosoUniversity.Tests` (xUnit 2.9.3, Microsoft.NET.Test.Sdk 17.14.1, EF InMemory 10.0.16, Mvc.Testing 10.0.16): controller unit tests (CRUD, sort/search/paging, uploads, notifications), model/EF metadata tests, service tests, and WebApplicationFactory integration tests (pages render, static files, antiforgery POST).

## Changed files
- Added: ContosoUniversity.csproj (rewritten SDK-style), Program.cs, appsettings.json, global.json, Views/_ViewImports.cshtml, Services/INotificationService.cs, ContosoUniversity.Tests/*, ContosoUniversity.sln (updated).
- Modified: Controllers/*, Services/NotificationService.cs, Models/Student.cs, Models/Instructor.cs, Views/Shared/_Layout.cshtml, Views/Shared/Error.cshtml, Views/*/(jqueryval script tags).
- Removed: Global.asax(.cs), App_Start/*, Web.config (+Debug/Release, Views/Web.config), packages.config, Properties/AssemblyInfo.cs, Data/SchoolContextFactory.cs, Services/LoggingService.cs (empty).
