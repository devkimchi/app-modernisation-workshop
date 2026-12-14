# Teaching Material Image Upload Feature

This feature allows administrators to upload images for teaching materials (textbooks) associated with courses.

## Features

- **Image Upload**: Upload teaching material images when creating or editing courses
- **File Validation**: Supports JPG, JPEG, PNG, GIF, and BMP formats
- **Size Limits**: Maximum file size of 5MB per image
- **Secure Storage**: Images are stored in a private Azure Blob Storage container (`teaching-materials`) and served through the app
- **Automatic Cleanup**: Images are automatically deleted when courses are removed
- **Unique Filenames**: Each uploaded image gets a unique filename to prevent conflicts

## Usage

### Creating a Course with Teaching Material Image

1. Navigate to the Courses section
2. Click "Create New" (Admin only)
3. Fill in the course details
4. In the "Teaching Material Image" section, click "Choose File"
5. Select an image file (JPG, JPEG, PNG, GIF, or BMP)
6. Click "Create" to save the course

### Editing a Course's Teaching Material Image

1. Navigate to the Courses section
2. Click "Edit" next to the course you want to modify
3. If a teaching material image already exists, it will be displayed
4. To change the image, click "Choose File" and select a new image
5. Click "Save" to update the course

### Viewing Teaching Material Images

- **Course List**: Small thumbnails (50x50px) are displayed in the courses index
- **Course Details**: Full-size images (max 300x300px) are displayed on the course details page
- **Image URL**: Images are served from `/Courses/TeachingMaterial/{id}`; the URL carries a version value that changes with each upload, so a replaced image is shown right away

## Technical Details

### File Storage
- Images are stored as blobs in the private `teaching-materials` container (`BlobStorage:TeachingMaterialsContainer`); there is no public access and no SAS URL
- The app reads each blob with its managed identity and returns it from `/Courses/TeachingMaterial/{id}`
- Blob names follow the pattern: `course_{CourseID}_{GUID}.{extension}`
- The database keeps the logical path `~/Uploads/TeachingMaterials/{file name}`, compatible with existing data
- Old images are automatically deleted when replaced
- In Development without `BlobStorage:ServiceUri`, images are stored in `App_Data/TeachingMaterials` and are not served as static files

### Git Repository Management
- The legacy `/Uploads/TeachingMaterials/` directory is kept with a `.gitkeep` file only for migrating existing images; the app no longer reads it
- Uploaded images are excluded from version control
- Existing images must be uploaded to the `teaching-materials` container with the same file names; this is a separate, manual data migration (no script is provided)

### Database Schema
- New field: `TeachingMaterialImagePath` (VARCHAR(255)) added to the Course table
- Stores the relative path to the uploaded image file

### Security
- File type validation prevents uploading of non-image files
- File size validation prevents uploads larger than 5MB
- Only authenticated users with appropriate roles can upload images

### Authorization
- **Create/Upload**: Admin role required
- **Edit/Upload**: Admin or Teacher role required
- **View**: All authenticated users can view images
- **Delete**: Admin role required (deletes both course and associated image)

## Troubleshooting

### Common Issues

1. **"File too large" error**: Ensure your image is under 5MB
2. **"Invalid file type" error**: Only JPG, JPEG, PNG, GIF, and BMP files are supported
3. **Upload fails**: Check `BlobStorage:ServiceUri`, the `teaching-materials` container and the *Storage Blob Data Contributor* role (in Development without Blob settings, check that `App_Data/TeachingMaterials` is writable)

### Configuration

- The controller rejects files larger than 5MB
- Kestrel's default request body limit (30,000,000 bytes) replaces the `maxRequestLength` and `maxAllowedContentLength` settings of the original app
- Storage settings: `BlobStorage:ServiceUri` and `BlobStorage:TeachingMaterialsContainer`

## Deployment Considerations

### Initial Setup
1. Create the private `teaching-materials` container with the infrastructure (`infra/`)
2. Give the app's managed identity the *Storage Blob Data Contributor* role on the container
3. Upload existing images from the legacy `/Uploads/TeachingMaterials/` directory, if any

### Storage Permissions
The application needs read, write and delete access to the `teaching-materials` container:
- **Azure**: *Storage Blob Data Contributor* for the app's managed identity, scoped to the container
- **Development**: Your developer sign-in needs the same role when `BlobStorage:ServiceUri` is set; otherwise `App_Data/TeachingMaterials` must be writable

### Backup Strategy
Since uploaded images are not in version control, implement a backup strategy:
- Back up the `teaching-materials` container; the infrastructure does not enable blob soft delete or versioning
- Document the restore process for disaster recovery

## Future Enhancements

Potential improvements for this feature:
- Image resizing and optimization
- Multiple image support per course
- Image gallery view
- Bulk upload functionality
- Image metadata support (alt text, captions)
