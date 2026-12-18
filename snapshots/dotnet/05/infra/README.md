# 인프라 (Bicep)

`azure.yaml`의 `infra.module: main` 설정에 따라 azd가 `main.bicep`을 배포합니다.

| 파일 | 내용 |
| --- | --- |
| `main.bicep` | 구독 범위. 리소스 그룹 `rg-<환경명>`을 만들고 `resources.bicep`을 배포합니다. azd가 쓰는 출력(`AZURE_CONTAINER_REGISTRY_ENDPOINT`, `SERVICE_WEB_NAME`, `SERVICE_WEB_URI` 등)을 정의합니다. |
| `main.bicepparam` | `AZURE_ENV_NAME`, `AZURE_LOCATION`, `SERVICE_WEB_IMAGE_NAME`만 읽습니다. |
| `resources.bicep` | ACR, Log Analytics, Container Apps 환경, Azure SQL, Service Bus, Storage와 역할 할당. 웹 앱을 두 단계로 배포합니다. |
| `web-app.bicep` | 웹 앱 Container App. 두 단계가 이 파일을 같이 사용합니다. |
| `sql/` | DB 초기화 스크립트가 실행하는 테이블과 초기 데이터 SQL([DB 초기화 SQL](sql/README.md)) |

## 웹 앱을 두 단계로 배포하는 이유

웹 앱은 Container App의 시스템 할당 관리 ID로 ACR에서 이미지를 가져옵니다. 이 ID는 Container App을 만들 때 생기므로 AcrPull 역할도 앱을 만든 뒤에만 할당할 수 있습니다. 그런데 Container Apps는 레지스트리 설정을 적용할 때 이 ID로 ACR 토큰을 받을 수 있는지 확인합니다. 앱을 처음 만들 때 레지스트리를 설정하면 토큰 교환이 401로 실패하고, 앱이 `InProgress` 상태로 시간 초과까지 기다립니다.

그래서 `resources.bicep`은 같은 Container App을 `web-app.bicep`으로 두 번 배포합니다.

1. 1단계(`web-app-stage1-identity`): 레지스트리 설정 없이 공개 임시 이미지 `mcr.microsoft.com/dotnet/samples:aspnetapp-10.0`으로 앱을 만들거나 갱신합니다. 이때 시스템 할당 관리 ID가 생깁니다.
2. 역할 할당: 1단계가 출력한 principal ID에 레지스트리의 AcrPull, `notifications` 큐의 Azure Service Bus Data Sender와 Receiver, `teaching-materials`와 `dataprotection` 컨테이너의 Storage Blob Data Contributor를 부여합니다.
3. 2단계(`web-app-stage2-registry`): 역할 할당이 끝난 뒤 ACR 레지스트리(`identity: 'system'`)와 이미지를 설정합니다. 이미지는 `SERVICE_WEB_IMAGE_NAME` 값이 있으면 그 이미지를, 없으면 임시 이미지를 사용합니다.

두 단계는 이미지와 레지스트리 설정만 다릅니다. 수신, 환경 변수, 프로브, 확장 설정과 `azd-service-name: web` 태그는 같습니다. azd 출력은 2단계를 마친 앱을 가리키며 ACR 관리자 계정은 사용하지 않습니다. 첫 프로비저닝에서는 역할 할당이 반영될 때까지 2단계가 몇 분 걸릴 수 있습니다.

## 다시 프로비저닝할 때

배포한 뒤 `azd provision`을 다시 실행하면 1단계가 웹 앱을 잠시 임시 이미지와 레지스트리가 없는 설정으로 바꿉니다. 이어서 2단계가 배포한 이미지(`SERVICE_WEB_IMAGE_NAME`)와 레지스트리를 다시 적용합니다. 이 과정에서 새 수정 버전이 두 번 만들어지고, 그 사이 웹 앱 URL에 임시 샘플 화면이 보일 수 있습니다. 테스트 중에는 다시 프로비저닝하지 말고, 끝난 뒤 배포한 이미지로 돌아왔는지 확인합니다([DEPLOY.md](../DEPLOY.md) 5단계).

웹 앱 역할 할당의 이름은 Container App의 리소스 ID로 정해집니다. Container App만 삭제하고 다시 만들면 principal ID가 바뀌어 같은 이름의 역할 할당을 갱신할 수 없습니다. 이때는 기존 역할 할당을 먼저 삭제합니다.
