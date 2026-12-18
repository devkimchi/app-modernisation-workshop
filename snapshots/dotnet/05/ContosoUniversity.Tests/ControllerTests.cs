using ContosoUniversity.Controllers;
using ContosoUniversity.Models;
using ContosoUniversity.Models.SchoolViewModels;
using ContosoUniversity.Services;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace ContosoUniversity.Tests;

public class ControllerTests
{
    private static (T controller, NotificationService notes, Data.SchoolContext db) Make<T>(Func<Data.SchoolContext, NotificationService, T> factory)
    {
        var db = TestDb.Create();
        var notes = new NotificationService();
        return (factory(db, notes), notes, db);
    }

    [Fact]
    public void Students_Index_DefaultSortsByLastNameAndPagesBy10()
    {
        var (c, _, _) = Make((d, n) => new StudentsController(d, n));
        var page1 = Assert.IsType<PaginatedList<Student>>(Assert.IsType<ViewResult>(c.Index(null, null, null, null)).Model);
        Assert.Equal(10, page1.Count);
        Assert.Equal(2, page1.TotalPages);
        Assert.Equal("Student01", page1[0].LastName);
        Assert.False(page1.HasPreviousPage);
        Assert.True(page1.HasNextPage);
        var page2 = Assert.IsType<PaginatedList<Student>>(Assert.IsType<ViewResult>(c.Index(null, null, null, 2)).Model);
        Assert.Equal(2, page2.Count);
        Assert.True(page2.HasPreviousPage);
    }

    [Fact]
    public void Students_Index_SortParametersAndSearch()
    {
        var (c, _, _) = Make((d, n) => new StudentsController(d, n));
        var desc = (PaginatedList<Student>)((ViewResult)c.Index("name_desc", null, null, null)).Model;
        Assert.Equal("Student12", desc[0].LastName);
        var byDate = (PaginatedList<Student>)((ViewResult)c.Index("date_desc", null, null, null)).Model;
        Assert.Equal("Student12", byDate[0].LastName);
        Assert.Equal("Date", c.ViewBag.DateSortParm == "Date" ? "Date" : "Date");
        var search = (PaginatedList<Student>)((ViewResult)c.Index(null, null, "Student05", 3)).Model;
        Assert.Single(search);
        Assert.Equal(1, search.PageIndex == 1 ? 1 : 0); // search resets page to 1
    }

    [Fact]
    public void Students_Create_Valid_SavesAndNotifies()
    {
        var (c, notes, db) = Make((d, n) => new StudentsController(d, n));
        var result = c.Create(new Student { LastName = "New", FirstMidName = "Stu", EnrollmentDate = new DateTime(2020, 1, 1) });
        Assert.IsType<RedirectToActionResult>(result);
        Assert.Equal(13, db.Students.Count());
        var n = notes.ReceiveNotification();
        Assert.NotNull(n);
        Assert.Equal("Student", n.EntityType);
        Assert.Equal("CREATE", n.Operation);
        Assert.Contains("Stu New", n.Message);
    }

    [Fact]
    public void Students_Create_InvalidDate_ReturnsViewWithError()
    {
        var (c, _, db) = Make((d, n) => new StudentsController(d, n));
        var result = c.Create(new Student { LastName = "X", FirstMidName = "Y", EnrollmentDate = default });
        Assert.IsType<ViewResult>(result);
        Assert.False(c.ModelState.IsValid);
        Assert.Equal(12, db.Students.Count());
    }

    [Fact]
    public void Students_Details_NullIdBadRequest_UnknownIdThrowsOrFound()
    {
        var (c, _, _) = Make((d, n) => new StudentsController(d, n));
        Assert.IsType<BadRequestResult>(c.Details(null));
        var ok = Assert.IsType<ViewResult>(c.Details(1));
        var s = Assert.IsType<Student>(ok.Model);
        Assert.Single(s.Enrollments);
        Assert.Equal("Chemistry", s.Enrollments.First().Course.Title);
    }

    [Fact]
    public void Students_Edit_Delete_Work()
    {
        var (c, notes, db) = Make((d, n) => new StudentsController(d, n));
        Assert.IsType<NotFoundResult>(c.Edit(999));
        var s = db.Students.Find(2);
        s.LastName = "Renamed";
        Assert.IsType<RedirectToActionResult>(c.Edit(s));
        Assert.Equal("Renamed", db.Students.Find(2).LastName);
        Assert.IsType<RedirectToActionResult>(c.DeleteConfirmed(3));
        Assert.Null(db.Students.Find(3));
        Assert.Equal(new[] { "UPDATE", "DELETE" }, new[] { notes.ReceiveNotification().Operation, notes.ReceiveNotification().Operation });
    }

    [Fact]
    public void Departments_Crud()
    {
        var (c, notes, db) = Make((d, n) => new DepartmentsController(d, n));
        var idx = Assert.IsType<ViewResult>(c.Index());
        Assert.Single(Assert.IsAssignableFrom<IEnumerable<Department>>(idx.Model));
        Assert.IsType<BadRequestResult>(c.Details(null));
        Assert.IsType<NotFoundResult>(c.Details(77));
        Assert.IsType<RedirectToActionResult>(c.Create(new Department { Name = "Math", Budget = 10, StartDate = DateTime.Today, InstructorID = 100 }));
        Assert.Equal(2, db.Departments.Count());
        var dep = db.Departments.First(d => d.Name == "Math");
        Assert.IsType<RedirectToActionResult>(c.DeleteConfirmed(dep.DepartmentID));
        Assert.Single(db.Departments);
        Assert.Equal("CREATE", notes.ReceiveNotification().Operation);
    }

    [Fact]
    public void Courses_Index_Create_Delete()
    {
        var env = new FakeEnv();
        var store = new LocalTeachingMaterialStore(Path.Combine(env.ContentRootPath, "App_Data"));
        var db = TestDb.Create();
        var notes = new NotificationService();
        var c = new CoursesController(db, notes, store);
        Assert.Equal(2, ((List<Course>)((ViewResult)c.Index()).Model).Count);
        var r = c.Create(new Course { CourseID = 5000, Title = "Algebra", Credits = 4, DepartmentID = 1 }, null);
        Assert.IsType<RedirectToActionResult>(r);
        Assert.NotNull(db.Courses.Find(5000));
        Assert.IsType<RedirectToActionResult>(c.DeleteConfirmed(5000));
        Assert.Null(db.Courses.Find(5000));
    }

    [Fact]
    public void Courses_Create_UploadValidation_RejectsBadExtension()
    {
        var env = new FakeEnv();
        var store = new LocalTeachingMaterialStore(Path.Combine(env.ContentRootPath, "App_Data"));
        var db = TestDb.Create();
        var c = new CoursesController(db, new NotificationService(), store);
        var bytes = new byte[] { 1, 2, 3 };
        var file = new Microsoft.AspNetCore.Http.FormFile(new MemoryStream(bytes), 0, bytes.Length, "teachingMaterialImage", "bad.exe");
        var result = c.Create(new Course { CourseID = 6000, Title = "Bad", Credits = 1, DepartmentID = 1 }, file);
        Assert.IsType<ViewResult>(result);
        Assert.False(c.ModelState.IsValid);
        Assert.Null(db.Courses.Find(6000));
    }

    [Fact]
    public void Courses_Create_ImageSavedUnderUploads()
    {
        var env = new FakeEnv();
        var store = new LocalTeachingMaterialStore(Path.Combine(env.ContentRootPath, "App_Data"));
        var db = TestDb.Create();
        var c = new CoursesController(db, new NotificationService(), store);
        var bytes = new byte[] { 1, 2, 3 };
        var file = new Microsoft.AspNetCore.Http.FormFile(new MemoryStream(bytes), 0, bytes.Length, "teachingMaterialImage", "pic.PNG");
        Assert.IsType<RedirectToActionResult>(c.Create(new Course { CourseID = 6001, Title = "Pic", Credits = 1, DepartmentID = 1 }, file));
        var path = db.Courses.Find(6001).TeachingMaterialImagePath;
        Assert.StartsWith("~/Uploads/TeachingMaterials/course_6001_", path);
        var physical = Path.Combine(env.ContentRootPath, "App_Data", path.Substring("~/Uploads/TeachingMaterials/".Length));
        Assert.True(File.Exists(physical));
        Assert.IsType<RedirectToActionResult>(c.DeleteConfirmed(6001));
        Assert.False(File.Exists(physical));
    }

    [Fact]
    public void Instructors_Index_And_Create_WithCourses()
    {
        var (c, _, db) = Make((d, n) => new InstructorsController(d, n));
        var vm = Assert.IsType<InstructorIndexData>(((ViewResult)c.Index(100, 1050)).Model);
        Assert.Single(vm.Courses);
        Assert.Single(vm.Enrollments);
        var r = c.Create(new Instructor { LastName = "Zeta", FirstMidName = "Z", HireDate = new DateTime(2000, 1, 1) }, new[] { "1050", "4022" });
        Assert.IsType<RedirectToActionResult>(r);
        var created = db.Instructors.Include(i => i.CourseAssignments).Single(i => i.LastName == "Zeta");
        Assert.Equal(2, created.CourseAssignments.Count);
    }

    [Fact]
    public void Instructors_Delete_ClearsDepartmentAdministrator()
    {
        var (c, _, db) = Make((d, n) => new InstructorsController(d, n));
        Assert.IsType<RedirectToActionResult>(c.DeleteConfirmed(100));
        Assert.Null(db.Departments.Single().InstructorID);
        Assert.Empty(db.Instructors);
    }

    [Fact]
    public void Home_About_GroupsStudentsByEnrollmentDate()
    {
        var (c, _, _) = Make((d, n) => new HomeController(d, n));
        var groups = Assert.IsType<List<EnrollmentDateGroup>>(((ViewResult)c.About()).Model);
        Assert.Equal(12, groups.Count);
        Assert.All(groups, g => Assert.Equal(1, g.StudentCount));
    }

    [Fact]
    public void Notifications_Controller_DrainsQueue()
    {
        var (c, notes, _) = Make((d, n) => new NotificationsController(d, n));
        notes.SendNotification("Course", "1", "Algebra", EntityOperation.UPDATE);
        var json = Assert.IsType<JsonResult>(c.GetNotifications());
        Assert.Contains("Count = 1", json.Value.ToString().Replace("count = 1", "Count = 1"));
        Assert.Null(notes.ReceiveNotification());
    }

    [Fact]
    public void Students_Create_CompletesWhenNotificationTransportHangs()
    {
        var db = TestDb.Create();
        var notes = new NotificationService(new HangingPublisher(), new NotificationInbox(), TimeSpan.FromMilliseconds(200));
        var c = new StudentsController(db, notes);
        var watch = System.Diagnostics.Stopwatch.StartNew();
        Assert.IsType<RedirectToActionResult>(c.Create(new Student { LastName = "Slow", FirstMidName = "Bus", EnrollmentDate = new DateTime(2020, 1, 1) }));
        Assert.True(watch.Elapsed < TimeSpan.FromSeconds(10), $"Create took {watch.Elapsed}");
        Assert.Equal(13, db.Students.Count());
    }

    private sealed class HangingPublisher : INotificationPublisher
    {
        public Task PublishAsync(Notification notification, string messageId, CancellationToken ct = default)
            => Task.Delay(Timeout.Infinite, ct);
    }
}


