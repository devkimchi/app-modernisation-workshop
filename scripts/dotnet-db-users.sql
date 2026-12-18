SET NOCOUNT ON;
PRINT N'Creating or verifying the workshop application database user';
DECLARE @name sysname = N'$(identity_name)';
DECLARE @sid varbinary(16) = CAST(CAST(N'$(identity_client_id)' AS uniqueidentifier) AS varbinary(16));
DECLARE @existing varbinary(85);
DECLARE @type char(1);
DECLARE @statement nvarchar(max);
SELECT @existing = sid, @type = type FROM sys.database_principals WHERE name = @name;
IF @existing IS NULL
BEGIN
    -- The client ID maps the user to the managed identity without a Microsoft Graph lookup.
    SET @statement = N'CREATE USER ' + QUOTENAME(@name) + N' WITH SID = ' + CONVERT(nvarchar(64), @sid, 1) + N', TYPE = E;';
    EXEC sys.sp_executesql @statement;
END
ELSE IF @type <> 'E' OR @existing <> @sid
BEGIN
    THROW 50001, N'A database principal with the application identity name exists but is not linked to the expected managed identity.', 1;
END;
IF NOT EXISTS (
    SELECT 1 FROM sys.database_role_members AS m
    JOIN sys.database_principals AS r ON r.principal_id = m.role_principal_id
    JOIN sys.database_principals AS u ON u.principal_id = m.member_principal_id
    WHERE r.name = N'db_datareader' AND u.name = @name)
BEGIN
    SET @statement = N'ALTER ROLE db_datareader ADD MEMBER ' + QUOTENAME(@name) + N';';
    EXEC sys.sp_executesql @statement;
END;
IF NOT EXISTS (
    SELECT 1 FROM sys.database_role_members AS m
    JOIN sys.database_principals AS r ON r.principal_id = m.role_principal_id
    JOIN sys.database_principals AS u ON u.principal_id = m.member_principal_id
    WHERE r.name = N'db_datawriter' AND u.name = @name)
BEGIN
    SET @statement = N'ALTER ROLE db_datawriter ADD MEMBER ' + QUOTENAME(@name) + N';';
    EXEC sys.sp_executesql @statement;
END;
PRINT N'The workshop application database user is ready.';
