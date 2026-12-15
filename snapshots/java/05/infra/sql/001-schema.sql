-- Schema for entity ImageMetadata (public schema). Idempotent.
-- Column names match Hibernate 7 CamelCaseToUnderscoresNamingStrategy (s3Key -> s3_key, s3Url -> s3_url).
-- Database users and permissions are created separately by ../scripts/initialize-java-db-users and ../scripts/initialize-java-db-schema.
CREATE TABLE IF NOT EXISTS public.image_metadata (
    id             VARCHAR(255) NOT NULL,
    filename       VARCHAR(255),
    content_type   VARCHAR(255),
    size           BIGINT,
    s3_key         VARCHAR(255),
    s3_url         VARCHAR(255),
    thumbnail_key  VARCHAR(255),
    thumbnail_url  VARCHAR(255),
    uploaded_at    TIMESTAMP(6),
    last_modified  TIMESTAMP(6),
    CONSTRAINT image_metadata_pkey PRIMARY KEY (id)
);

CREATE INDEX IF NOT EXISTS idx_image_metadata_s3_key ON public.image_metadata (s3_key);
CREATE INDEX IF NOT EXISTS idx_image_metadata_uploaded_at ON public.image_metadata (uploaded_at);
