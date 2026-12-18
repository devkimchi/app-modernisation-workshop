# Charter

## Metadata

| Field | Value |
|-------|-------|
| Rulebook Name | Java ACA 워크숍 현대화 기준 |

## Scope

### Covered Applications and Languages

Java 애플리케이션(web, worker)을 대상으로 한다.

### Constraints

- 현재 승인한 계획의 작업 범위만 수행한다.
- 설치와 외부 서비스 사용은 별도로 승인받는다.
- web과 worker, 기존 화면, 업로드, 파일 조회와 비동기 썸네일 동작을 유지한다.
- 불필요한 프런트엔드 재작성은 하지 않는다.
- dev 프로필의 업로드는 DB에 메타데이터를 기록하지 않는다. dev 프로필을 사용하지 않는 S3 처리 경로의 DB 기록과 조회는 별도 이전 대상이며, 로컬에서 확인한 원본 기능과 구분한다.

## Modernization Strategy (6R Guidelines)

| Application Type | Default Strategy | Override Conditions |
|------------------|-----------------|---------------------|
| Java 애플리케이션 (web, worker) | Refactor: Java 8에서 JDK 25로 업그레이드하고 Azure 서비스로 이전한 뒤 Linux Azure Container Apps로 Replatform | 다른 안정 버전이 필요하면 근거를 제시하고 변경 승인을 받는다. |
