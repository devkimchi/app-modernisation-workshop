# Contoso University 배포 절차 (Azure Container Apps, azd)

> **승인 문구 (필수):** 아래 `azd provision` 단계는 Azure 구독에 리소스(Resource Group, Container Apps 환경, ACR, Azure SQL, Service Bus, Storage 등)를 **새로 생성하며 비용이 발생**합니다.
> 진행자(참가자)가 대상 구독/리전/환경 이름을 확인하고 **"Azure 리소스 생성을 승인합니다"** 라고 명시적으로 동의한 후에만 실행하세요. 승인 전에는 `azd provision --preview` 까지만 허용됩니다.

사전 조건: Docker Desktop 실행 중, `azd`, `az` CLI 설치, PowerShell, 작업 폴더 `dotnet/`.
이미지는 **로컬 Docker로 빌드**합니다 (`azure.yaml`의 `remoteBuild: false`; ACR Tasks / `az acr build` 사용 안 함).

## 1. 인증
```powershell
# 앱 루트(dotnet/)에서 실행합니다.
azd auth login
az login
```

## 2. 환경 선택/생성
```powershell
azd env new contoso-dev          # 기존 환경이면: azd env select contoso-dev
azd env set AZURE_SUBSCRIPTION_ID <구독-ID>
azd env set AZURE_LOCATION koreacentral
# Azure SQL Entra 관리자 (본인 또는 그룹)
azd env set SQL_ADMIN_LOGIN <UPN-또는-그룹명>
azd env set SQL_ADMIN_OBJECT_ID <Entra-objectId>
azd env set SQL_ADMIN_PRINCIPAL_TYPE User    # 그룹이면 Group
```

## 3. 리소스 생성 (승인 필요)
```powershell
azd provision --preview          # 변경 사항 미리보기 (리소스 생성 없음)
# ↓ 위 승인 문구에 동의한 경우에만
azd provision
```
이후 `db/README.md` 절차로 DB 스키마/시드 및 관리 ID 권한(`grant-managed-identity.sql`)을 적용합니다 (앱은 시작 시 마이그레이션하지 않음).

## 4. 이미지 게시 (로컬 빌드 → ACR push)
```powershell
docker version                   # 로컬 엔진 확인
azd package                      # 로컬 docker build 만 수행 (선택, 사전 검증)
azd publish                      # 이미지를 ACR로 push
```

## 5. 배포
```powershell
azd deploy web                   # Container App 에 새 리비전 배포 (포트 8080, /healthz 프로브)
azd env get-value SERVICE_WEB_URI
curl.exe -i "$(azd env get-value SERVICE_WEB_URI)/healthz"
```

## 롤백
이전 리비전으로 되돌리기: `az containerapp revision list -n <앱> -g <RG>` 후 이전 리비전 활성화. 리소스 삭제는 별도 승인 후 `azd down`.
