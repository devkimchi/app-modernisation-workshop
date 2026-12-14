using ContosoUniversity.Models;
using ContosoUniversity.Services;
using Microsoft.AspNetCore.Mvc;

namespace ContosoUniversity.Infrastructure
{
    public static class TeachingMaterialUrlExtensions
    {
        /// <summary>
        /// URL of the teaching-material image proxied by CoursesController. The "v" value changes with each upload,
        /// so a browser does not keep showing a cached copy of the replaced image.
        /// </summary>
        public static string TeachingMaterialUrl(this IUrlHelper url, Course course) =>
            url.Action("TeachingMaterial", "Courses",
                new { id = course.CourseID, v = TeachingMaterialPaths.Version(course.TeachingMaterialImagePath) });
    }
}
