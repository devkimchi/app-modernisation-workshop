namespace ContosoUniversity.Services
{
    public record TeachingMaterialContent(Stream Content, string ContentType);

    /// <summary>
    /// Storage for course teaching-material images. References are logical paths
    /// ("~/Uploads/TeachingMaterials/{file}") kept compatible with existing Course.TeachingMaterialImagePath values.
    /// </summary>
    public interface ITeachingMaterialStore
    {
        Task<string> SaveAsync(int courseId, Stream content, string extension, string contentType, CancellationToken ct = default);
        Task<TeachingMaterialContent> OpenReadAsync(string path, CancellationToken ct = default);
        Task DeleteAsync(string path, CancellationToken ct = default);
    }

    internal static class TeachingMaterialPaths
    {
        public const string Prefix = "~/Uploads/TeachingMaterials/";

        public static string NewPath(int courseId, string extension) =>
            $"{Prefix}course_{courseId}_{Guid.NewGuid()}{extension}";

        /// <summary>Returns the safe file name for a logical path, or null when the path is not a teaching-material path.</summary>
        public static string FileName(string path)
        {
            if (string.IsNullOrEmpty(path) || !path.StartsWith(Prefix, StringComparison.Ordinal)) return null;
            var name = path.Substring(Prefix.Length);
            if (name.Length == 0 || name.IndexOfAny(new[] { '/', '\\' }) >= 0 || name.Contains("..")) return null;
            return name;
        }

        public static string ContentTypeFor(string name) => Path.GetExtension(name).ToLowerInvariant() switch
        {
            ".jpg" or ".jpeg" => "image/jpeg",
            ".png" => "image/png",
            ".gif" => "image/gif",
            ".bmp" => "image/bmp",
            _ => "application/octet-stream"
        };

        /// <summary>Short stable token of a stored path; every upload gets a new path and therefore a new token.</summary>
        public static string Version(string path) => string.IsNullOrEmpty(path)
            ? null
            : Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(path)), 0, 6).ToLowerInvariant();
    }
}
