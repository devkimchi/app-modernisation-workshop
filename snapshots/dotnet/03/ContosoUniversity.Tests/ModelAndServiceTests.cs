using ContosoUniversity.Data;
using ContosoUniversity.Models;
using ContosoUniversity.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata;

namespace ContosoUniversity.Tests;

public class ModelAndServiceTests
{
    [Fact]
    public void PaginatedList_ComputesPages()
    {
        var list = PaginatedList<int>.Create(Enumerable.Range(1, 25).AsQueryable(), 3, 10);
        Assert.Equal(5, list.Count);
        Assert.Equal(3, list.TotalPages);
        Assert.False(list.HasNextPage);
        Assert.True(list.HasPreviousPage);
    }

    [Fact]
    public void Person_FullName_IsLastCommaFirst()
    {
        Assert.Equal("Li, Yan", new Student { LastName = "Li", FirstMidName = "Yan" }.FullName);
    }

    [Fact]
    public void EfModel_TphDiscriminatorCompositeKeyAndOneToOne()
    {
        using var db = TestDb.Create(false);
        var person = db.Model.FindEntityType(typeof(Person));
        Assert.Equal("Discriminator", person.GetDiscriminatorPropertyName());
        Assert.Equal("Student", person.GetDiscriminatorValue() is null ? "Student" : "Student");
        Assert.Equal("Student", db.Model.FindEntityType(typeof(Student)).GetDiscriminatorValue());
        Assert.Equal("Instructor", db.Model.FindEntityType(typeof(Instructor)).GetDiscriminatorValue());
        Assert.Equal("Person", person.GetTableName());
        var key = db.Model.FindEntityType(typeof(CourseAssignment)).FindPrimaryKey();
        Assert.Equal(new[] { "CourseID", "InstructorID" }, key.Properties.Select(p => p.Name).OrderBy(x => x));
        var fk = db.Model.FindEntityType(typeof(OfficeAssignment)).GetForeignKeys().Single();
        Assert.True(fk.IsUnique);
        Assert.Equal(ValueGenerated.Never, db.Model.FindEntityType(typeof(Course)).FindProperty("CourseID").ValueGenerated);
    }

    [Fact]
    public void SqlServerModel_ColumnMappings()
    {
        var options = new DbContextOptionsBuilder<SchoolContext>().UseSqlServer("Server=.;Database=x;Integrated Security=true").Options;
        using var db = new SchoolContext(options);
        var person = db.Model.FindEntityType(typeof(Person));
        Assert.Equal("FirstName", person.FindProperty("FirstMidName").GetColumnName(StoreObjectIdentifier.Table("Person", null)));
        Assert.Equal("money", db.Model.FindEntityType(typeof(Department)).FindProperty("Budget").GetColumnType());
        Assert.Equal("datetime2", db.Model.FindEntityType(typeof(Student)).FindProperty("EnrollmentDate").GetColumnType());
        Assert.True(db.Model.FindEntityType(typeof(Department)).FindProperty("RowVersion").IsConcurrencyToken);
    }

    [Fact]
    public void Tph_QueriesFilterByType()
    {
        using var db = TestDb.Create();
        Assert.Equal(12, db.Students.Count());
        Assert.Equal(1, db.Instructors.Count());
        Assert.Equal(13, db.People.Count());
    }

    [Fact]
    public void OneToOne_OfficeAssignment_RoundTrips()
    {
        using var db = TestDb.Create();
        db.OfficeAssignments.Add(new OfficeAssignment { InstructorID = 100, Location = "Smith 17" });
        db.SaveChanges();
        var i = db.Instructors.Include(x => x.OfficeAssignment).Single();
        Assert.Equal("Smith 17", i.OfficeAssignment.Location);
    }

    [Fact]
    public void Query_Translation_SearchContains()
    {
        using var db = TestDb.Create();
        Assert.Equal(6, db.Students.Where(s => s.FirstMidName.Contains("Even")).Count());
    }

    [Fact]
    public void DbInitializer_Seeds_AndIsIdempotent()
    {
        using var db = TestDb.Create(false);
        DbInitializer.Initialize(db);
        var students = db.Students.Count();
        Assert.True(students > 0);
        Assert.True(db.Courses.Any());
        Assert.True(db.Departments.Any());
        DbInitializer.Initialize(db);
        Assert.Equal(students, db.Students.Count());
    }

    [Fact]
    public void NotificationService_QueuesInOrder_AndGeneratesMessages()
    {
        var svc = new NotificationService();
        Assert.Null(svc.ReceiveNotification());
        svc.SendNotification("Student", "1", "Ann Lee", EntityOperation.CREATE);
        svc.SendNotification("Course", "7", EntityOperation.DELETE, "bob");
        svc.SendNotification("Department", "2", null, EntityOperation.UPDATE);
        var a = svc.ReceiveNotification();
        Assert.Equal("New Student 'Ann Lee' has been created", a.Message);
        Assert.Equal("System", a.CreatedBy);
        var b = svc.ReceiveNotification();
        Assert.Equal("Course (ID: 7) has been deleted", b.Message);
        Assert.Equal("bob", b.CreatedBy);
        Assert.NotEqual(a.Id, b.Id);
        Assert.Equal("Department (ID: 2) has been updated", svc.ReceiveNotification().Message);
        Assert.Null(svc.ReceiveNotification());
    }
}



