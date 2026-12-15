# Targets

## Target Frameworks

| Language | Target Version | Notes |
|----------|---------------|-------|
| Java | 정식 JDK 25 (Java 8에서 업그레이드) | EA 버전은 사용하지 않는다. |
| Spring Boot | 4.1.2 | JDK 25와 라이브러리의 호환성 및 지원 조건을 확인한다. 다른 안정 버전이 필요하면 근거를 제시하고 변경 승인을 받는다. |

## Target Compute Services

| Platform | Use When |
|----------|----------|
| Linux Azure Container Apps | 최종 환경 |

## Target Data Services

| Service | Use When |
|---------|----------|
| Azure Database for PostgreSQL Flexible Server | PostgreSQL 이전 |
| 비공개 Azure Blob Storage | 로컬 파일과 S3 이전 |

## Target Integration Services

| Service | Use When |
|---------|----------|
| Azure Service Bus | RabbitMQ 이전 |

## Target Libraries

| Category | Source | Target | Notes |
|----------|--------|--------|-------|
| Database | PostgreSQL | Azure Database for PostgreSQL Flexible Server | |
| Messaging | RabbitMQ | Azure Service Bus | |
| Storage | 로컬 파일, S3 | 비공개 Azure Blob Storage | |
