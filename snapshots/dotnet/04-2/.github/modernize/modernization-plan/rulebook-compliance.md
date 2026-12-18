## Rulebook Compliance

| Rulebook | Rule | Status | Task |
|---|---|---|---|
| charter.md | .NET Framework 4.8 / ASP.NET MVC 5 앱을 .NET 10 / ASP.NET Core MVC로 리팩터링 | ✅ COVERED | 002 |
| charter.md | Linux Azure Container Apps의 단일 웹 앱 구조 유지 | ✅ COVERED | 003, 006 |
| targets.md | 대상 프레임워크 net10.0 고정 | ✅ COVERED | 002 |
| targets.md | 대상 컴퓨팅 Linux Azure Container Apps | ✅ COVERED | 006 |
| targets.md | 데이터베이스 Azure SQL Database | ✅ COVERED | 003, 005 |
| targets.md | 로컬 파일과 Data Protection 키용 비공개 Blob Storage | ✅ COVERED | 003, 005 |
| targets.md | Azure Service Bus 메시징 | ✅ COVERED | 003, 005 |
| targets.md | EF Core 호환 버전 선택 근거와 쿼리·스키마 검토 | ✅ COVERED | 002 |
| policies.md | 관리 ID와 최소 권한 및 TLS | ✅ COVERED | 003, 004, 005 |
| policies.md | DB 내부 사용자와 ARM 역할 구분 및 초기화 계정 분리 | ✅ COVERED | 003, 005 |
| policies.md | 비밀정보를 코드·설정·Git에 저장하지 않음 | ✅ COVERED | 004 |
| policies.md | System.Web 제거 | ✅ COVERED | 002, 003 |
| policies.md | MSMQ 제거 및 Service Bus 사용 | ✅ COVERED | 002, 003, 005 |
| policies.md | LocalDB 제거 및 Azure SQL 사용 | ✅ COVERED | 003, 005 |
| policies.md | Windows 레지스트리 제거 | ✅ COVERED | 003 |
| policies.md | 드라이브 문자 경로 제거 | ✅ COVERED | 003 |
| policies.md | Windows 컨테이너 사용 금지 | ✅ COVERED | 006 |
| policies.md | AKS 사용 금지 | ✅ COVERED | 006 |
| policies.md | App Service 사용 금지 | ✅ COVERED | 006 |
| policies.md | 별도 SPA 금지 | ✅ COVERED | 002 |
| policies.md | 별도 worker 금지 | ✅ COVERED | 003 |
| policies.md | 공개 Blob 또는 무기한 SAS 금지 | ✅ COVERED | 003 |
| policies.md | 앱 시작 시 EnsureCreated/EnsureDeleted/자동 초기 데이터 금지 | ✅ COVERED | 003, 005 |
| policies.md | 원격 빌드와 ACR Tasks 금지 | ✅ COVERED | 006 |
| policies.md | 테스트 건너뛰기 금지 | ✅ COVERED | 001, 002, 003 |
| policies.md | 기존 Razor 화면과 CRUD 보존 | ✅ COVERED | 002 |
| policies.md | 학생 목록 정렬·검색·페이지 이동 보존 | ✅ COVERED | 002 |
| policies.md | 강좌 교재 이미지 업로드·조회와 변경 알림 보존 | ✅ COVERED | 002, 003 |
| policies.md | SDK-style 프로젝트와 ASP.NET Core 시작 구성·DI·미들웨어·설정·정적 파일 전환 | ✅ COVERED | 002 |
| policies.md | Data Protection 키 비공개 Blob 보존 및 앱 이름 고정 | ✅ COVERED | 003 |
| policies.md | 메시지 중복 수신, 재시도, dead-letter, 종료 시 처리 | ✅ COVERED | 003 |
| policies.md | azd와 Bicep 사용 및 로컬 컨테이너 엔진 빌드 | ✅ COVERED | 005, 006 |
| policies.md | 원본은 지정 MSBuild로 빌드 | ✅ COVERED | 001 |
| policies.md | 업그레이드 앱은 .NET 10 SDK로 빌드·테스트 | ✅ COVERED | 002, 003 |
| policies.md | 버전·종료 코드·실제 테스트 수 기록 | ✅ COVERED | 001, 002, 003 |
| policies.md | 계획에 변경 파일, 버전 근거, 검증 명령, 중단·복구 기준 명시 | ✅ COVERED | plan.md, 002, 006 |
| policies.md | Azure 리소스 생성·DB 변경·데이터 이전·이미지 게시·배포를 실행 작업에서 제외 | ✅ COVERED | 005, 006 |
| policies.md | 새 데모 DB 스키마와 초기 데이터는 참가자 승인 뒤 별도 절차로 준비 | ✅ COVERED | 003, 005 |

**COVERED: 38/38 · VIOLATED: 0/38 · NOT COVERED: 0/38**
