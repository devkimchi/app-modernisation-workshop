\echo 'Creating or verifying the workshop application principals'
SELECT
    NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = :'web_identity_name') AS create_web,
    NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = :'worker_identity_name') AS create_worker
\gset users_
\if :users_create_web
    SELECT * FROM pg_catalog.pgaadauth_create_principal_with_oid(:'web_identity_name', :'web_identity_object_id', 'service', false, false);
\endif
\if :users_create_worker
    SELECT * FROM pg_catalog.pgaadauth_create_principal_with_oid(:'worker_identity_name', :'worker_identity_object_id', 'service', false, false);
\endif

-- The column names/case of pgaadauth_list_principals differ between documentation and
-- server versions (e.g. rolname/objectid on PostgreSQL 16), so read through JSON keys.
SELECT COALESCE(bool_and(COALESCE(
           lower(COALESCE(to_jsonb(p) ->> 'objectid', to_jsonb(p) ->> 'objectId', to_jsonb(p) ->> 'object_id')) = lower(expected.object_id), false)), false) AS valid
FROM (VALUES (:'web_identity_name', :'web_identity_object_id'),
             (:'worker_identity_name', :'worker_identity_object_id')) AS expected(role_name, object_id)
LEFT JOIN pg_catalog.pgaadauth_list_principals(false) AS p
    ON COALESCE(to_jsonb(p) ->> 'rolname', to_jsonb(p) ->> 'rolename', to_jsonb(p) ->> 'roleName') = expected.role_name
\gset principals_
\if :principals_valid
\else
    DO $check$ BEGIN
        RAISE EXCEPTION 'An application role exists but is not linked to the expected managed identity object ID.';
    END; $check$;
\endif

GRANT CONNECT ON DATABASE :"database_name" TO :"web_identity_name", :"worker_identity_name";
\connect :"database_name"
GRANT USAGE ON SCHEMA public TO :"web_identity_name", :"worker_identity_name";
