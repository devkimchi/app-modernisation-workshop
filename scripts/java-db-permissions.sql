\echo 'Checking database, session and effective application permissions'
SELECT current_database(), session_user, current_user;
\du
\dt
\dp

SELECT role_name,
       has_database_privilege(role_name, :'database_name', 'CONNECT') AS can_connect,
       has_schema_privilege(role_name, 'public', 'USAGE') AS can_use,
       has_schema_privilege(role_name, 'public', 'CREATE') AS can_create
FROM (VALUES (:'web_identity_name'), (:'worker_identity_name')) AS apps(role_name);

SELECT current_database() = :'database_name'
       AND bool_and(has_database_privilege(role_name, :'database_name', 'CONNECT')
                    AND has_schema_privilege(role_name, 'public', 'USAGE')
                    AND NOT has_schema_privilege(role_name, 'public', 'CREATE')) AS valid
FROM (VALUES (:'web_identity_name'), (:'worker_identity_name')) AS apps(role_name)
\gset roles_
\if :roles_valid
\else
    DO $check$ BEGIN
        RAISE EXCEPTION 'Database, CONNECT, USAGE or schema CREATE permissions differ from the workshop contract.';
    END; $check$;
\endif

\if :verify_schema
    SELECT c.relname AS table_name,
           pg_get_userbyid(c.relowner) AS table_owner,
           apps.role_name,
           has_table_privilege(apps.role_name, c.oid, 'SELECT') AS can_select,
           has_table_privilege(apps.role_name, c.oid, 'INSERT') AS can_insert,
           has_table_privilege(apps.role_name, c.oid, 'UPDATE') AS can_update,
           has_table_privilege(apps.role_name, c.oid, 'DELETE') AS can_delete,
           has_table_privilege(apps.role_name, c.oid, 'TRUNCATE') AS can_truncate,
           has_table_privilege(apps.role_name, c.oid, 'REFERENCES') AS can_reference,
           has_table_privilege(apps.role_name, c.oid, 'TRIGGER') AS can_trigger
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
    CROSS JOIN (VALUES (:'web_identity_name'), (:'worker_identity_name')) AS apps(role_name)
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p')
    ORDER BY c.relname, apps.role_name;

    SELECT count(*) > 0 AND COALESCE(bool_and(
        has_table_privilege(apps.role_name, c.oid, 'SELECT')
        AND has_table_privilege(apps.role_name, c.oid, 'UPDATE')
        AND has_table_privilege(apps.role_name, c.oid, 'INSERT') = apps.is_web
        AND has_table_privilege(apps.role_name, c.oid, 'DELETE') = apps.is_web
        AND NOT has_table_privilege(apps.role_name, c.oid, 'TRUNCATE')
        AND NOT has_table_privilege(apps.role_name, c.oid, 'REFERENCES')
        AND NOT has_table_privilege(apps.role_name, c.oid, 'TRIGGER')
        AND pg_get_userbyid(c.relowner) = current_user), false) AS valid
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
    CROSS JOIN (VALUES (:'web_identity_name', true), (:'worker_identity_name', false)) AS apps(role_name, is_web)
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p')
    \gset tables_
    \if :tables_valid
    \else
        DO $check$ BEGIN
            RAISE EXCEPTION 'Tables in schema public must exist, be owned by the initializing administrator, and allow web SELECT/INSERT/UPDATE/DELETE and worker SELECT/UPDATE only.';
        END; $check$;
    \endif
\endif
