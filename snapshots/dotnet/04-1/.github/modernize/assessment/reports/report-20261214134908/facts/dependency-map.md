# Dependency Map

ContosoUniversity targets .NET Framework 4.8 and declares 45 NuGet packages in `packages.config`. The inventory includes application packages and supporting packages recorded by NuGet; `packages.config` does not identify dependency scope.

## Dependencies

```mermaid
flowchart LR
    App["ContosoUniversity"]

    subgraph Web["Web Frameworks"]
        MVC["ASP.NET MVC 5.2.9"]
        Razor["ASP.NET Razor 3.2.9"]
        WebPages["ASP.NET WebPages 3.2.9"]
        Optimization["ASP.NET Web Optimization 1.1.3"]
        WebInfra["Microsoft Web Infrastructure 2.0.1"]
        CodeDom["CodeDom Providers 2.0.1"]
        Bootstrap["Bootstrap 5.3.3"]
        JQuery["jQuery 3.7.1"]
        JQueryValidation["jQuery Validation 1.21.0"]
        Unobtrusive["jQuery Unobtrusive Validation 4.0.0"]
        Modernizr["Modernizr 2.6.2"]
        Antlr["Antlr 3.4.1.9004"]
        WebGrease["WebGrease 1.5.2"]
    end
    subgraph Database["Database and ORM"]
        EFCore["Entity Framework Core 3.1.32"]
        EFAbstractions["EF Core Abstractions 3.1.32"]
        EFAnalyzers["EF Core Analyzers 3.1.32"]
        EFRelational["EF Core Relational 3.1.32"]
        EFSqlServer["EF Core SQL Server 3.1.32"]
        EFTools["EF Core Tools 3.1.32"]
        SqlClient["Microsoft Data SqlClient 2.1.4"]
        SNI["SqlClient SNI Runtime 2.1.1"]
    end
    subgraph Caching["Caching"]
        CacheAbstractions["Caching Abstractions 3.1.32"]
        CacheMemory["Caching Memory 3.1.32"]
    end
    subgraph Logging["Logging"]
        LoggingCore["Extensions Logging 3.1.32"]
        LoggingAbstractions["Extensions Logging Abstractions 3.1.32"]
    end
    subgraph Security["Security"]
        Identity["Microsoft Identity Client 4.21.1"]
    end
    subgraph Observability["Observability"]
        Diagnostics["DiagnosticSource 4.7.1"]
    end
    subgraph Utilities["Utilities"]
        UtilitySet["11 utility and compatibility packages; inventory below"]
        ExtensionsSet["7 Microsoft Extensions packages; inventory below"]
    end

    App -->|"web"| Web
    App -->|"persistence"| Database
    App -->|"caching"| Caching
    App -->|"logging"| Logging
    App -->|"authentication"| Security
    App -->|"diagnostics"| Observability
    App -->|"support"| Utilities
```

### Dependency Summary

| Category | Count | Key Libraries | Notes |
|---|---:|---|---|
| Web Frameworks | 13 | ASP.NET MVC 5.2.9, Razor 3.2.9, WebPages 3.2.9, Web Optimization 1.1.3 | Legacy ASP.NET MVC stack with separate front-end packages and build tooling. |
| Database and ORM | 8 | EF Core 3.1.32, EF Core SQL Server 3.1.32, Microsoft.Data.SqlClient 2.1.4 | Includes EF Core components, tooling, SQL Server provider, and native SNI runtime. |
| Caching | 2 | Microsoft.Extensions.Caching.Memory 3.1.32 | In-process memory caching and abstractions. |
| Logging | 2 | Microsoft.Extensions.Logging 3.1.32 | Microsoft.Extensions logging abstractions and implementation. |
| Security | 1 | Microsoft.Identity.Client 4.21.1 | Microsoft identity client library. |
| Observability | 1 | System.Diagnostics.DiagnosticSource 4.7.1 | Diagnostics instrumentation API. |
| Utilities | 18 | Newtonsoft.Json 13.0.3, NETStandard.Library 2.0.3, Microsoft.Extensions.Configuration 3.1.32 | Includes compatibility/runtime packages and support libraries. Aggregate nodes are expanded below to keep the diagram readable. |
| **Total** | **45** | | |

Utility package inventory: Microsoft.Bcl.AsyncInterfaces 1.1.1, Microsoft.Bcl.HashCode 1.1.1, NETStandard.Library 2.0.3, Newtonsoft.Json 13.0.3, System.Buffers 4.5.1, System.Collections.Immutable 1.7.1, System.ComponentModel.Annotations 4.7.0, System.Memory 4.5.4, System.Numerics.Vectors 4.5.0, System.Runtime.CompilerServices.Unsafe 4.5.3, System.Threading.Tasks.Extensions 4.5.4, Microsoft.Extensions.Configuration 3.1.32, Microsoft.Extensions.Configuration.Abstractions 3.1.32, Microsoft.Extensions.Configuration.Binder 3.1.32, Microsoft.Extensions.DependencyInjection 3.1.32, Microsoft.Extensions.DependencyInjection.Abstractions 3.1.32, Microsoft.Extensions.Options 3.1.32, and Microsoft.Extensions.Primitives 3.1.32.

### Version & Compatibility Risks

The project targets .NET Framework 4.8, while its Entity Framework Core and Microsoft.Extensions packages are from the 3.1 line, which is out of support. EF Core 3.1 also introduces a significant modernization gap to currently supported EF Core releases. The `packages.config` target framework metadata says `net482`, which differs from the project target `v4.8`; confirm this mismatch before changing the target framework or restoring packages.

### Notable Observations

- The package inventory mixes legacy ASP.NET MVC with ASP.NET Core-era EF Core and Microsoft.Extensions packages, increasing framework compatibility and upgrade-planning complexity.
- EF Core Tools is included alongside runtime EF Core packages; it is tooling rather than an application runtime library.
- The project contains both Microsoft.Extensions logging and caching packages, but no separate third-party logging provider is declared.

## Test Dependencies

| Framework | Version | Notes |
|---|---|---|
| None detected | — | No test-scoped packages are identified in the project dependency files. |

Total test-scope dependencies: 0

No test dependencies were detected in the build and package management files examined.
