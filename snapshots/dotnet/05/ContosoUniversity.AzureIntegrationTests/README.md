# Azure 통합 테스트

이 테스트는 기존 Azure 리소스에 연결해 **실제 데이터를 쓰고 읽습니다**. 리소스 생성, DB 스키마 변경, 배포와 자동 정리는 하지 않습니다. 앱 루트의 `scripts/run-azure-it.ps1`로만 실행하며, 표시된 대상과 데이터 변경 범위를 확인하고 대화형 터미널에서 `RUN`을 입력해야 테스트가 시작됩니다. CI와 비대화형 터미널에서는 테스트를 실행하지 않고 실패로 종료합니다.

## 기본 테스트와의 분리

- 이 프로젝트는 솔루션에 포함되어 `dotnet build ContosoUniversity.sln`으로 빌드됩니다. `IsTestProject`의 기본값이 `false`이므로 `dotnet test ContosoUniversity.sln`은 이 프로젝트를 실행하지 않습니다.
- 스크립트는 승인을 받은 뒤에만 `-p:RunAzureIntegrationTests=true`와 `AZURE_IT_APPROVED=YES`를 지정합니다. 다른 방법으로 실행하면 각 테스트가 Azure에 연결하기 전에 실패합니다.
- Windows는 경로의 대소문자를 구분하지 않으므로 `scripts/run-azure-it.ps1`은 앱의 정적 파일 폴더인 `Scripts/`에 저장됩니다. 웹 앱은 `.ps1` 파일을 제공하지 않으며, 게시 출력과 컨테이너 빌드 컨텍스트에서도 제외합니다.

## 검증 범위

| 테스트 | 성공 조건 | 사용하는 앱 코드 |
| --- | --- | --- |
| `SqlAzureIT` | Azure CLI 사용자의 Entra 토큰과 `Encrypt=Mandatory`, `TrustServerCertificate=False`로 연결합니다. `sys.dm_exec_connections`의 `encrypt_option`이 `TRUE`여야 합니다. `dbo.Notification`에 고유한 `EntityId`의 행 1개를 쓰고 다시 조회해 같은 값을 확인합니다. | `SchoolContext`(EF Core 10, `Microsoft.Data.SqlClient` 8) |
| `BlobAzureIT` | 컨테이너가 익명 접근을 허용하지 않아야 합니다. 앱의 저장소로 `course_-1_<GUID>.png`를 쓰고 같은 내용과 `image/png` 형식으로 읽습니다. 같은 블롭에 대한 익명 GET은 401, 403, 404 또는 409로 거부되어야 하며 연결 오류는 실패로 처리합니다. | `BlobTeachingMaterialStore` |
| `ServiceBusAzureIT` | 테스트 큐에서 이번 실행의 새 세션을 먼저 잠근 뒤 앱의 게시자로 메시지 1개를 보냅니다. 같은 세션에서 받은 메시지의 ID, 형식(`application/json`)과 제목이 같아야 합니다. 앱의 처리기가 complete를 반환하고, complete 후 세션에 메시지가 남지 않아야 합니다. 같은 `MessageId`를 다시 처리해도 알림이 추가되지 않아야 합니다. | `ServiceBusNotificationPublisher`, `NotificationMessageHandler` |

다음 항목은 이 테스트로 검증하지 않습니다.

- 배포된 웹 앱의 시스템 할당 관리 ID 인증과 연결 문자열의 `Active Directory Managed Identity` 경로. 테스트는 Azure CLI 사용자의 토큰을 사용합니다.
- 웹 앱의 화면, 강좌 교재 이미지 프록시(`/Courses/TeachingMaterial/{id}`)와 Data Protection 키
- 앱 큐의 `NotificationConsumer`(프로세서), abandon, dead-letter, 재전달과 종료 시 동작
- 원본 앱과의 쿼리 결과 동등성
- 익명 접근을 거부할 때의 정확한 상태 코드. 서비스 버전과 계정 설정에 따라 다릅니다.

## 실행 전 확인

| 항목 | 내용 |
| --- | --- |
| 구독 | Azure CLI의 현재 구독과 azd 환경의 `AZURE_SUBSCRIPTION_ID`가 같아야 합니다. 스크립트는 구독을 바꾸지 않습니다. |
| 리소스 | azd 환경의 `AZURE_RESOURCE_GROUP`과 아래 `AZURE_IT_*` 대상. 공용 Azure의 `database.windows.net`, `blob.core.windows.net`, `servicebus.windows.net` 호스트만 지원합니다. |
| 실행 계정 | `az login`으로 로그인한 사용자 계정(`AzureCliCredential`)만 사용합니다. 서비스 주체와 관리 ID는 지원하지 않습니다. Bicep은 `azd provision`을 실행한 사용자에게 아래 SQL, Blob과 Service Bus 권한을 주므로 `azd auth login`과 같은 사용자로 로그인합니다. 배포된 웹 앱은 Container App의 시스템 할당 관리 ID를 사용하므로 이 결과로 앱 관리 ID의 권한을 확인할 수는 없습니다. |
| SQL 권한 | 로그인한 사용자의 DB 사용자, `dbo.Notification`의 `INSERT`와 `SELECT`, `sys.dm_exec_connections` 조회 권한(`VIEW DATABASE STATE` 또는 Entra 관리자)이 필요합니다. Bicep은 `azd provision`을 실행한 사용자를 서버의 Entra 관리자로 지정합니다. `../scripts/initialize-dotnet-db.ps1`로 `infra/sql/001-schema.sql`을 적용해 두어야 합니다. 앱은 `dbo.Notification`을 읽지 않으므로 테스트 행은 화면에 나타나지 않습니다. |
| Blob 권한 | 테스트 컨테이너 범위의 Storage Blob Data Contributor가 필요합니다. Bicep은 테스트 전용 컨테이너 `azure-it`를 만들고 `azd provision`을 실행한 사용자에게 이 범위의 역할만 부여합니다. 웹 앱 관리 ID는 이 컨테이너에 권한이 없습니다. Data Protection 키 컨테이너(`dataprotection`)는 대상으로 쓸 수 없습니다. 앱의 `teaching-materials` 컨테이너를 함께 쓰면 테스트 블롭이 같은 컨테이너에 남습니다. |
| Service Bus 권한 | 테스트 큐 범위의 Azure Service Bus Data Sender와 Azure Service Bus Data Receiver가 필요합니다. Bicep은 세션을 사용하는(`requiresSession: true`) 테스트 전용 큐 `notifications-it`를 앱 큐와 같은 네임스페이스에 만들고, `azd provision`을 실행한 사용자에게 이 큐 범위의 두 역할만 부여합니다. 웹 앱 관리 ID는 이 큐에 권한이 없습니다. 세션으로 이번 실행의 메시지만 받으므로 큐의 다른 메시지는 소비하지 않습니다. |
| 네트워크 | SQL 1433(서버 방화벽에서 클라이언트 IP 허용), Blob HTTPS 443, Service Bus AMQP 5671, Microsoft Entra 토큰 발급(HTTPS 443) |
| 비용 | 기존 리소스의 요금제를 따릅니다. 테스트 큐의 세션 기능 때문에 Service Bus는 Standard 계층이 필요합니다. 일시 중지된 서버리스 DB에 연결하면 DB가 다시 시작되며, 자동 일시 중지 지연 시간(이 앱의 Bicep은 60분) 동안 컴퓨팅 요금이 발생할 수 있습니다. 행 1개, 작은 블롭 1개와 메시지 1개의 저장 및 요청 비용은 작습니다. |

### 환경 변수

`AZURE_IT_*` 값은 배포 단계에서 워크숍의 `../scripts/set-dotnet-it-targets.ps1`이 실제 리소스에서 찾아 azd 환경에 저장합니다. 스크립트는 이 값을 `azd env get-value`로만 읽고 Bicep 출력이나 다른 이름의 값으로 대신하지 않습니다. 값이 없거나 비어 있거나 `<...>` 형태이거나 형식이 맞지 않으면 연결하지 않고 중단합니다.

| 이름 | 값 |
| --- | --- |
| `AZURE_IT_SQL_SERVER` | Azure SQL 서버 FQDN(`<server>.database.windows.net`) |
| `AZURE_IT_SQL_DATABASE` | DB 이름 |
| `AZURE_IT_BLOB_ENDPOINT` | Blob 엔드포인트(`https://<account>.blob.core.windows.net`) |
| `AZURE_IT_BLOB_CONTAINER` | 비공개 테스트 컨테이너 |
| `AZURE_IT_SERVICEBUS_NAMESPACE` | 테스트 큐의 네임스페이스 FQDN 또는 이름 |
| `AZURE_IT_SERVICEBUS_QUEUE` | 세션을 사용하는 테스트 전용 큐 |
| `AZURE_IT_APP_SERVICEBUS_NAMESPACE`, `AZURE_IT_APP_SERVICEBUS_QUEUE` | 앱 큐. 테스트 큐와 같은지 확인하는 데만 쓰고 테스트는 사용하지 않습니다. |

스크립트는 표시용으로 `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP`, `AZURE_ENV_NAME`도 읽습니다. 테스트 프로세스에는 `AZURE_IT_*`와 `AZURE_IT_APPROVED`만 전달하고, 실행이 끝나면 호출한 셸의 환경 변수를 원래 값으로 되돌립니다. 토큰은 테스트 프로세스의 메모리에서만 사용하며 출력하거나 저장하지 않습니다.

## 준비와 실행

다음 명령은 앱 루트의 PowerShell 7에서 실행합니다. 먼저 로그인한 사용자와 구독, 저장된 대상을 확인하고 패키지를 복원합니다.

```powershell
# PowerShell
az account show --query "{user:user.name, type:user.type, subscription:id}" --output table
azd env get-value AZURE_SUBSCRIPTION_ID
azd env get-value AZURE_IT_SQL_SERVER
dotnet build ContosoUniversity.sln
```

- `azd env get-value AZURE_IT_SQL_SERVER`가 실패하면 실습 6의 안내대로 `../scripts/set-dotnet-it-targets.ps1`을 먼저 실행합니다. 값을 임의로 채우지 마세요.
- 스크립트는 `dotnet test --no-restore`로 실행하므로 패키지를 내려받지 않습니다. 패키지 복원은 위의 `dotnet build`에서 합니다.
- 실행 정책 때문에 스크립트가 실행되지 않으면 현재 창에만 `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned`를 적용합니다. 조직 정책으로 제한되면 관리자에게 문의하세요.

```powershell
# PowerShell
./scripts/run-azure-it.ps1
```

스크립트는 다음 순서로 확인하고, 하나라도 실패하면 테스트를 실행하지 않고 종료 코드 1로 끝냅니다.

1. 앱 루트에서 실행했는지, 통합 테스트 프로젝트가 있는지, 대화형 터미널인지 확인합니다.
2. `dotnet`, `az`, `azd`가 있는지, `dotnet --version`이 .NET 10 SDK인지, 패키지가 복원되었는지 확인합니다. 도구를 설치하지 않습니다.
3. `az account show`로 사용자 계정(`user.type`이 `user`), 사용자 이름과 구독을 조회합니다.
4. `azd env get-value`로 구독, 리소스 그룹과 `AZURE_IT_*` 값을 조회하고 구독이 같은지 확인합니다.
5. 대상 형식, 테스트 큐와 앱 큐의 충돌, Data Protection 키 컨테이너 여부를 확인합니다.
6. 대상, 사용자, 구독, 리소스 그룹, 읽기와 쓰기 범위와 정리 필요성을 표시합니다. 확인한 뒤 `RUN`을 입력합니다. 다른 값을 입력하면 취소됩니다.
7. 새 결과 폴더에 TRX 결과를 저장하고, 세 테스트가 각각 실행되어 통과했는지 확인합니다.

Windows PowerShell 5.1에서 실행하면 공통 부트스트랩이 PowerShell 7로 위임합니다. PowerShell 7이 없으면 설치하지 않고 종료합니다.

## 결과 확인

- 성공하면 `[PASS] Azure SQL, Blob and Service Bus integration tests each ran and passed.`와 결과 파일 경로가 표시되고 종료 코드(`$LASTEXITCODE`)는 0입니다.
- 결과는 `ContosoUniversity.AzureIntegrationTests/TestResults/azure-it/run-<시각>-<ID>/azure-it.trx`에 저장됩니다. 실행마다 새 폴더를 만들며 이전 결과를 지우거나 덮어쓰지 않습니다.
- 테스트 실패, 결과 누락과 건너뛰기는 `[FAIL]`로 표시되고 종료 코드는 1입니다.
- `[MANUAL] Test data identifiers` 아래에 생성한 DB 행, 블롭과 메시지의 식별자가 표시됩니다. 정리할 때 필요하므로 기록해 두세요.

## 실패 시 조치

| 메시지 | 조치 |
| --- | --- |
| `Interactive approval is required` | 대화형 PowerShell 7 터미널에서 직접 실행합니다. CI에서는 실행할 수 없습니다. |
| `The .NET 10 SDK is required` | `global.json`과 설치된 SDK를 확인합니다. |
| `Packages for the integration test project are not restored` | `dotnet build ContosoUniversity.sln`을 실행합니다. |
| `Azure CLI account lookup failed`, `Only an Azure CLI user account is supported` | `az login`으로 승인된 사용자 계정에 로그인합니다. |
| `azd lookup failed`, `Missing, empty or placeholder azd values` | 선택된 azd 환경을 확인하고 `../scripts/set-dotnet-it-targets.ps1`을 실행합니다. |
| `differs from the azd subscription` | Azure CLI와 azd의 구독을 직접 확인합니다. 스크립트는 구독을 바꾸지 않습니다. |
| `is the app queue`, `Data Protection key container` | `../scripts/set-dotnet-it-targets.ps1`의 `-TestQueue` 또는 `-BlobContainer`로 대상을 다시 지정합니다. |
| SQL 로그인 또는 연결 오류 | 로그인한 사용자의 DB 사용자와 권한을 확인합니다. 서버 방화벽은 `../scripts/register-dotnet-db-client-ip.ps1 -ClientIp <IPv4>`로 별도 승인 후 등록합니다. |
| `Could not open session` | 테스트 큐의 세션 사용 설정과 Azure Service Bus Data Receiver 역할을 확인합니다. 이 경우 메시지는 보내지 않습니다. |
| HTTP 403 등 권한 오류 | 해당 리소스 범위의 데이터 역할을 확인합니다. 프로비저닝 직후라면 역할 할당이 반영될 때까지 몇 분 기다린 뒤 다시 실행합니다. |

## 테스트 데이터 정리

자동으로 정리하지 않습니다. 범위와 영향을 확인하고 별도로 승인을 받은 뒤, 출력된 식별자의 항목만 정리합니다. 다른 행, 블롭, 세션과 메시지는 변경하지 마세요.

- SQL: 쓰기 권한이 있는 계정으로 먼저 행을 조회해 확인한 뒤 그 행만 삭제합니다.

    ```sql
    SELECT Id, EntityType, EntityId, Message FROM dbo.Notification WHERE EntityType = N'AzureIT' AND EntityId = N'<EntityId>';
    DELETE FROM dbo.Notification WHERE EntityType = N'AzureIT' AND EntityId = N'<EntityId>';
    ```

- Blob: 출력된 블롭 이름만 삭제합니다. 업로드 도중 실패해 이름이 출력되지 않았다면 `course_-1_` 접두사로 목록을 조회해 확인합니다.

    ```powershell
    # PowerShell
    az storage blob list --account-name <account> --container-name <container> --prefix course_-1_ --auth-mode login --output table
    az storage blob delete --account-name <account> --container-name <container> --name <blob> --auth-mode login
    ```

- Service Bus: 테스트가 성공하면 메시지는 complete되어 남지 않습니다. 보낸 뒤 실패했다면 테스트 큐에서 출력된 세션 ID와 메시지 ID의 메시지만 확인해 정리합니다.

## 가짜 명령 테스트

스크립트의 동작은 가짜 `az`, `azd`, `dotnet` 명령으로 검증합니다. Azure 연결, 로그인, azd 변경과 실제 통합 테스트는 실행하지 않습니다. 성공, Azure CLI와 azd 조회 실패, 자리표시자 값, 구독 불일치, 앱 큐와 테스트 큐 충돌, Data Protection 컨테이너, 서비스 주체 계정, 사용자 거부, 비대화형 실행, .NET SDK 버전, 패키지 미복원, 테스트 실패, 건너뛰기, 결과 누락과 앱 루트 밖 실행을 확인합니다. PowerShell 7과 Windows PowerShell 5.1 프로세스로 비대화형 실행이 도구 호출 전에 중단되는지도 확인합니다.

```powershell
# PowerShell
./ContosoUniversity.AzureIntegrationTests/run-azure-it.tests.ps1
```
