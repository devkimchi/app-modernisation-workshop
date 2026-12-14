# Configuration & Externalized Settings Inventory

The project has a small, file-based configuration surface centered on `Web.config`, with build and dependency settings in the legacy MSBuild project and NuGet package manifest. No environment-specific configuration, external configuration service, or secret-store integration was found.

## Configuration Sources

| Source | Type | Path/Location | Notes |
|---|---|---|---|
| Application configuration | ASP.NET configuration | `Web.config` | Contains the `DefaultConnection` connection string, application settings, ASP.NET request/runtime settings, and assembly binding redirects. |
| View configuration | ASP.NET MVC/Razor configuration | `Views/Web.config` | Configures Razor namespaces, view base types, view request handling, and duplicate `webpages:*` settings. |
| Build configuration | MSBuild project | `ContosoUniversity.csproj` | Defines target framework, Debug/Release properties, IIS Express settings, and project references. |
| Dependency configuration | NuGet package manifest | `packages.config` | Pins package versions for the .NET Framework project. |
| Configuration transforms | MSBuild web.config transforms | `Web.Debug.config`, `Web.Release.config` | Referenced by the project file but not present in the workspace; no transform overrides were available to inventory. |
| Environment launch settings | ASP.NET Core launch settings | `Properties/launchSettings.json` | Not found. |
| External configuration and secret stores | Config server / secret store | Not found | No Azure App Configuration, Key Vault, AWS Secrets Manager, Vault, Consul, or external configuration repository reference was found. |
| Container/orchestrator configuration | Docker / Compose / Kubernetes | Not found | No container environment overrides, resource limits, or deployment health checks were found in this project. |

## Build Profiles

| Profile | Activation | Purpose | Key Dependencies/Plugins |
|---|---|---|---|
| Debug | MSBuild `Configuration=Debug`; default when `Configuration` is unset | Development build with symbols, full debug information, no optimization, and `DEBUG;TRACE` constants. | No profile-specific dependencies or plugins. Output path: `bin\`. |
| Release | MSBuild `Configuration=Release` | Optimized build with symbols and `TRACE` constant. | No profile-specific dependencies or plugins. Output path: `bin\`. |

Both configurations target `AnyCPU` by default. The project targets .NET Framework `v4.8`; `packages.config` records package target framework `net482`.

## Runtime Profiles

| Profile | Activation Method | Config Files | Key Overrides |
|---|---|---|---|
| Default | ASP.NET/IIS configuration; no environment selector is configured in the project | `Web.config`; `Views/Web.config` | `Web.config` supplies the LocalDB connection, app settings, request limits, and compilation setting. No `ASPNETCORE_ENVIRONMENT` or equivalent profile switch was found. |
| Debug transform | Would be selected by a Web Publishing Pipeline Debug configuration | `Web.Debug.config` is referenced by the project but absent | No overrides can be identified. |
| Release transform | Would be selected by a Web Publishing Pipeline Release configuration | `Web.Release.config` is referenced by the project but absent | No overrides can be identified. |

No separate per-environment runtime files or combined profile activation are configured.

## Properties Inventory

### ContosoUniversity web application

| Property Key | Default | Profiles | Source |
|---|---|---|---|
| `connectionStrings:DefaultConnection` | `Data Source=(LocalDb)\MSSQLLocalDB;Initial Catalog=ContosoUniversityNoAuthEFCore;Integrated Security=True;MultipleActiveResultSets=True` | Default; no overrides found | `Web.config` |
| `appSettings:webpages:Version` | `3.0.0.0` | Default; duplicated in `Views/Web.config` | `Web.config`, `Views/Web.config` |
| `appSettings:webpages:Enabled` | `false` | Default; duplicated in `Views/Web.config` | `Web.config`, `Views/Web.config` |
| `appSettings:ClientValidationEnabled` | `true` | Default | `Web.config` |
| `appSettings:UnobtrusiveJavaScriptEnabled` | `true` | Default | `Web.config` |
| `appSettings:NotificationQueuePath` | `.\Private$\ContosoUniversityNotifications` | Default; code fallback uses the same path if this setting is missing | `Web.config`; read through `ConfigurationManager.AppSettings` |
| `system.web:compilation@debug` | `true` | Default; no transform override found | `Web.config` |
| `system.web:compilation@targetFramework` | `4.8` | Default | `Web.config` |
| `system.web:httpRuntime@targetFramework` | `4.8` | Default | `Web.config` |
| `system.web:httpRuntime@maxRequestLength` | `10240` (ASP.NET setting, KB) | Default | `Web.config` |
| `system.web:httpRuntime@executionTimeout` | `3600` (seconds) | Default | `Web.config` |
| `system.webServer:validation@validateIntegratedModeConfiguration` | `false` | Default | `Web.config` |
| `system.webServer:security:requestFiltering:requestLimits@maxAllowedContentLength` | `10485760` (bytes) | Default | `Web.config` |
| `ContosoUniversity.csproj:UseIISExpress` | `true` | Debug and Release | `ContosoUniversity.csproj` |
| `ContosoUniversity.csproj:IISExpressAnonymousAuthentication` | `disabled` | Debug and Release | `ContosoUniversity.csproj` |
| `ContosoUniversity.csproj:IISExpressWindowsAuthentication` | `enabled` | Debug and Release | `ContosoUniversity.csproj` |
| `ContosoUniversity.csproj:DevelopmentServerPort` | `58801` | Visual Studio development server settings | `ContosoUniversity.csproj` |
| `ContosoUniversity.csproj:IISUrl` | `https://localhost:44300/` | Visual Studio/IIS Express settings | `ContosoUniversity.csproj` |
| `Views/Web.config:system.web.webPages.razor:host@factoryType` | `System.Web.Mvc.MvcWebRazorHostFactory`, MVC `3.0.0.0` assembly version | Default | `Views/Web.config` |
| `Views/Web.config:system.web.webPages.razor:pages@pageBaseType` | `System.Web.Mvc.WebViewPage` | Default | `Views/Web.config` |
| `Views/Web.config:system.web:pages@validateRequest` | `false` | Default | `Views/Web.config` |

The configuration also defines assembly binding redirects for ASP.NET MVC/WebPages, Newtonsoft.Json, EF Core and Microsoft.Extensions assemblies. These are version-specific runtime assembly resolution rules in `Web.config`'s `<runtime><assemblyBinding>` section.

## Startup Parameters & Resource Requirements

| Service | JVM/Runtime Options | Memory | Instance Count |
|---|---|---|---|
| ContosoUniversity web application | ASP.NET on .NET Framework 4.8 under IIS/IIS Express; IIS Express is enabled in `ContosoUniversity.csproj`; no JVM or explicit startup command-line options found | Not specified | Not specified |
| LocalDB | No explicit startup parameters found | Not specified | Not specified |
| MSMQ private queue | Queue path is configurable with `NotificationQueuePath`; no process startup parameters found | Not specified | Not specified |

No Docker/Kubernetes resource allocations, CPU limits, scaling settings, or heap settings were found.

## Startup Dependency Chain

1. The ASP.NET application starts under IIS/IIS Express.
2. During `Application_Start`, `Global.asax.cs` initializes the EF Core context and invokes `DbInitializer.Initialize`; the configured SQL Server LocalDB instance and database therefore need to be reachable for application startup to complete.
3. When the notification service is instantiated, it checks for the configured MSMQ private queue and creates it if absent. MSMQ and sufficient Windows queue permissions are required for that operation.

No explicit service wait scripts, readiness probes, health checks, startup retries, or timeout configuration were found.

## Secrets & Sensitive Configuration

| Secret Reference | Type | Storage (masked) |
|---|---|---|
| `connectionStrings:DefaultConnection` | Database connection string; sensitive by configuration convention | `Web.config`; contains LocalDB and Windows Integrated Security settings. No password or credential value is configured. |
| Windows identity used by Integrated Security | Database access identity | Supplied by the hosting process/Windows environment; no username, password, or secret reference is stored in the repository. |

### Secrets Provisioning Workflow

No secrets provisioning workflow, secret manager integration, encrypted configuration, managed identity setup, or deployment-time secret binding was found. The configured database connection uses Windows Integrated Security, so database access depends on the identity under which IIS/IIS Express runs and on the corresponding local SQL Server permissions. Other secret requirements, if any, are not represented in the available project configuration.

## Feature Flags

| Flag Name | Default | Controlled By |
|---|---|---|
| None found | N/A | No feature-flag framework, conditional feature configuration, or application toggle was identified in the project configuration. |

## Framework & Runtime Versions

| Component | Version | Source |
|---|---|---|
| .NET Framework target | 4.8 (`v4.8`) | `ContosoUniversity.csproj`, `Web.config` |
| ASP.NET MVC | 5.2.9 | `packages.config`, `Web.config` binding redirect |
| ASP.NET Razor | 3.2.9 package | `packages.config`; Razor view configuration uses assembly version 3.0.0.0 in `Views/Web.config` |
| Entity Framework Core | 3.1.32 | `packages.config`, `Web.config` binding redirects |
| Microsoft.Data.SqlClient | 2.1.4 | `packages.config`, `Web.config` binding redirect |
| Newtonsoft.Json | 13.0.3 | `packages.config`, `Web.config` binding redirect |
| Microsoft.Extensions configuration/dependency injection/logging/options packages | 3.1.32 | `packages.config`, `Web.config` binding redirects |
| MSBuild project format | ToolsVersion 15.0 | `ContosoUniversity.csproj` |
| NuGet package format | `packages.config` | `packages.config` |
| IIS Express | Enabled; version not pinned | `ContosoUniversity.csproj` |

> Note: Some configuration sources or properties could not be fully identified because the referenced web.config transforms are missing and no deployment/environment configuration was present in the workspace.
