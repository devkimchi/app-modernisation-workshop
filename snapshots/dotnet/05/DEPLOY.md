# Contoso University 배포 절차 (Azure Container Apps, azd)

이 앱은 `azd`, Bicep과 로컬 Docker로 Linux Azure Container Apps(ACA)에 배포합니다. 리소스 생성, DB 변경, 이미지 게시와 배포는 참가자가 구독, 리전, 비용, 권한과 네트워크를 확인하고 승인한 뒤 직접 실행합니다. 워크숍에서는 [실습 6: azd로 ACA에 배포하기](../docs/dotnet/06-deploy-aca.md)의 순서를 따릅니다.

## 배포 산출물

| 파일 | 내용 |
| --- | --- |
| `azure.yaml` | `web` 서비스. `language: docker`, `host: containerapp`, 앱 루트의 `Dockerfile`과 빌드 컨텍스트, `platform: linux/amd64`, `remoteBuild: false`. 훅은 없습니다. |
| `Dockerfile` | .NET 10 SDK 이미지로 게시하고 ASP.NET Core 10 Linux 이미지에서 root가 아닌 사용자로 실행합니다. 수신 포트는 `ASPNETCORE_HTTP_PORTS=8080`입니다. |
| `infra/main.bicep`, `infra/resources.bicep` | 구독 범위로 배포하며 리소스 그룹 `rg-<환경명>`과 아래 리소스를 만듭니다. |
| `infra/web-app.bicep` | 웹 앱 Container App. 같은 앱을 두 단계로 배포합니다([인프라 구성](infra/README.md)). |
| `infra/main.bicepparam` | `AZURE_ENV_NAME`, `AZURE_LOCATION`, `SERVICE_WEB_IMAGE_NAME`만 읽습니다. 따로 설정할 azd 값은 없습니다. |
| `infra/sql/` | DB 초기화 스크립트가 실행하는 테이블과 초기 데이터 SQL([DB 초기화 SQL](infra/sql/README.md)) |

이미지 태그는 azd 기본값인 `azd-deploy-<유닉스 시간>`이므로 빌드마다 다릅니다. ACR Tasks, `az acr build`와 원격 빌드는 사용하지 않습니다.

## 리소스와 비용

| 리소스 | 설정 | 비용 메모 |
| --- | --- | --- |
| Container Registry | Basic, 관리자 계정 비활성화 | 일 단위 기본 요금 |
| Log Analytics | PerGB2018, 보존 30일 | 수집량에 따른 요금 |
| Container Apps | 소비형 환경, `web` 0.5 vCPU와 1 GiB, 복제본 0~1개 | 요청이 없으면 복제본이 0개로 줄어 실행 요금이 발생하지 않습니다. |
| Azure SQL Database | 서버리스 `GP_S_Gen5_1`(0.5~1 vCore), 자동 일시 중지 60분, 백업 LRS | 활성 시간의 vCore 요금과 저장소 요금 |
| Service Bus | Standard, 앱 큐 `notifications`, 세션을 사용하는 테스트 큐 `notifications-it` | Basic 계층은 세션을 지원하지 않으므로 Standard의 기본 요금이 발생합니다. |
| Storage | Standard_LRS, 비공개 컨테이너 `teaching-materials`, `dataprotection`, `azure-it` | 저장량과 요청 수에 따른 요금 |
| 웹 앱의 시스템 할당 관리 ID | Container App과 함께 생성, 삭제 | 없음 |

금액은 리전과 사용량에 따라 다르므로 [Azure 가격 계산기](https://azure.microsoft.com/pricing/calculator/)로 확인합니다. 리전별 SKU와 쿼터도 확인합니다.

## 계정과 권한

- `az login`과 `azd auth login`은 같은 사용자 계정으로 로그인합니다. 서비스 주체는 지원하지 않습니다. 같은 환경은 같은 사용자로 프로비저닝합니다.
- 프로비저닝하는 사용자는 구독에서 리소스 그룹과 역할 할당을 만들 수 있어야 합니다(Owner, 또는 Contributor와 Role Based Access Control Administrator).
- Bicep은 `deployer()`로 프로비저닝하는 사용자를 찾아 다음 권한을 줍니다.
  - Azure SQL 서버의 Microsoft Entra 관리자(Entra 전용 인증). DB 초기화에 사용합니다.
  - 테스트 컨테이너 `azure-it`의 Storage Blob Data Contributor, 테스트 큐 `notifications-it`의 Azure Service Bus Data Sender와 Azure Service Bus Data Receiver. 통합 테스트에만 사용합니다.
- 이미지 푸시(`azd deploy`)에는 레지스트리의 AcrPush, Owner 또는 Contributor가 필요합니다. 레지스트리를 ABAC 저장소 권한 모드로 바꾸면 Container Registry Repository Writer가 필요합니다.
- 웹 앱은 별도 ID 리소스 없이 Container App의 시스템 할당 관리 ID를 사용하며 `AZURE_CLIENT_ID`를 설정하지 않습니다. 이 ID는 레지스트리의 AcrPull, `notifications` 큐의 Sender와 Receiver, `teaching-materials`와 `dataprotection` 컨테이너의 Storage Blob Data Contributor만 받습니다. DB 권한은 DB 초기화 스크립트가 Container App 이름으로 DB 사용자를 만들어 `db_datareader`, `db_datawriter`로 부여합니다.

## 네트워크

- Azure SQL은 공개 네트워크를 사용합니다. Bicep의 `AllowAllWindowsAzureIps` 규칙(시작과 끝 IP `0.0.0.0`)은 ACA의 DB 연결을 위한 것입니다. 이 규칙은 이 환경뿐 아니라 **다른 구독과 테넌트의 Azure 서비스**에도 네트워크 접근을 허용합니다. 인증은 Entra 전용입니다.
- ACA 소비형 환경의 송신 IP는 고정되지 않습니다. ACA 수신 IP를 방화벽에 등록하지 마세요. 허용 범위를 줄이려면 VNet 통합 환경과 NAT Gateway 또는 사설 엔드포인트가 필요하며 추가 비용이 발생합니다.
- 로컬 PC에서 DB를 초기화하거나 통합 테스트를 실행하려면 공인 IPv4 하나를 서버 방화벽에 등록하고 TCP 1433 송신을 허용해야 합니다.
- Blob과 Service Bus는 공개 엔드포인트에 Entra 인증으로 연결합니다(HTTPS 443, AMQP 5671). 공유 키와 로컬 인증은 사용하지 않습니다.

## 배포 순서

앱 루트의 PowerShell 7에서 실행합니다. 각 명령의 결과를 확인한 뒤 다음 명령을 실행합니다.

1. Docker 엔진이 `linux`인지 확인하고 현재 셸에서 Docker를 사용하도록 설정합니다. 로그인한 뒤 환경을 만듭니다.

    ```powershell
    # PowerShell
    docker info --format "{{.OSType}}"
    $env:AZD_CONTAINER_RUNTIME = 'docker'
    $env:AZD_NON_INTERACTIVE = 'false'
    az login
    azd auth login
    azd env new "<개인별-고유-환경명>"
    ```

2. 리소스를 만듭니다. 구독과 리전은 실행 중에 선택합니다.

    ```powershell
    # PowerShell
    azd provision
    ```

    첫 프로비저닝의 웹 앱은 임시 이미지 `mcr.microsoft.com/dotnet/samples:aspnetapp-10.0`으로 시작합니다. Microsoft가 MCR에 게시한 .NET 10 샘플이며, 앱과 같은 `ASPNETCORE_HTTP_PORTS` 포트와 `/healthz` 프로브를 통과하므로 프로브 때문에 프로비저닝이 멈추지 않습니다. 이 화면은 Contoso University가 아니므로 배포 전에는 웹 앱 URL로 기능을 확인하지 마세요.

    웹 앱은 같은 Container App을 두 단계로 배포합니다. 1단계는 레지스트리 설정 없이 임시 이미지로 앱과 시스템 할당 관리 ID를 만들고, 이 ID에 AcrPull 등 역할을 할당한 뒤 2단계가 ACR 레지스트리 설정을 추가합니다. Container Apps는 레지스트리 설정을 적용할 때 ACR 접근을 확인하지만, 시스템 할당 ID에는 앱을 만든 뒤에만 AcrPull을 줄 수 있기 때문입니다. 처음부터 레지스트리를 설정하면 앱이 `InProgress` 상태로 시간 초과까지 멈춥니다. 역할 할당이 반영될 때까지 2단계가 몇 분 걸릴 수 있습니다. 자세한 내용은 [인프라 구성](infra/README.md)을 참고하세요.

    배포한 뒤 `azd provision`을 다시 실행하면 1단계가 웹 앱을 잠시 임시 이미지로 바꾸고, 2단계가 배포한 이미지(`SERVICE_WEB_IMAGE_NAME`)를 다시 적용합니다. 그 사이 웹 앱 URL에 임시 샘플 화면이 보일 수 있으므로 테스트 중에는 다시 프로비저닝하지 않습니다. 끝난 뒤 5단계의 명령으로 배포한 이미지로 돌아왔는지 확인합니다.

    프로비저닝이 실패하면 원인을 해결한 뒤 같은 환경에서 `azd provision`을 다시 실행합니다. 이미 만든 리소스는 삭제하지 않고 템플릿의 설정을 다시 적용하며, 없는 리소스를 새로 만듭니다.

3. DB 방화벽에 클라이언트 IP를 등록하고 DB를 초기화합니다. 자세한 내용은 [DB 초기화 SQL](infra/sql/README.md)을 참고하세요.

    ```powershell
    # PowerShell
    ../scripts/register-dotnet-db-client-ip.ps1 -ClientIp "<확인한-공인-IPv4>"
    ../scripts/get-dotnet-db-info.ps1
    ../scripts/initialize-dotnet-db.ps1
    ```

4. 로컬 Docker로 이미지를 빌드하고 배포합니다. `azd deploy`는 이미지를 ACR에 게시하고 웹 앱의 임시 이미지를 교체합니다. 웹 앱은 프로비저닝 2단계에서 설정한 레지스트리와 시스템 할당 관리 ID의 AcrPull 역할로 이미지를 가져옵니다.

    ```powershell
    # PowerShell
    azd package
    azd deploy
    ```

5. 임시 이미지가 교체됐는지 확인합니다. 이미지가 `mcr.microsoft.com/dotnet/samples`로 시작하면 배포가 반영되지 않은 것입니다.

    ```powershell
    # PowerShell
    $rg = azd env get-value AZURE_RESOURCE_GROUP
    $app = azd env get-value SERVICE_WEB_NAME
    az containerapp show --resource-group $rg --name $app --query "properties.template.containers[0].image" --output tsv
    ../scripts/check-dotnet-deployment.ps1
    ```

    azd는 배포한 이미지를 `SERVICE_WEB_IMAGE_NAME`에 저장합니다. 이후 `azd provision`을 다시 실행해도 이 이미지를 유지합니다.

6. 통합 테스트 대상을 저장하고 실행합니다. 대상 설정 스크립트는 앱이 쓰지 않는 `notifications-it` 큐와 `azure-it` 컨테이너를 찾습니다.

    ```powershell
    # PowerShell
    ../scripts/set-dotnet-it-targets.ps1
    ./scripts/run-azure-it.ps1
    ```

## 콜드 스타트 확인

웹 앱은 요청이 없으면 복제본이 0개로 줄어들고(`minReplicas: 0`), 다음 요청이 새 복제본을 시작합니다. 서버리스 DB가 일시 중지됐다면 첫 DB 요청에서 다시 시작합니다. 배포 후 다음 순서로 확인합니다.

1. 요청 없이 축소 대기 시간(기본 300초)보다 오래 기다린 뒤 복제본 수가 0인지 확인합니다.

    ```powershell
    # PowerShell
    $rg = azd env get-value AZURE_RESOURCE_GROUP
    $app = azd env get-value SERVICE_WEB_NAME
    az containerapp replica list --resource-group $rg --name $app --query "length(@)" --output tsv
    ```

2. 첫 요청의 응답 시간을 기록합니다. 학생 목록처럼 DB를 읽는 화면도 열어 응답을 확인합니다.

    ```powershell
    # PowerShell
    $url = azd env get-value SERVICE_WEB_URI
    Measure-Command { Invoke-WebRequest -Uri $url -TimeoutSec 120 } | Select-Object TotalSeconds
    ```

3. 강좌를 수정해 변경 알림이 표시되는지 확인하고, 로그 스트림에서 시작 오류가 없는지 확인합니다.

배포 점검 스크립트의 HTTP 확인에는 제한 시간이 있으므로 콜드 스타트 중에는 실패할 수 있습니다. 잠시 뒤 다시 실행하고 결과를 기록합니다. 알림은 앱 메모리에 보관하므로 복제본은 최대 1개이며, 화면이 가져가지 않은 알림은 복제본이 줄어들 때 사라집니다.

## 되돌리기와 정리

- 문제가 생기면 기록해 둔 이전 이미지로 웹 앱을 되돌립니다. 실행 전에 대상과 영향을 확인하고 승인합니다.

    ```powershell
    # PowerShell
    az containerapp update --resource-group $rg --name $app --image "<기록한-이전-이미지>"
    ```

- 리소스 삭제(`azd down`)와 테스트 데이터 정리는 별도로 승인한 뒤 실행합니다.
