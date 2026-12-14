# Targets

## Target Frameworks

| Language | Target Version | Notes |
|----------|---------------|-------|
| .NET | .NET 10 (`net10.0`) | ASP.NET Core MVC 사용 |

## Target Compute Services

| Platform | Use When |
|----------|----------|
| Azure Container Apps (Linux) | 현대화한 웹 앱의 최종 실행 환경 |

## Target Data Services

| Service | Use When |
|---------|----------|
| Azure SQL Database | LocalDB에서 이전할 때 |
| 비공개 Blob Storage | 로컬 파일 저장소를 이전하고, 이미지와 Data Protection 키를 저장할 때 |

## Target Integration Services

| Service | Use When |
|---------|----------|
| Azure Service Bus | MSMQ 메시징을 이전할 때 |

## Target Libraries

| Category | Source | Target | Notes |
|----------|--------|--------|-------|
| 데이터 액세스 | Entity Framework Core 3.1 | 호환되는 새 Entity Framework Core 버전 | 버전 선택 근거와 호환성을 확인하고 쿼리 번역 및 스키마 차이를 검토한다. 정확한 대상 버전은 출처에 지정되지 않았다. |
