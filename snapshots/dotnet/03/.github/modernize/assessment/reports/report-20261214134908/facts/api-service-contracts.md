# API & Service Communication Contracts

The application exposes MVC page routes for school management and two JSON notification actions; it has no separate versioned REST API or gateway. Browser requests are handled synchronously by one web application, with notification messages handed to MSMQ for later retrieval.

## Service Catalog

| Service | Port | Category | Purpose |
|---|---|---|---|
| ContosoUniversity web application | Project settings: development port 58801; IIS URL `https://localhost:44300/` (SSL port setting is empty) | Business | Single ASP.NET MVC 5 web application on .NET Framework 4.8; serves Razor pages and JSON notification actions. |

No additional deployable project, Compose service, or Kubernetes service was found. SQL Server LocalDB and MSMQ are external infrastructure dependencies, not application services in this project.

## API Endpoints Inventory

Routes use the default `/{controller}/{action}/{id}` MVC route; `id` is optional. There is no API versioning scheme. The application is primarily a server-rendered MVC site rather than a REST API. Non-POST MVC actions below are intended for page retrieval but do not declare an explicit HTTP-verb attribute.

| Service | Method | Path | Request Type | Response Type |
|---|---|---|---|---|
| HomeController | GET | `/`, `/Home/Index` | None | Razor view |
| HomeController | GET | `/Home/About` | None | Razor view with `EnrollmentDateGroup` collection |
| HomeController | GET | `/Home/Contact`, `/Home/Error`, `/Home/Unauthorized` | None | Razor view |
| StudentsController | GET | `/Students/Index` | Query: `sortOrder`, `currentFilter`, `searchString`, `page` | Razor view with `PaginatedList<Student>` |
| StudentsController | GET | `/Students/Details/{id}`, `/Students/Create`, `/Students/Edit/{id}`, `/Students/Delete/{id}` | Optional route/query `id` where applicable | Razor views using `Student` |
| StudentsController | POST | `/Students/Create`, `/Students/Edit` | Form-bound `Student` | Redirect to `/Students/Index` on success; form view on validation/save failure |
| StudentsController | POST | `/Students/Delete/{id}` | Route/form `id` | Redirect to `/Students/Index` |
| CoursesController | GET | `/Courses/Index`, `/Courses/Details/{id}`, `/Courses/Create`, `/Courses/Edit/{id}`, `/Courses/Delete/{id}` | Optional route/query `id` where applicable | Razor views using `Course` |
| CoursesController | POST | `/Courses/Create`, `/Courses/Edit` | Form-bound `Course`; optional multipart `teachingMaterialImage` | Redirect to `/Courses/Index` on success; form view on validation/upload failure |
| CoursesController | POST | `/Courses/Delete/{id}` | Route/form `id` | Redirect to `/Courses/Index` |
| InstructorsController | GET | `/Instructors/Index`, `/Instructors/Details/{id}`, `/Instructors/Create`, `/Instructors/Edit/{id}`, `/Instructors/Delete/{id}` | Query: `id`, `courseID` for Index; optional `id` for other applicable actions | Razor views using `Instructor` or `InstructorIndexData` |
| InstructorsController | POST | `/Instructors/Create`, `/Instructors/Edit` | Form-bound `Instructor` or route/query `id`; optional `selectedCourses[]` | Redirect to `/Instructors/Index` on success; form view on validation/save failure |
| InstructorsController | POST | `/Instructors/Delete/{id}` | Route/form `id` | Redirect to `/Instructors/Index` |
| DepartmentsController | GET | `/Departments/Index`, `/Departments/Details/{id}`, `/Departments/Create`, `/Departments/Edit/{id}`, `/Departments/Delete/{id}` | Optional route/query `id` where applicable | Razor views using `Department` |
| DepartmentsController | POST | `/Departments/Create`, `/Departments/Edit` | Form-bound `Department` | Redirect to `/Departments/Index` on success; form view on validation/save or concurrency failure |
| DepartmentsController | POST | `/Departments/Delete/{id}` | Route/form `id` | Redirect to `/Departments/Index` |
| NotificationsController | GET | `/Notifications/GetNotifications` | None | JSON `{ success, notifications, count }`; returns at most 10 `Notification` items |
| NotificationsController | POST | `/Notifications/MarkAsRead/{id}` or `/Notifications/MarkAsRead?id={id}` | Form/query/route integer `id` | JSON `{ success }`; current implementation does not persist read state |
| NotificationsController | GET | `/Notifications/Index` | None | Notification dashboard Razor view |

Successful form writes generally use the Post/Redirect/Get pattern. Missing required IDs can return HTTP 400, and some lookups return HTTP 404; other lookups use `Single()` and may fail if no row matches. Validation failures re-render the form. The notification JSON actions return success/error objects rather than setting distinct HTTP status codes. Controller comments call the notification routes `/api/notifications`, but no such route prefix is configured; the effective paths follow the default MVC route shown above. Write actions use `[HttpPost]` and anti-forgery validation.

## Management & Observability Endpoints

| Service | Endpoint | Custom Metrics (if any) |
|---|---|---|
| ContosoUniversity web application | None found; no health-check, metrics, or management route is configured | None found |

No Swagger/OpenAPI UI, Actuator-style endpoint, or custom metric registration was found.

## DTOs & Contracts

There are no dedicated API DTO classes. MVC forms bind directly to mutable domain entities: `Student`, `Course`, `Instructor`, and `Department` are request models for create/edit actions and are also passed to Razor views as response models. `Person` is the base class for `Student` and `Instructor`. `Enrollment`, `CourseAssignment`, and `OfficeAssignment` appear as related domain data in views; they are not independent API resources in the controllers.

`InstructorIndexData`, `AssignedCourseData`, `EnrollmentDateGroup`, and `PaginatedList<T>` are server-rendered view models, not gateway aggregation DTOs. `Notification` is serialized as the queue message and is returned by the notification JSON action inside an anonymous response wrapper. These classes are mutable; no immutable record-style contract types were found. MVC `JsonResult` uses the framework serializer, while queue payloads use Newtonsoft.Json. No OpenAPI/Swagger specification, protobuf schema, GraphQL schema, or custom MVC JSON serializer configuration was found.

## Communication Patterns

- **Synchronous requests:** Browser-to-MVC communication uses HTTP. Controllers directly query or update `SchoolContext` through EF Core and SQL Server; there are no inter-service HTTP, gRPC, or gateway calls.
- **Asynchronous messaging:** After a successful create/update/delete, controllers call `NotificationService`, which serializes a `Notification` and sends it to MSMQ. Enqueueing is initiated synchronously during the request, while the message is retrieved later by `GET /Notifications/GetNotifications`. There is no independent queue consumer. The endpoint drains up to 10 messages; `Receive` waits up to one second for each read. `MarkAsRead` currently performs no persistence.
- **Resilience:** No retry, circuit breaker, bulkhead, or fallback policy was found for database or HTTP calls. Notification send failures are logged and swallowed so they do not undo the saved entity; receive errors are converted to `null` by the service, which can make a queue read failure appear as an empty successful result.
- **Discovery and gateway:** No service discovery, client-side load balancing, API gateway, or gateway aggregation is present. Application logic and data composition occur in-process through controller queries and view models.
- **Startup dependency:** `Application_Start` synchronously opens the configured SQL Server LocalDB context and initializes seed data before normal request handling. Each controller's base class also constructs `NotificationService`, which checks for or creates its queue.
- **Security:** No application-level authentication or authorization attributes/checks were found; the global authorization filter is commented out. The project configures IIS Express with Windows authentication enabled and anonymous authentication disabled, so effective authentication depends on the hosting configuration. HTTPS is listed as the IIS Express development URL, but no application-level TLS enforcement or production TLS configuration was found.

## Service Technology Matrix

| Service | Web | Data Access |
|---|---|---|
| ContosoUniversity web application | ASP.NET MVC 5, Razor views; JSON `JsonResult` actions | EF Core 3.1 with SQL Server provider |

No service uses discovery, gateway functionality, health/Actuator endpoints, a caching layer, or metrics export.

## Service Communication Sequence

```mermaid
sequenceDiagram
    participant Client
    participant App as "ContosoUniversity"
    participant DB as "SQL Server LocalDB"
    participant Queue as "MSMQ"

    Client->>App: GET /Students/Create
    App-->>Client: Student form
    Client->>App: POST /Students/Create with Student
    App->>DB: SaveChanges
    alt Database save succeeds
        DB-->>App: Saved Student and ID
        App->>Queue: Serialize and enqueue Notification
        Note over App,Queue: Enqueue happens before the HTTP response; later retrieval is separate
        App-->>Client: 302 redirect to /Students/Index
    else Database save fails
        DB-->>App: Save error
        App-->>Client: Student form with error
    end
    Client->>App: GET /Notifications/GetNotifications
    App->>Queue: Receive up to 10 messages; 1 second timeout per read
    Queue-->>App: Notification messages or no message
    App-->>Client: JSON success, notifications, and count
```
