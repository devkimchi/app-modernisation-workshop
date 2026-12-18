# Policies

## Security Requirements

### Authentication & Authorization

- 관리 ID와 최소 권한을 사용한다.
- Bicep은 web과 worker에 서로 다른 사용자 할당 관리 ID를 연결하는 구성을 기본으로 하되, 매개변수로 시스템 할당 관리 ID로도 전환할 수 있게 만든다.
- 시스템 할당 관리 ID를 사용할 때는 앱을 레지스트리 설정 없이 먼저 만들고 AcrPull 역할을 부여한 뒤 레지스트리를 설정한다.
- DB 내부의 보안 주체(principal)와 권한은 ARM 역할과 구분한다.
- 이전 작업을 수행할 계정도 별도로 정한다.

### Secrets Management

- 비밀정보는 코드, 설정과 Git에 저장하지 않는다.

### Encryption

- TLS를 사용한다.

## Guardrails (Hard Boundaries)

### Prohibited Technologies

| Technology | Reason | Approved Alternative |
|-----------|--------|---------------------|
| AKS | 최종 환경은 Linux Azure Container Apps | Azure Container Apps |
| App Service | 최종 환경은 Linux Azure Container Apps | Azure Container Apps |
| 원격 빌드, ACR Tasks, az acr build | 금지 | 로컬 컨테이너 엔진 |
| EA 버전 JDK | 정식 JDK 25만 사용 | 정식 JDK 25 |
| 유료 지원이나 저장소를 전제로 한 Spring Boot 구성 | 전제하지 않는다 | |

### Prohibited Patterns

| Pattern | Reason | Approved Alternative |
|---------|--------|---------------------|
| Blob을 공개하거나 무기한 SAS URL로 우회 | 금지 | 비공개 Blob |
| 테스트를 삭제하거나 건너뛰고 성공한 것으로 처리 | 금지 | 실제 실행 결과 기록 |
| `infra/sql/001-schema.sql`에 DB 사용자 생성, `GRANT`, `pgaadauth_*` 함수, `<...>` 자리 표시자, psql 변수 포함 | 워크숍 스크립트가 처리 | 워크숍 스크립트 |
| 계획 실행에 Azure 리소스 생성, DB 변경과 데이터 이전, 이미지 게시, 배포와 삭제 포함 | 참가자가 별도 승인 후 직접 실행 | 참가자의 별도 승인 후 직접 실행 |
| 승인 없는 S3 데이터 이전과 AWS 접근 | 별도 승인 필요 | 별도 승인 |

### Required Elements

#### Cloud Resources

- azd, Bicep과 로컬 컨테이너 엔진을 사용한다.
- 앱의 테이블과 인덱스만 담은 DB 초기화 SQL은 `infra/sql/001-schema.sql` 파일로 생성한다.
- 메시지 중복 수신, 재시도, dead-letter와 종료 시 처리 동작을 유지한다.

## Validation & Quality Gates

### Pipeline Gates

- Windows는 PowerShell 7에서 `. ../scripts/use-java.ps1 -Jdk 8` 또는 `-Jdk 25`로, macOS/Linux는 `source ../scripts/use-java.sh --jdk 8` 또는 `--jdk 25`로 JDK를 먼저 선택한다.
- 같은 셸에서 Maven Wrapper를 사용하고 버전, 종료 코드와 실제 테스트 수를 기록한다.
- 하나의 계획에 기준 테스트, 업그레이드, Azure 코드, azd 산출물을 순서대로 포함한다.
- 계획에 변경할 파일, 버전 선택 근거, 검증 명령과 중단 및 복구 기준을 명시한다.
- 실제 실행 결과와 실행하지 않은 통합 테스트를 구분한다.
