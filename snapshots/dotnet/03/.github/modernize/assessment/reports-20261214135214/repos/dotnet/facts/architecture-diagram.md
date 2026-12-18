# Architecture Diagram

ContosoUniversity is a server-rendered ASP.NET MVC application for managing students, courses, instructors, and departments. It persists academic data in SQL Server LocalDB and sends entity-change notifications through a Windows Message Queuing private queue.

## Application Architecture

```mermaid
flowchart TD
    subgraph Client["Client Layer"]
        Browser["Web Browser"]
    end
    subgraph App["Application Layer - ASP.NET MVC 5 on .NET Framework 4.8"]
        Routes["ASP.NET Routing and MVC Controllers"]
        Views["Razor Views and JSON Responses"]
        Uploads["Teaching Material Uploads"]
        Notify["Notification Service"]
    end
    subgraph Data["Data Layer"]
        EF["Entity Framework Core 3.1"]
        LocalDB[("SQL Server LocalDB")]
        Files[("Local File System")]
    end
    subgraph Messaging["Messaging"]
        MSMQ[("Windows Message Queuing")]
    end

    Browser -->|"HTTP requests"| Routes
    Routes -->|"selects view or JSON response"| Views
    Views -->|"HTML and JSON"| Browser
    Routes -->|"CRUD queries"| EF
    EF -->|"SQL operations"| LocalDB
    Routes -->|"save uploaded teaching materials"| Uploads
    Uploads -->|"image files"| Files
    Routes -->|"entity change events"| Notify
    Notify -->|"serialized notification messages"| MSMQ
    Routes -->|"read pending notifications"| MSMQ
```

### Technology Stack Summary

| Layer | Technology | Version | Purpose |
|---|---|---|---|
| Runtime | .NET Framework | 4.8 | Hosts the web application |
| Presentation | ASP.NET MVC | 5.2.9 | Routes HTTP requests to controllers and renders views |
| View rendering | ASP.NET Razor | 3.2.9 | Renders server-side HTML |
| Data access | Entity Framework Core with SQL Server provider | 3.1.32 | Maps application entities and issues database queries |
| Database | SQL Server LocalDB | Not specified | Stores academic and notification records |
| Messaging | Windows Message Queuing | Windows component | Carries serialized entity-change notifications |
| UI assets | Bootstrap, jQuery | 5.3.3, 3.7.1 | Provides client-side styling and interactions |
| Serialization | Newtonsoft.Json | 13.0.3 | Serializes notification messages for the queue |

### Data Storage & External Services

Academic and notification data use SQL Server LocalDB configured through `DefaultConnection` in `Web.config`. Teaching-material images are stored under the application's local `Uploads/TeachingMaterials` directory. Entity-change notifications are serialized as JSON and sent to a configured MSMQ private queue; the notifications controller reads queued messages and returns them as JSON. No external HTTP API or remote cache is configured in the inspected application settings.

### Key Architectural Decisions

- ASP.NET MVC controllers handle requests and use a shared base controller that creates an EF Core `SchoolContext` through `SchoolContextFactory`; the context is not registered through dependency injection.
- EF Core maps `Student` and `Instructor` to the `Person` table using table-per-hierarchy inheritance, with relationship mappings for course assignments and instructor office assignments.
- Notifications use MSMQ separately from the relational database, while the dashboard retrieves pending messages through a controller endpoint.

## Component Relationships

```mermaid
flowchart LR
    subgraph Presentation["Presentation"]
        AcademicControllers["Students, Courses, Instructors, and Departments Controllers"]
        HomeController["HomeController"]
        NotificationsController["NotificationsController"]
        RazorViews["Razor Views"]
    end
    subgraph Business["Shared Web Logic"]
        BaseController["BaseController"]
        NotificationService["NotificationService"]
    end
    subgraph DataAccess["Data Access"]
        ContextFactory["SchoolContextFactory"]
        SchoolContext["SchoolContext"]
        DomainModels["Academic and Notification Models"]
    end
    subgraph Infrastructure["Infrastructure"]
        Startup["Application Startup and DbInitializer"]
        ErrorFilter["HandleErrorAttribute"]
        SQLStore[("SQL Server LocalDB")]
        MessageQueue[("MSMQ Private Queue")]
        UploadStore[("Teaching Materials Directory")]
    end

    AcademicControllers -->|"inherit shared context and notification behavior"| BaseController
    NotificationsController -->|"inherits shared context and queue service"| BaseController
    HomeController -->|"returns pages"| RazorViews
    AcademicControllers -->|"returns pages"| RazorViews
    NotificationsController -->|"returns dashboard or notification JSON"| RazorViews
    BaseController -->|"creates"| ContextFactory
    ContextFactory -->|"configures"| SchoolContext
    AcademicControllers -->|"queries and saves"| SchoolContext
    SchoolContext -->|"maps"| DomainModels
    SchoolContext -->|"persists via EF Core SQL Server provider"| SQLStore
    Startup -->|"creates context and seeds data"| SchoolContext
    BaseController -->|"sends entity change notifications"| NotificationService
    NotificationsController -->|"reads queued notifications"| NotificationService
    NotificationService -->|"sends and receives messages"| MessageQueue
    AcademicControllers -->|"saves uploaded images"| UploadStore
    ErrorFilter -.->|"handles unhandled MVC errors"| AcademicControllers
    ErrorFilter -.->|"handles unhandled MVC errors"| NotificationsController
```

### Component Inventory

| Component | Layer | Type | Responsibility |
|---|---|---|---|
| StudentsController, CoursesController, InstructorsController, DepartmentsController | Presentation | MVC Controllers | Handle academic record listing, detail, and CRUD requests |
| HomeController | Presentation | MVC Controller | Serves the home, about, and contact pages |
| NotificationsController | Presentation | MVC Controller | Serves the notification dashboard and notification JSON endpoints |
| Razor Views | Presentation | MVC Views | Render server-side pages for the controllers |
| BaseController | Shared Web Logic | MVC Base Controller | Creates the shared data context and exposes notification behavior to derived controllers |
| NotificationService | Shared Web Logic | Service | Serializes entity-change notifications and reads messages from MSMQ |
| SchoolContextFactory | Data Access | Context Factory | Builds EF Core SQL Server options from the configured connection string |
| SchoolContext | Data Access | EF Core DbContext | Defines entity sets and relational mappings |
| Academic and Notification Models | Data Access | Entity and View Models | Represent students, courses, instructors, departments, enrollments, and notifications |
| Application Startup and DbInitializer | Infrastructure | Startup and Seeder | Registers MVC routes, filters, and bundles, then creates and seeds the database |
| HandleErrorAttribute | Infrastructure | MVC Exception Filter | Handles unhandled MVC errors |
| SQL Server LocalDB | Infrastructure | Relational Database | Persists application records |
| MSMQ Private Queue | Infrastructure | Message Queue | Holds serialized entity-change notifications |
| Teaching Materials Directory | Infrastructure | File Storage | Stores uploaded course teaching-material images |
