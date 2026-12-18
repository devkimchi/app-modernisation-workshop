SET NOCOUNT ON;
PRINT N'Checking the database, application user, roles and explicit permissions';
DECLARE @name sysname = N'$(identity_name)';
DECLARE @sid varbinary(16) = CAST(CAST(N'$(identity_client_id)' AS uniqueidentifier) AS varbinary(16));
SELECT DB_NAME() AS database_name, SUSER_SNAME() AS login_name;
SELECT p.name AS user_name, p.type_desc, r.name AS role_name
FROM sys.database_principals AS p
LEFT JOIN sys.database_role_members AS m ON m.member_principal_id = p.principal_id
LEFT JOIN sys.database_principals AS r ON r.principal_id = m.role_principal_id
WHERE p.name = @name;
SELECT perm.class_desc, perm.permission_name, perm.state_desc,
       OBJECT_SCHEMA_NAME(perm.major_id) AS schema_name, OBJECT_NAME(perm.major_id) AS object_name
FROM sys.database_permissions AS perm
JOIN sys.database_principals AS p ON p.principal_id = perm.grantee_principal_id
WHERE p.name = @name;
SELECT SCHEMA_NAME(schema_id) AS schema_name, name AS table_name
FROM sys.tables WHERE is_ms_shipped = 0 ORDER BY schema_name, table_name;

IF DB_NAME() <> N'$(database_name)'
    THROW 50010, N'Connected to an unexpected database.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = @name AND type = 'E' AND sid = @sid)
    THROW 50011, N'The application user is missing or is not linked to the expected managed identity.', 1;
IF EXISTS (
        SELECT 1 FROM sys.database_role_members AS m
        JOIN sys.database_principals AS p ON p.principal_id = m.member_principal_id
        JOIN sys.database_principals AS r ON r.principal_id = m.role_principal_id
        WHERE p.name = @name AND r.name NOT IN (N'db_datareader', N'db_datawriter'))
    OR (SELECT COUNT(*) FROM sys.database_role_members AS m
        JOIN sys.database_principals AS p ON p.principal_id = m.member_principal_id
        JOIN sys.database_principals AS r ON r.principal_id = m.role_principal_id
        WHERE p.name = @name AND r.name IN (N'db_datareader', N'db_datawriter')) <> 2
    THROW 50012, N'The application user must be a member of db_datareader and db_datawriter only.', 1;
IF EXISTS (
        SELECT 1 FROM sys.database_permissions AS perm
        JOIN sys.database_principals AS p ON p.principal_id = perm.grantee_principal_id
        WHERE p.name = @name AND NOT (perm.class = 0 AND perm.permission_name = N'CONNECT' AND perm.state = 'G'))
    THROW 50013, N'The application user has explicit permissions other than CONNECT.', 1;
IF EXISTS (SELECT 1 FROM sys.schemas WHERE principal_id = DATABASE_PRINCIPAL_ID(@name))
    THROW 50014, N'The application user must not own a schema.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.tables WHERE is_ms_shipped = 0)
    THROW 50015, N'No application tables were found; run the reviewed schema SQL first.', 1;
PRINT N'Workshop database permission checks passed.';
