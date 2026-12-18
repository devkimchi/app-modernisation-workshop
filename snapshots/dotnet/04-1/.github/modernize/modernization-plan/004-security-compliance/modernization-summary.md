# 004-security-compliance summary

- CVE scan (NuGet API, 12 packages incl. transitive top-level): 0 known vulnerabilities; no version changes needed. Reports: cve-report-1.json, final-cve-report.json.
- Secrets: no passwords, keys, SAS or tokens in code/config/Git; appsettings uses `Authentication=Active Directory Default`, `Encrypt=True;TrustServerCertificate=False`.
- Managed identity: SQL, Service Bus, Blob and Data Protection keys all use DefaultAzureCredential.
- Changes: Program.cs adds HSTS + HTTPS redirection outside Development; db/README.md documents DB-internal user (db_datareader/db_datawriter) vs ARM RBAC roles and the init Entra admin.
- Verification: dotnet build succeeded; dotnet test 66/66 passed. Nothing committed; no Azure resources created.
- Follow-up: none for CVEs.
