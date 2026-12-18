# 004 PostgreSQL -> Azure Database for PostgreSQL Flexible Server (Entra managed identity)

- web/worker pom.xml: added `spring-cloud-azure-starter-jdbc-postgresql` (BOM 7.5.0).
- application.properties (both): env-driven host/db/user (`AZURE_POSTGRESQL_HOST/DATABASE/USERNAME`), `sslmode=verify-full`, `spring.datasource.azure.passwordless-enabled=true`, no password stored, `ddl-auto=validate` (overridable via `SPRING_JPA_HIBERNATE_DDL_AUTO`).
- New application-dev.properties (both): localhost, password from `LOCAL_DB_PASSWORD`, passwordless off, `ddl-auto=update` (local behavior preserved).
- Tests: `DatabaseConfigurationTest` in web and worker (default vs dev profile bindings).
- Entities/repositories unchanged; DB-side role/permissions and data migration are out of scope (ARM/infra).
- Verified: JDK 25 `./mvnw -B clean test` -> BUILD SUCCESS (web 38 tests, worker 28 tests (incl. 2 new each)).
