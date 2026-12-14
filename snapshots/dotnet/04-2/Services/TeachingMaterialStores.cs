using Azure;
using Azure.Storage.Blobs;
using Azure.Storage.Blobs.Models;

namespace ContosoUniversity.Services
{
    /// <summary>Private-container blob store. No public access and no SAS: the app proxies reads.</summary>
    public class BlobTeachingMaterialStore : ITeachingMaterialStore
    {
        private readonly BlobContainerClient _container;
        public BlobTeachingMaterialStore(BlobContainerClient container) { _container = container; }

        public async Task<string> SaveAsync(int courseId, Stream content, string extension, string contentType, CancellationToken ct = default)
        {
            var path = TeachingMaterialPaths.NewPath(courseId, extension);
            var blob = _container.GetBlobClient(TeachingMaterialPaths.FileName(path));
            await blob.UploadAsync(content, new BlobUploadOptions
            {
                HttpHeaders = new BlobHttpHeaders { ContentType = contentType ?? TeachingMaterialPaths.ContentTypeFor(path) }
            }, ct).ConfigureAwait(false);
            return path;
        }

        public async Task<TeachingMaterialContent> OpenReadAsync(string path, CancellationToken ct = default)
        {
            var name = TeachingMaterialPaths.FileName(path);
            if (name == null) return null;
            try
            {
                var result = await _container.GetBlobClient(name).DownloadStreamingAsync(cancellationToken: ct).ConfigureAwait(false);
                return new TeachingMaterialContent(result.Value.Content,
                    result.Value.Details.ContentType ?? TeachingMaterialPaths.ContentTypeFor(name));
            }
            catch (RequestFailedException ex) when (ex.Status == 404) { return null; }
        }

        public async Task DeleteAsync(string path, CancellationToken ct = default)
        {
            var name = TeachingMaterialPaths.FileName(path);
            if (name == null) return;
            await _container.GetBlobClient(name).DeleteIfExistsAsync(cancellationToken: ct).ConfigureAwait(false);
        }
    }

    /// <summary>Local development fallback (not web-served) used only when BlobStorage:ServiceUri is not configured.</summary>
    public class LocalTeachingMaterialStore : ITeachingMaterialStore
    {
        private readonly string _root;
        public LocalTeachingMaterialStore(string root) { _root = root; Directory.CreateDirectory(_root); }

        public async Task<string> SaveAsync(int courseId, Stream content, string extension, string contentType, CancellationToken ct = default)
        {
            var path = TeachingMaterialPaths.NewPath(courseId, extension);
            await using var fs = new FileStream(Path.Combine(_root, TeachingMaterialPaths.FileName(path)), FileMode.Create);
            await content.CopyToAsync(fs, ct).ConfigureAwait(false);
            return path;
        }

        public Task<TeachingMaterialContent> OpenReadAsync(string path, CancellationToken ct = default)
        {
            var name = TeachingMaterialPaths.FileName(path);
            var full = name == null ? null : Path.Combine(_root, name);
            if (full == null || !File.Exists(full)) return Task.FromResult<TeachingMaterialContent>(null);
            return Task.FromResult(new TeachingMaterialContent(new FileStream(full, FileMode.Open, FileAccess.Read), TeachingMaterialPaths.ContentTypeFor(name)));
        }

        public Task DeleteAsync(string path, CancellationToken ct = default)
        {
            var name = TeachingMaterialPaths.FileName(path);
            if (name != null) { var full = Path.Combine(_root, name); if (File.Exists(full)) File.Delete(full); }
            return Task.CompletedTask;
        }
    }
}
