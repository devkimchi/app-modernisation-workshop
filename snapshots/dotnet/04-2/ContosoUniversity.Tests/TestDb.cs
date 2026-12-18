using ContosoUniversity.Data;
using ContosoUniversity.Models;
using Microsoft.EntityFrameworkCore;

namespace ContosoUniversity.Tests;

internal static class TestDb
{
    public static SchoolContext Create(bool seed = true)
    {
        var options = new DbContextOptionsBuilder<SchoolContext>()
            .UseInMemoryDatabase("db-" + Guid.NewGuid())
            .Options;
        var ctx = new SchoolContext(options);
        if (seed) Seed(ctx);
        return ctx;
    }

    public static void Seed(SchoolContext ctx)
    {
        var instructor = new Instructor { ID = 100, LastName = "Abercrombie", FirstMidName = "Kim", HireDate = new DateTime(1995, 3, 11) };
        ctx.Instructors.Add(instructor);
        ctx.Departments.Add(new Department { DepartmentID = 1, Name = "English", Budget = 350000, StartDate = new DateTime(2007, 9, 1), InstructorID = 100 });
        ctx.Courses.AddRange(
            new Course { CourseID = 1050, Title = "Chemistry", Credits = 3, DepartmentID = 1 },
            new Course { CourseID = 4022, Title = "Microeconomics", Credits = 3, DepartmentID = 1 });
        ctx.CourseAssignments.Add(new CourseAssignment { InstructorID = 100, CourseID = 1050 });
        for (int i = 1; i <= 12; i++)
        {
            ctx.Students.Add(new Student
            {
                ID = i,
                LastName = "Student" + i.ToString("00"),
                FirstMidName = i % 2 == 0 ? "Even" : "Odd",
                EnrollmentDate = new DateTime(2010, 1, 1).AddYears(i)
            });
        }
        ctx.Enrollments.Add(new Enrollment { CourseID = 1050, StudentID = 1, Grade = Grade.A });
        ctx.SaveChanges();
    }
}
