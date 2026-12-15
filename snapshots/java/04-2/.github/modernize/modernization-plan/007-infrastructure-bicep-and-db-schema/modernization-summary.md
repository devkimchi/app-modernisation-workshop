# 007-infrastructure-bicep-and-db-schema – Summary

Status: success (provision=false; no Azure resources created, no az deployment run).

Created under `java/infra/`: `main.bicep`, `main.parameters.json`, `modules/{monitoring,registry,identity,servicebus,storage,postgres,containerapps-env,containerapp,roles}.bicep`, `sql/001-schema.sql`, `README.md`.

- Resources: Log Analytics, Container Apps env, web/worker Container Apps, ACR (admin disabled), PostgreSQL Flexible Server (Entra-only auth, TLS required, TLS1.2 min), Service Bus + `image-processing` queue (dead-lettering, maxDeliveryCount param, local auth disabled), private Storage + `images` container (no public/shared-key access).
- `identityMode=userAssigned|systemAssigned` (default userAssigned). systemAssigned: apps are created without registry, AcrPull is assigned, then final apps configure the registry.
- ARM roles: ACR=AcrPull; web=SB Data Sender + Blob Data Contributor; worker=SB Data Receiver + Blob Data Contributor. DB principals/grants excluded (handled by workshop scripts).
- `001-schema.sql`: `public.image_metadata` + index, derived from the ImageMetadata entity using Spring naming (`s3key`, `s3url`, etc.). Not compared to live Hibernate DDL output (no local DB run).

Validation: `az bicep build` OK, `az bicep lint` no warnings/errors (after removing an invalid ACR property); forbidden-pattern grep on SQL (CREATE USER/ROLE, GRANT, pgaadauth_, `<...>`, psql variables, password/secret) found none. Both identityMode branches are compiled in one template; neither was deployed or what-if'd. Postgres has a public endpoint with AllowAzureServices firewall rule (Entra + TLS required).
