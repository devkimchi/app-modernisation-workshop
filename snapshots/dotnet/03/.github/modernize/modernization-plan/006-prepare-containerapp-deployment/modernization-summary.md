# 006-prepare-containerapp-deployment — Summary

finalStatus: **success** (준비만 수행; Azure 리소스 생성/이미지 publish/배포/DB 변경 없음)

## Changes
- `Dockerfile` (.NET 10 Linux, multi-stage, non-root, 포트 8080) + `.dockerignore`
- `Program.cs`: `GET /healthz` 추가 (HTTPS redirect 제외 — 프로브는 HTTP)
- `ContosoUniversity.csproj`: `Content Update` → `None Update` (Content/Scripts가 publish 출력에 실제 포함되도록 수정; 기존엔 컨테이너에서 정적 파일 누락)
- `infra/resources.bicep`: Liveness/Readiness 프로브(`/healthz`, containerPort)
- `azure.yaml`: `docker.remoteBuild: false` (로컬 docker 빌드), host `containerapp` 서비스 `web` 유지 (Bicep의 `azd-service-name: web`, `AZURE_CONTAINER_REGISTRY_ENDPOINT` output과 연결 확인)
- `DEPLOY.md`: 한국어 참가자 절차 (azd auth → env → provision(승인 문구) → publish → deploy)

## Verification
- 로컬 `docker build` 성공; Production 모드(더미 SB/Blob 설정)로 실행 시 `/healthz` 200, `/Content/Site.css` 200; 비root 실행.
- `az bicep build infra/main.bicep` 성공. `dotnet test`: 66 통과.
- 테스트 컨테이너/이미지 정리 완료. 커밋 안 함.
- 미검증: `azd provision/publish/deploy` (의도적으로 미실행), 프로브의 실제 Azure 동작.

## Recovery
이전 상태는 `git checkout -- azure.yaml infra Program.cs ContosoUniversity.csproj` 및 신규 파일 삭제로 복원. 참가자 승인 없이 리소스 변경 없음.
