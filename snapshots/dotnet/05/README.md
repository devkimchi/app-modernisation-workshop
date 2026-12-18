# Contoso University (.NET 10)

.NET Framework 4.8 ASP.NET MVC 5 앱을 .NET 10 ASP.NET Core MVC로 현대화한 앱입니다. Linux Azure Container Apps(ACA)에서 실행하며 다음 Azure 서비스를 사용합니다.

| 기능 | Azure | 로컬 Development 대체 |
| --- | --- | --- |
| 학생, 강좌, 강사, 학과 데이터 | Azure SQL Database | 연결 문자열로 지정한 개발용 DB |
| 변경 알림 | Azure Service Bus 큐 | 인 프로세스 큐(`ServiceBus:FullyQualifiedNamespace`가 비어 있을 때) |
| 강좌 교재 이미지 | 비공개 Blob 컨테이너 `teaching-materials` | `App_Data/TeachingMaterials`(`BlobStorage:ServiceUri`가 비어 있을 때) |
| Data Protection 키 | 비공개 Blob `dataprotection/keys.xml` | ASP.NET Core 기본 키 저장 위치 |

Development가 아닌 환경에서 Service Bus나 Blob 설정이 없으면 앱이 시작하지 않습니다.

## 프로젝트 구조

```text
.
├── Controllers/              # MVC 컨트롤러
├── Data/                     # EF Core SchoolContext
├── Infrastructure/           # Azure 설정, 자격 증명 선택, 교재 이미지 URL
├── Models/                   # 데이터 모델과 뷰 모델
├── Services/                 # 알림(Service Bus)과 교재 이미지 저장소(Blob)
├── Views/                    # Razor 뷰
├── Content/, Scripts/        # CSS와 JavaScript. Windows에서는 scripts/run-azure-it.ps1도 Scripts/에 저장됨
├── infra/                    # Bicep과 DB 초기화 SQL(infra/sql/)
├── ContosoUniversity.Tests/  # 단위 테스트와 웹 테스트(Azure 연결 없음)
├── ContosoUniversity.AzureIntegrationTests/  # 실제 Azure 연결 테스트(기본 dotnet test에서 제외)
├── Program.cs                # 시작 구성, DI, 미들웨어
├── appsettings.json          # 기본 설정(비밀정보 없음)
├── Dockerfile, azure.yaml    # 컨테이너 이미지와 azd 설정
└── DEPLOY.md                 # azd 배포 절차
```

## 빌드와 테스트

.NET 10 SDK가 필요합니다(`global.json`). 앱 루트에서 실행합니다. 테스트는 EF Core InMemory, 가짜 Service Bus sender와 가짜 Blob 컨테이너를 사용하므로 Azure에 연결하지 않습니다.

```powershell
# PowerShell
dotnet build ContosoUniversity.sln
dotnet test ContosoUniversity.sln
```

`dotnet build`는 Azure 통합 테스트 프로젝트도 빌드하지만, `dotnet test`는 이 프로젝트를 실행하지 않습니다. 실제 Azure에 연결하는 테스트는 승인 절차가 있는 `./scripts/run-azure-it.ps1`로만 실행합니다. 대상, 권한, 비용과 데이터 범위는 [Azure 통합 테스트](ContosoUniversity.AzureIntegrationTests/README.md)를 참고하세요.

## 로컬에서 실행하기

`Properties/launchSettings.json`이 없으므로 실행 환경을 직접 지정합니다. Development 환경에서는 알림과 교재 이미지가 로컬 대체 구현을 사용합니다.

```powershell
# PowerShell
dotnet run -e ASPNETCORE_ENVIRONMENT=Development
```

앱은 DB를 만들거나 초기 데이터를 넣지 않습니다. `appsettings.json`의 연결 문자열은 자리표시자(`<your-server>`)이므로, 데이터 화면을 쓰려면 `infra/sql/001-schema.sql`(필요하면 `infra/sql/002-seed.sql`)을 적용한 개발용 DB를 지정합니다. 다음은 비밀번호가 없는 Entra 인증의 예입니다.

```powershell
# PowerShell
dotnet run -e ASPNETCORE_ENVIRONMENT=Development -e "ConnectionStrings__DefaultConnection=Server=tcp:<server>.database.windows.net,1433;Database=<database>;Authentication=Active Directory Default;Encrypt=True;TrustServerCertificate=False;MultipleActiveResultSets=True"
```

- 로컬에서 `Active Directory Default`는 Visual Studio, Azure CLI(`az login`) 같은 개발자 로그인을 사용합니다. 로그인한 계정의 DB 사용자와 서버 방화벽 허용이 필요합니다.
- 비밀번호가 들어간 연결 문자열을 `appsettings*.json`이나 Git에 저장하지 마세요.
- 로컬에서 Azure Service Bus나 Blob을 사용하려면 아래 Azure 설정을 같은 방식으로 지정합니다. 이때도 개발자 로그인을 사용하므로 해당 계정에 아래 역할이 필요합니다.

## Azure 설정

ACA에서는 Bicep(`infra/resources.bicep`, `infra/web-app.bicep`)이 다음 환경 변수를 설정합니다. 값에는 비밀정보가 없습니다.

| 환경 변수 | 설명 |
| --- | --- |
| `ConnectionStrings__DefaultConnection` | Azure SQL 연결 문자열(`Authentication=Active Directory Managed Identity;Encrypt=True;TrustServerCertificate=False`). `User Id`가 없으므로 웹 앱의 시스템 할당 관리 ID를 사용합니다. |
| `ServiceBus__FullyQualifiedNamespace` | Service Bus 네임스페이스 호스트 이름(`<namespace>.servicebus.windows.net`) |
| `ServiceBus__QueueName` | 알림 큐 이름. 기본값 `notifications` |
| `ServiceBus__MaxDeliveryAttempts` | dead-letter로 보내기 전 최대 처리 시도 수. 큐의 `maxDeliveryCount` 이하로 지정합니다. 기본값 5 |
| `BlobStorage__ServiceUri` | Blob 서비스 엔드포인트(`https://<account>.blob.core.windows.net/`) |
| `BlobStorage__TeachingMaterialsContainer` | 교재 이미지 컨테이너. 기본값 `teaching-materials` |
| `BlobStorage__DataProtectionContainer` | Data Protection 키 컨테이너. 기본값 `dataprotection` |
| `ASPNETCORE_HTTP_PORTS` | 앱의 수신 포트 `8080`. Container App 수신(ingress)의 대상 포트와 같아야 합니다. |
| `ASPNETCORE_FORWARDEDHEADERS_ENABLED` | ACA 수신에서 전달한 HTTPS 정보를 사용합니다(`true`). |

웹 앱은 Container App의 시스템 할당 관리 ID를 사용하므로 `AZURE_CLIENT_ID`를 설정하지 않습니다.

다음 설정은 지정하지 않으면 기본값을 사용합니다.

| 설정 | 기본값 | 설명 |
| --- | --- | --- |
| `ServiceBus:ProcessingTimeoutSeconds` | 30 | 메시지 하나의 처리 제한 시간 |
| `ServiceBus:SendTimeoutSeconds` | 10 | 알림 하나의 송신 제한 시간 |
| `ServiceBus:DuplicateWindowMinutes` | 10 | 같은 `MessageId`를 중복으로 보는 기간 |
| `ServiceBus:MaxAutoLockRenewalSeconds` | 300 | 메시지 잠금 자동 갱신 시간 |
| `ServiceBus:ShutdownGraceSeconds` | 10 | 종료 시 수신 중지를 기다리는 시간 |
| `BlobStorage:DataProtectionBlobName` | `keys.xml` | Data Protection 키 블롭 이름 |

## 인증 방식

| 대상 | Development | 그 외 환경(ACA) |
| --- | --- | --- |
| Service Bus, Blob, Data Protection | 개발 도구 로그인. `DefaultAzureCredential`에서 Environment, Workload Identity, Managed Identity를 제외하고 Visual Studio, Visual Studio Code, Azure CLI, Azure PowerShell, Azure Developer CLI 순서로 시도합니다. | `ManagedIdentityCredential`. `AZURE_CLIENT_ID`가 없으므로 웹 앱의 시스템 할당 ID를 사용합니다. |
| Azure SQL | 연결 문자열의 `Active Directory Default` | 연결 문자열의 `Active Directory Managed Identity`(`User Id` 없음, 시스템 할당 ID) |

- 자격 증명 선택은 `Infrastructure/AzureCredentialFactory.cs`에 있습니다. 세 서비스가 같은 자격 증명 인스턴스를 공유합니다. `AZURE_CLIENT_ID`를 지정한 환경에서만 해당 사용자 할당 ID를 사용합니다.
- SQL의 Entra 인증은 `Microsoft.Data.SqlClient.Extensions.Azure` 패키지가 처리합니다. SqlClient 7.0부터 이 패키지가 없으면 Entra 인증을 사용할 수 없고, 패키지 버전은 `Microsoft.Data.SqlClient`와 같아야 합니다.
- 로컬의 `Active Directory Default`는 `DefaultAzureCredential` 순서(Environment, Workload Identity, Managed Identity, Visual Studio, Visual Studio Code, Azure CLI, Azure PowerShell, Azure Developer CLI)로 토큰을 찾습니다. ACA의 `Active Directory Managed Identity`는 개발자 자격 증명을 시도하지 않고 관리 ID로만 토큰을 받습니다. 실제 동작은 배포 후 확인합니다.
- 코드, 설정과 Git에 키, 비밀번호, SAS를 저장하지 않습니다.

## 필요한 리소스와 역할

웹 앱은 Container App의 시스템 할당 관리 ID를 사용합니다. 이 ID는 Container App과 함께 만들어지고 함께 삭제됩니다.

| 리소스 | 웹 앱 관리 ID의 권한 | 비고 |
| --- | --- | --- |
| Azure SQL Database | DB 사용자의 `db_datareader`, `db_datawriter` | ARM 역할이 아니라 DB 내부 권한입니다. DB 초기화 스크립트가 Container App 이름으로 DB 사용자를 만들고, SID에는 관리 ID 서비스 주체의 애플리케이션 ID(appId)를 씁니다. |
| Service Bus 큐 `notifications` | Azure Service Bus Data Sender, Azure Service Bus Data Receiver | 큐 범위. 네임스페이스의 로컬 인증은 사용하지 않습니다. |
| Blob 컨테이너 `teaching-materials`, `dataprotection` | Storage Blob Data Contributor | 컨테이너 범위. 공개 접근과 공유 키를 사용하지 않습니다. |
| Container Registry | AcrPull | 이미지 가져오기 |
| 테스트 큐 `notifications-it`, 테스트 컨테이너 `azure-it` | 없음 | Azure 통합 테스트 전용. `azd provision`을 실행한 사용자만 데이터 역할을 받습니다. |

`azd provision`을 실행한 사용자는 Azure SQL의 Microsoft Entra 관리자가 됩니다. 이미지 푸시와 역할 할당에 필요한 권한은 [DEPLOY.md](DEPLOY.md)를 참고하세요.

## DB 초기화

앱은 시작할 때 `EnsureCreated`, `EnsureDeleted`, 마이그레이션이나 초기 데이터 생성으로 DB를 변경하지 않습니다. 테이블, 초기 데이터와 관리 ID의 DB 권한은 승인 후 워크숍의 DB 초기화 스크립트로 따로 적용합니다. 실행 순서와 재실행 동작은 [DB 초기화 SQL](infra/sql/README.md), 배포 절차는 [DEPLOY.md](DEPLOY.md)를 참고하세요.

## 알림 처리 방식

- 웹 앱이 데이터를 변경한 뒤 Service Bus 큐로 알림을 보내고, 같은 웹 앱의 백그라운드 서비스가 PeekLock으로 받습니다. 별도 worker는 없습니다.
- 처리에 성공하면 complete합니다. 처리에 실패하거나 `ProcessingTimeoutSeconds`를 넘기면 abandon해 다시 받습니다. 형식이 잘못된 메시지와 최대 시도 수에 도달한 메시지는 dead-letter로 보냅니다.
- 같은 `MessageId`는 동시에 받더라도 `DuplicateWindowMinutes` 동안 한 번만 표시합니다. 이 기록은 앱 인스턴스마다 메모리에 있습니다.
- 송신이 `SendTimeoutSeconds` 안에 끝나지 않으면 취소합니다. 송신에 실패해도 데이터 변경은 유지됩니다.
- 앱이 종료되면 처리 중인 메시지를 abandon하고 Service Bus 클라이언트를 정리합니다.
- 받은 알림은 화면이 가져갈 때까지 앱 인스턴스의 메모리에 있습니다. 재시작하면 아직 표시하지 않은 알림이 사라질 수 있습니다.
- 그래서 `infra/web-app.bicep`은 웹 앱의 복제본을 최대 1개로 제한합니다. 요청이 없으면 복제본이 0개로 줄어들고, 이때도 아직 표시하지 않은 알림이 사라질 수 있습니다.

자세한 내용은 [NOTIFICATION_SYSTEM_README.md](NOTIFICATION_SYSTEM_README.md)와 [SETUP_TESTING_GUIDE.md](SETUP_TESTING_GUIDE.md)를 참고하세요.

## 기능

- 학생 관리: 생성, 조회, 수정, 삭제와 정렬, 검색, 페이지 이동
- 강좌 관리: 학과 지정과 교재 이미지 업로드([TEACHING_MATERIAL_UPLOAD.md](TEACHING_MATERIAL_UPLOAD.md))
- 강사 관리: 강좌 배정과 연구실 위치
- 학과 관리: 학과장 지정
- 통계: 등록일별 학생 수
- 변경 알림: 학생, 강좌, 강사, 학과의 생성, 수정, 삭제 알림
