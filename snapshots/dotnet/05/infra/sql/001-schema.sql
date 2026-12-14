-- ContosoUniversity tables and indexes (generated from SchoolContext).
-- Runs first in ../scripts/initialize-dotnet-db.ps1, as the Microsoft Entra admin, on a new demo database.
-- Every statement is guarded, so a rerun creates only missing objects and never drops or changes existing ones.
-- The application never creates or alters the schema at startup.
SET NOCOUNT ON;
GO

IF OBJECT_ID(N'dbo.Notification', N'U') IS NULL CREATE TABLE [dbo].[Notification] (
    [Id] int NOT NULL IDENTITY,
    [EntityType] nvarchar(100) NOT NULL,
    [EntityId] nvarchar(50) NOT NULL,
    [Operation] nvarchar(20) NOT NULL,
    [Message] nvarchar(256) NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(100) NULL,
    [IsRead] bit NOT NULL,
    [ReadAt] datetime2 NULL,
    CONSTRAINT [PK_Notification] PRIMARY KEY ([Id])
);
GO


IF OBJECT_ID(N'dbo.Person', N'U') IS NULL CREATE TABLE [dbo].[Person] (
    [ID] int NOT NULL IDENTITY,
    [LastName] nvarchar(50) NOT NULL,
    [FirstName] nvarchar(50) NOT NULL,
    [Discriminator] nvarchar(13) NOT NULL,
    [HireDate] datetime2 NULL,
    [EnrollmentDate] datetime2 NULL,
    CONSTRAINT [PK_Person] PRIMARY KEY ([ID])
);
GO


IF OBJECT_ID(N'dbo.Department', N'U') IS NULL CREATE TABLE [dbo].[Department] (
    [DepartmentID] int NOT NULL IDENTITY,
    [Name] nvarchar(50) NULL,
    [Budget] money NOT NULL,
    [StartDate] datetime2 NOT NULL,
    [InstructorID] int NULL,
    [RowVersion] rowversion NULL,
    CONSTRAINT [PK_Department] PRIMARY KEY ([DepartmentID]),
    CONSTRAINT [FK_Department_Person_InstructorID] FOREIGN KEY ([InstructorID]) REFERENCES [Person] ([ID])
);
GO


IF OBJECT_ID(N'dbo.OfficeAssignment', N'U') IS NULL CREATE TABLE [dbo].[OfficeAssignment] (
    [InstructorID] int NOT NULL,
    [Location] nvarchar(50) NULL,
    CONSTRAINT [PK_OfficeAssignment] PRIMARY KEY ([InstructorID]),
    CONSTRAINT [FK_OfficeAssignment_Person_InstructorID] FOREIGN KEY ([InstructorID]) REFERENCES [Person] ([ID]) ON DELETE CASCADE
);
GO


IF OBJECT_ID(N'dbo.Course', N'U') IS NULL CREATE TABLE [dbo].[Course] (
    [CourseID] int NOT NULL,
    [Title] nvarchar(50) NULL,
    [Credits] int NOT NULL,
    [DepartmentID] int NOT NULL,
    [TeachingMaterialImagePath] nvarchar(255) NULL,
    CONSTRAINT [PK_Course] PRIMARY KEY ([CourseID]),
    CONSTRAINT [FK_Course_Department_DepartmentID] FOREIGN KEY ([DepartmentID]) REFERENCES [Department] ([DepartmentID]) ON DELETE CASCADE
);
GO


IF OBJECT_ID(N'dbo.CourseAssignment', N'U') IS NULL CREATE TABLE [dbo].[CourseAssignment] (
    [InstructorID] int NOT NULL,
    [CourseID] int NOT NULL,
    CONSTRAINT [PK_CourseAssignment] PRIMARY KEY ([CourseID], [InstructorID]),
    CONSTRAINT [FK_CourseAssignment_Course_CourseID] FOREIGN KEY ([CourseID]) REFERENCES [Course] ([CourseID]) ON DELETE CASCADE,
    CONSTRAINT [FK_CourseAssignment_Person_InstructorID] FOREIGN KEY ([InstructorID]) REFERENCES [Person] ([ID]) ON DELETE CASCADE
);
GO


IF OBJECT_ID(N'dbo.Enrollment', N'U') IS NULL CREATE TABLE [dbo].[Enrollment] (
    [EnrollmentID] int NOT NULL IDENTITY,
    [CourseID] int NOT NULL,
    [StudentID] int NOT NULL,
    [Grade] int NULL,
    CONSTRAINT [PK_Enrollment] PRIMARY KEY ([EnrollmentID]),
    CONSTRAINT [FK_Enrollment_Course_CourseID] FOREIGN KEY ([CourseID]) REFERENCES [Course] ([CourseID]) ON DELETE CASCADE,
    CONSTRAINT [FK_Enrollment_Person_StudentID] FOREIGN KEY ([StudentID]) REFERENCES [Person] ([ID]) ON DELETE CASCADE
);
GO


IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Course_DepartmentID' AND object_id = OBJECT_ID(N'dbo.Course')) CREATE INDEX [IX_Course_DepartmentID] ON [dbo].[Course] ([DepartmentID]);
GO


IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CourseAssignment_InstructorID' AND object_id = OBJECT_ID(N'dbo.CourseAssignment')) CREATE INDEX [IX_CourseAssignment_InstructorID] ON [dbo].[CourseAssignment] ([InstructorID]);
GO


IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Department_InstructorID' AND object_id = OBJECT_ID(N'dbo.Department')) CREATE INDEX [IX_Department_InstructorID] ON [dbo].[Department] ([InstructorID]);
GO


IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Enrollment_CourseID' AND object_id = OBJECT_ID(N'dbo.Enrollment')) CREATE INDEX [IX_Enrollment_CourseID] ON [dbo].[Enrollment] ([CourseID]);
GO


IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Enrollment_StudentID' AND object_id = OBJECT_ID(N'dbo.Enrollment')) CREATE INDEX [IX_Enrollment_StudentID] ON [dbo].[Enrollment] ([StudentID]);
GO



