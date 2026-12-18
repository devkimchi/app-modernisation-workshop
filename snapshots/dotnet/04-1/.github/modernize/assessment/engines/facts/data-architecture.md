# Data Architecture & Persistence Layer

The application has one EF Core data context with seven database tables and a `Person` inheritance hierarchy stored using table-per-hierarchy (TPH). SQL Server LocalDB is the configured database; notifications are also sent through MSMQ.

## Database Configuration

| Service/Module | DB Type | Profile | Driver | Connection | Migration Tool |
|---|---|---|---|---|---|
| ContosoUniversity (Data) | SQL Server LocalDB | Default; no other database profiles found | Microsoft.EntityFrameworkCore.SqlServer 3.1.32; Microsoft.Data.SqlClient 2.1.4 | `(LocalDb)\MSSQLLocalDB`, database `ContosoUniversityNoAuthEFCore`; integrated security and Multiple Active Result Sets; no explicit pool settings | None detected. `EnsureCreated` creates the schema; no EF migrations or versioned schema scripts found. |

`DbInitializer` seeds students, instructors, departments, courses, office assignments, course assignments, and enrollments at application startup. SQL Server and EF Core provide their default connection pooling behavior; no custom pool configuration was found. The notification queue is a separate MSMQ transport, not a database profile. See `configuration-inventory.md` for the full configuration property inventory.

## Data Ownership per Service

| Service | Tables Owned | ORM Framework | Caching | Notes |
|---|---|---|---|---|
| ContosoUniversity (single application) | `Person` (TPH: Student and Instructor), `Course`, `Department`, `Enrollment`, `CourseAssignment`, `OfficeAssignment`, `Notification` | Entity Framework Core 3.1.32 | None detected | All entities are exposed from one `SchoolContext`. `Notification` is mapped but notification handling sends messages through MSMQ and does not persist them through this DbSet. |

## Entity Model

The EF Core model contains seven database tables; `Student` and `Instructor` share the `Person` table via a discriminator. `Person.FullName` is a computed CLR property and is not stored. `CourseAssignment` uses the composite key `(CourseID, InstructorID)`; `OfficeAssignment.InstructorID` is both its primary key and its foreign key to `Person.ID`.

```mermaid
erDiagram
    %% All entities are owned by the ContosoUniversity application.
    %% Student and Instructor are TPH subtypes in Person, not separate tables.
    Person ||--o{ Enrollment : "enrolls"
    Course ||--o{ Enrollment : "has"
    Department ||--o{ Course : "offers"
    Person o|--o{ Department : "administers"
    Person ||--o| OfficeAssignment : "has office"
    Person ||--o{ CourseAssignment : "teaches"
    Course ||--o{ CourseAssignment : "assigned to"
    Person {
        int ID PK
        string LastName "required max length 50"
        string FirstName "required max length 50"
        string Discriminator
        datetime2 EnrollmentDate "Student subtype required field"
        datetime2 HireDate "Instructor subtype required field"
    }
    Course {
        int CourseID PK
        string Title "length 3 to 50"
        int Credits "range 0 to 5"
        int DepartmentID FK
        string TeachingMaterialImagePath "max length 255"
    }
    Department {
        int DepartmentID PK
        string Name "length 3 to 50"
        decimal Budget
        datetime StartDate
        int InstructorID FK "nullable administrator"
        bytes RowVersion
    }
    Enrollment {
        int EnrollmentID PK
        int CourseID FK
        int StudentID FK
        int Grade "nullable enum"
    }
    CourseAssignment {
        int CourseID PK "also FK to Course"
        int InstructorID PK "also FK to Person"
    }
    OfficeAssignment {
        int InstructorID PK "also FK to Person"
        string Location
    }
    Notification {
        int Id PK
        string EntityType "required max length 100"
        string EntityId "required max length 50"
        string Operation "required max length 20"
        string Message "required max length 256"
        datetime2 CreatedAt "required"
        string CreatedBy "max length 100"
        boolean IsRead
        datetime2 ReadAt
    }
```

`Person` is the persisted base entity; `EnrollmentDate` applies to `Student`, while `HireDate` applies to `Instructor`. `Enrollment.Grade` is nullable. Relationships are represented by EF Core navigation properties and conventions, with `CourseAssignment` and `OfficeAssignment` mappings configured explicitly in `Data/SchoolContext.cs`. Navigation properties are bidirectional for these relationships. There is no explicit transaction scope; EF Core wraps each `SaveChanges` call in a transaction when supported by the provider. The initializer performs multiple `SaveChanges` calls, so seeding is not one atomic transaction.

Entity source files: `Models/Person.cs`, `Models/Student.cs`, `Models/Instructor.cs`, `Models/Course.cs`, `Models/Department.cs`, `Models/Enrollment.cs`, `Models/CourseAssignment.cs`, `Models/OfficeAssignment.cs`, and `Models/Notification.cs`. Context and relationship configuration: `Data/SchoolContext.cs`.

## Key Repository Methods

No repository interfaces or repository classes were found. Controllers query the EF Core `DbSet` properties directly through `SchoolContext`; the following are notable data-access patterns rather than custom repository methods.

| Service | Repository | Notable Methods | Purpose |
|---|---|---|---|
| ContosoUniversity | `SchoolContext` (`Data/SchoolContext.cs`); direct use from `StudentsController` | LINQ `Where`, `OrderBy`/`OrderByDescending`, and `PaginatedList<Student>.Create` (`Controllers/StudentsController.cs`) | Filter students by name, sort by name or enrollment date, and page results. |
| ContosoUniversity | `SchoolContext`; direct use from `InstructorsController` | `Include`/`ThenInclude` over `OfficeAssignment`, `CourseAssignments`, `Course`, and `Department` (`Controllers/InstructorsController.cs`) | Load instructor-related records for course assignment and detail views. |
| ContosoUniversity | `SchoolContext`; direct use from `CoursesController` and `DepartmentsController` | `Include` for related department or administrator (`Controllers/CoursesController.cs`, `Controllers/DepartmentsController.cs`) | Load related department and administrator data. |
| ContosoUniversity | `SchoolContext`; direct use from controllers | `Find`, `Single`, `SingleOrDefault`, and `SaveChanges` | Retrieve records by key or relationship predicate and persist tracked changes. No custom bulk/batch finder or raw SQL query was found. |

## Caching Strategy

No application caching provider, cache API usage, cache annotations, TTL, or eviction policy was found in the data-access code. The EF Core memory-caching package is present as a dependency, but no configured application-level data cache was detected.

## Data Ownership Boundaries

All relational entities are owned by one application and stored through a single `SchoolContext` against the configured SQL Server LocalDB database. No separate service databases or module-specific schemas were found. Controllers access the same context directly; there are no cross-service API reads, database-sharing patterns between independent services, or CQRS read/write stores.

Notification events are sent through MSMQ by `NotificationService`; they are not persisted by that service to the `Notification` DbSet. `Notification` is included in the EF model, but no database write or read for it was found. There is no data aggregation across independent services.

### Data Classification & Sensitivity

| Entity | Sensitive Fields | Classification (PII/PHI/PCI/None) | Controls in Place |
|---|---|---|---|
| Person (Student subtype) | `FirstName`, `LastName`, `EnrollmentDate` | PII; education record | SQL connection uses integrated security. No encryption-at-rest configuration, masking, or field-level access controls were found in the inspected data model/configuration. |
| Person (Instructor subtype) | `FirstName`, `LastName`, `HireDate` | PII | SQL connection uses integrated security. No encryption-at-rest configuration, masking, or field-level access controls were found in the inspected data model/configuration. |
| Enrollment | `StudentID`, `CourseID`, `Grade` | PII-linked education record | No encryption-at-rest configuration, masking, or field-level access controls were found in the inspected data model/configuration. |
| Notification | `CreatedBy`, `Message`, `EntityId` | May contain PII, depending on notification content | Sent through MSMQ; no field-level protection or masking was found. Database persistence is not implemented in the inspected notification flow. |

No PHI or PCI fields were detected in the entity model.
