# Policies

## Security Requirements

### Authentication & Authorization

- 관리 ID, 최소 권한 및 TLS를 사용한다.
- DB 내부 사용자 및 권한은 ARM 역할과 구분한다.
- DB 초기화를 수행할 계정을 별도로 정한다.

### Secrets Management

- 비밀정보를 코드, 설정 또는 Git에 저장하지 않는다.

## Guardrails (Hard Boundaries)

### Prohibited Technologies

최종 결과에서 다음 Windows 전용 의존성을 제거한다. 업그레이드 중 임시 Windows 어댑터가 필요하면 적용 범위와 제거 시점을 명시하고 계획 완료 전에 제거한다.

| Technology | Reason | Approved Alternative |
|-----------|--------|---------------------|
| `System.Web` | 최종 결과에서 제거해야 하는 Windows 전용 의존성 | ASP.NET Core MVC |
| MSMQ | 최종 결과에서 제거해야 하는 Windows 전용 의존성 | Azure Service Bus |
| LocalDB | 최종 결과에서 제거해야 하는 Windows 전용 의존성 | Azure SQL Database |
| Windows 레지스트리 | 최종 결과에서 제거해야 하는 Windows 전용 의존성 | |
| 드라이브 문자 경로 | 최종 결과에서 제거해야 하는 Windows 전용 의존성 | |
| Windows 컨테이너 | 사용하지 않음 | Linux Azure Container Apps |
| AKS | 사용하지 않음 | Linux Azure Container Apps |
| App Service | 사용하지 않음 | Linux Azure Container Apps |

### Prohibited Patterns

| Pattern | Reason | Approved Alternative |
|---------|--------|---------------------|
| 별도 SPA로 다시 작성 | 기존 Razor 화면과 웹 앱 구조를 유지한다. | 기존 Razor 화면을 ASP.NET Core MVC로 유지 |
| 별도 worker 서비스 추가 | 알림은 원본처럼 웹 앱에서 보내고 받는다. | 단일 웹 앱에서 처리 |
| Blob 공개 또는 무기한 SAS URL 사용 | Blob은 비공개로 유지한다. | |
| 앱 시작 시 `EnsureCreated`, `EnsureDeleted` 또는 자동 초기 데이터 생성으로 Azure DB 변경 | 앱 시작 시 Azure DB를 변경하지 않는다. | 참가자가 승인한 뒤 별도 절차로 스키마와 초기 데이터를 준비 |
| 원격 빌드, ACR Tasks 또는 `az acr build` 사용 | 빌드는 로컬 컨테이너 엔진을 사용한다. | 로컬 컨테이너 엔진 |
| 테스트 삭제 또는 건너뛰기, 이를 성공으로 처리 | 테스트 결과를 실제 실행 결과와 구분한다. | 실제 실행 결과 및 실행하지 않은 통합 테스트를 각각 기록 |

### Required Elements

#### Application Behavior and Architecture

- 기존 Razor 화면, 라우팅, 유효성 검사와 학생·강좌·강사·학과의 조회·생성·수정·삭제 기능을 유지한다.
- 학생 목록의 정렬·검색·페이지 이동, 통계 화면, 강좌 교재 이미지의 업로드·조회와 변경 알림을 유지한다.
- 웹 앱 하나의 구조를 유지하고, 알림은 웹 앱에서 보내고 받는다.
- SDK 형식 프로젝트와 ASP.NET Core의 시작 구성, DI, 미들웨어, 설정 및 정적 파일로 전환한다.
- Data Protection 키를 비공개 Blob에 보존하고 앱 이름을 고정한다. 새 수정 버전에서도 쿠키와 위조 방지 토큰을 처리할 수 있어야 한다.
- 메시지 중복 수신, 재시도, dead-letter 및 종료 시 처리 동작을 정한다.

#### Tooling and Plan Contents

- azd, Bicep 및 로컬 컨테이너 엔진을 사용한다.
- 대상 프레임워크는 .NET 10 (`net10.0`)으로 고정한다. 더 새로운 SDK가 설치되어 있어도 목표 버전을 변경하지 않고 미리 보기 버전을 사용하지 않는다.
- 하나의 계획에 기준 테스트, 업그레이드, Azure 코드, azd 산출물을 순서대로 포함한다.
- 계획에 변경 파일, 버전 선택 근거, 검증 명령, 중단 기준 및 복구 기준을 명시한다.

### Execution Scope and Approval

- 계획 범위는 현재 승인된 계획의 작업으로 제한한다. 설치와 외부 서비스 사용은 별도로 승인받는다.
- Azure 리소스 생성, DB 변경 및 데이터 이전, 이미지 게시, 배포와 삭제는 계획 실행에 포함하지 않는다. 참가자가 별도 승인 후 직접 실행한다.
- 새 데모 DB의 스키마와 초기 데이터는 참가자가 승인한 뒤 직접 실행하는 별도 절차로 준비한다.

## Validation & Quality Gates

### Pipeline Gates

- Windows의 PowerShell 7에서 명령을 실행한다.
- 원본은 `../scripts/run-dotnet-original.ps1`이 사용하는 MSBuild로 빌드한다. 업그레이드한 앱은 .NET 10 SDK로 빌드하고 테스트한다.
- 실행한 도구 버전, 종료 코드 및 실제 테스트 수를 기록한다.
- 실제 실행 결과와 실행하지 않은 통합 테스트를 구분한다.
