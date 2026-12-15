# 008 Containerization (azd local build) — Summary

Status: success

Created: `web/Dockerfile`, `worker/Dockerfile`, `.dockerignore`, `azure.yaml` (all under `java/`).

- Multi-stage builds (build context = `java/`, needed for the parent pom): `eclipse-temurin:25-jdk` (GA) → `eclipse-temurin:25-jre`.
- Runs as non-root UID 10001; no secrets baked in (config via env vars).
- web: `EXPOSE 8080`, HEALTHCHECK = TCP connect to 8080 (the app has no actuator endpoint).
- worker: headless Service Bus consumer, no HTTP port; HEALTHCHECK = process check. Note: `infra/main.bicep` sets targetPort 8080 for the worker, which does not listen — consider reviewing ingress/probes for it.
- `azure.yaml`: services web/worker, host containerapp, language java, docker build with `context: ../`, `remoteBuild: false`.
- Validation: local `docker build` succeeded for both (tags `assets-web:local`, `assets-worker:local`); verified non-root UID. No push, no `azd up/deploy`, no remote build. Not committed; tasks.json untouched.
