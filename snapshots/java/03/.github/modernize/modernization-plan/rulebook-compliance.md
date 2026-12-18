## Rulebook Compliance

| Rulebook | Rule | Status | Task |
|----------|------|--------|------|
| targets.md | 정식 JDK 25, EA 금지 | ✅ COVERED | 002, 008 |
| targets.md | Spring Boot 4.1.2 (호환 확인, 변경 시 승인) | ✅ COVERED | 002 |
| targets.md | Linux Azure Container Apps | ✅ COVERED | 007, 008 |
| targets.md | PostgreSQL Flexible Server | ✅ COVERED | 004, 007 |
| targets.md | 비공개 Blob (로컬 파일, S3) | ✅ COVERED | 005, 007 |
| targets.md | RabbitMQ → Service Bus | ✅ COVERED | 003, 007 |
| policies.md | 관리 ID, 최소 권한 | ✅ COVERED | 003, 004, 005, 007 |
| policies.md | 사용자 할당 MI 기본, 매개변수로 시스템 할당 전환 | ✅ COVERED | 007 |
| policies.md | 시스템 할당 시 레지스트리 없이 생성 → AcrPull → 레지스트리 설정 | ✅ COVERED | 007 |
| policies.md | DB principal/권한과 ARM 역할 구분, 이전 계정 별도 지정 | ✅ COVERED | 004, 007 |
| policies.md | 비밀정보 코드/설정/Git 금지, TLS | ✅ COVERED | 003, 004, 005, 007 |
| policies.md | AKS/App Service 금지 | ✅ COVERED | 007, 008 |
| policies.md | 원격 빌드/ACR Tasks/az acr build 금지, 로컬 엔진 | ✅ COVERED | 008 |
| policies.md | 공개 Blob/무기한 SAS 금지 | ✅ COVERED | 005, 007 |
| policies.md | 테스트 삭제/건너뛰기 금지, 실제 결과 기록 | ✅ COVERED | 001, 002 |
| policies.md | `001-schema.sql` 금지 내용(사용자, GRANT, pgaadauth, 자리 표시자, psql 변수) 제외 | ✅ COVERED | 007 |
| policies.md | 실행에 리소스 생성/DB 변경/게시/배포/삭제 제외 | ✅ COVERED | 007 (provision=false), 008, plan.md 참가자 절차 |
| policies.md | S3 이전/AWS 접근은 승인 필요 | ✅ COVERED | 005 |
| policies.md | azd, Bicep, 로컬 엔진, `infra/sql/001-schema.sql` 생성 | ✅ COVERED | 007, 008 |
| policies.md | 메시지 중복/재시도/dead-letter/종료 동작 유지 | ✅ COVERED | 003 |
| policies.md | JDK 선택 스크립트, 같은 셸 Maven Wrapper, 버전/종료 코드/테스트 수 기록 | ✅ COVERED | 001, 002 |
| policies.md | 기준 테스트→업그레이드→Azure 코드→azd 순서, 파일/근거/명령/중단·복구 명시 | ✅ COVERED | 001–008, plan.md |
| policies.md | 실제 실행과 미실행 통합 테스트 구분 | ✅ COVERED | plan.md |
| charter.md | web/worker, 화면, 업로드, 조회, 썸네일 유지, 프런트 재작성 금지 | ✅ COVERED | 001, 002, 005 |
| charter.md | dev 업로드 DB 미기록, 비dev 경로 구분 | ✅ COVERED | 001, 004 |
| charter.md | 승인된 계획 범위만 수행, 설치/외부 서비스 별도 승인 | ✅ COVERED | plan.md |

**COVERED: 25/25  ·  VIOLATED: 0/25  ·  NOT COVERED: 0/25**
