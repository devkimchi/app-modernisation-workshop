-- Sample data for a new demo database. Runs after 001-schema.sql in ../scripts/initialize-dotnet-db.ps1.
-- Skipped when dbo.Person already has rows. XACT_ABORT rolls the whole transaction back on any error,
-- so a failed run leaves no partial data and can be rerun.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM dbo.Person) BEGIN PRINT 'Already seeded.'; RETURN; END
BEGIN TRAN;
INSERT dbo.Person (LastName, FirstName, Discriminator, EnrollmentDate) VALUES
 (N'Alexander',N'Carson','Student','2010-09-01'),(N'Alonso',N'Meredith','Student','2012-09-01'),
 (N'Anand',N'Arturo','Student','2013-09-01'),(N'Barzdukas',N'Gytis','Student','2012-09-01'),
 (N'Li',N'Yan','Student','2012-09-01'),(N'Justice',N'Peggy','Student','2011-09-01'),
 (N'Norman',N'Laura','Student','2013-09-01'),(N'Olivetto',N'Nino','Student','2005-09-01');
INSERT dbo.Person (LastName, FirstName, Discriminator, HireDate) VALUES
 (N'Abercrombie',N'Kim','Instructor','1995-03-11'),(N'Fakhouri',N'Fadi','Instructor','2002-07-06'),
 (N'Harui',N'Roger','Instructor','1998-07-01'),(N'Kapoor',N'Candace','Instructor','2001-01-15'),
 (N'Zheng',N'Roger','Instructor','2004-02-12');

DECLARE @Abercrombie int=(SELECT ID FROM dbo.Person WHERE LastName=N'Abercrombie'),
        @Fakhouri int=(SELECT ID FROM dbo.Person WHERE LastName=N'Fakhouri'),
        @Harui int=(SELECT ID FROM dbo.Person WHERE LastName=N'Harui'),
        @Kapoor int=(SELECT ID FROM dbo.Person WHERE LastName=N'Kapoor'),
        @Zheng int=(SELECT ID FROM dbo.Person WHERE LastName=N'Zheng');

INSERT dbo.Department (Name, Budget, StartDate, InstructorID) VALUES
 (N'English',350000,'2007-09-01',@Abercrombie),(N'Mathematics',100000,'2007-09-01',@Fakhouri),
 (N'Engineering',350000,'2007-09-01',@Harui),(N'Economics',100000,'2007-09-01',@Kapoor);
DECLARE @Eng int=(SELECT DepartmentID FROM dbo.Department WHERE Name=N'English'),
        @Math int=(SELECT DepartmentID FROM dbo.Department WHERE Name=N'Mathematics'),
        @Engr int=(SELECT DepartmentID FROM dbo.Department WHERE Name=N'Engineering'),
        @Econ int=(SELECT DepartmentID FROM dbo.Department WHERE Name=N'Economics');

INSERT dbo.Course (CourseID, Title, Credits, DepartmentID) VALUES
 (1050,N'Chemistry',3,@Engr),(4022,N'Microeconomics',3,@Econ),(4041,N'Macroeconomics',3,@Econ),
 (1045,N'Calculus',4,@Math),(3141,N'Trigonometry',4,@Math),(2021,N'Composition',3,@Eng),(2042,N'Literature',4,@Eng);

INSERT dbo.OfficeAssignment (InstructorID, Location) VALUES
 (@Fakhouri,N'Smith 17'),(@Harui,N'Gowan 27'),(@Kapoor,N'Thompson 304');

INSERT dbo.CourseAssignment (CourseID, InstructorID) VALUES
 (1050,@Kapoor),(1050,@Harui),(4022,@Zheng),(4041,@Zheng),(1045,@Fakhouri),(3141,@Harui),(2021,@Abercrombie),(2042,@Abercrombie);

-- Grade enum: A=0, B=1, C=2, D=3, F=4
INSERT dbo.Enrollment (StudentID, CourseID, Grade)
SELECT p.ID, v.CourseID, v.Grade FROM (VALUES
 (N'Alexander',1050,0),(N'Alexander',4022,2),(N'Alexander',4041,1),(N'Alonso',1045,1),(N'Alonso',3141,1),
 (N'Alonso',2021,1),(N'Anand',1050,NULL),(N'Anand',4022,1),(N'Barzdukas',1050,1),(N'Li',2021,1),(N'Justice',2042,1)
) AS v(LastName,CourseID,Grade) JOIN dbo.Person p ON p.LastName=v.LastName AND p.Discriminator='Student';
COMMIT;
