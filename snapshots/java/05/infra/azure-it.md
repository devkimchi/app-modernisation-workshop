# Azure 통합 테스트 실행 안내 (`azure-it`)

이 문서는 배포된 Azure 리소스(PostgreSQL Flexible Server, 비공개 Azure Blob Storage, Azure Service Bus)에 실제 연결해 검증하는 `azure-it` 통합 테스트의 준비와 실행 절차를 정리합니다. 기본 빌드(`./mvnw clean verify`)에서는 실행되지 않으며, `-Pazure-it` 프로필과 대화형 승인(`RUN`)이 있을 때만 실행됩니다.

## 실행 계정과 배포된 앱 관리 ID의 구분

- **로컬 테스트 실행 계정:** `az login`으로 로그인한 **사용자 계정**을 `AzureCliCredential`로 사용합니다. 이 테스트 통과만으로 배포된 web/worker 앱의 관리 ID 인증까지 검증되지는 않습니다.
- **배포된 앱 관리 ID:** ACA의 web과 worker 앱은 서로 다른 관리 ID(기본은 사용자 할당 관리 ID, 전환 시 시스템 할당 관리 ID)를 사용하며, 실제 배포 후 E2E 테스트에서 확인합니다.

## 필요한 최소 권한과 네트워크 경로

| 대상 | 필요한 최소 권한(로컬 실행 계정) | 네트워크 경로 |
| --- | --- | --- |
| Azure Database for PostgreSQL Flexible Server | Microsoft Entra 관리자(또는 `image_metadata` 테이블 `SELECT`/`INSERT` 권한을 가진 Entra DB 역할) | 로컬 PC 공인 IP 방화벽 허용 + TLS(`sslmode=verify-full`, `DefaultJavaSSLFactory`) |
| 비공개 Azure Blob Storage | 테스트 대상 컨테이너에 `Storage Blob Data Contributor` | HTTPS (`443`) |
| Azure Service Bus | 테스트 전용 큐(세션 활성화)에 `Azure Service Bus Data Sender` 및 `Azure Service Bus Data Receiver` | HTTPS/AMQP (`443`/`5671`) |

## 필수 환경 변수 (`azd env`)

`AZURE_IT_PG_USER`를 제외한 모든 값은 앱 루트에서 워크숍의 `../scripts/set-java-it-targets.sh` 또는 `../scripts/set-java-it-targets.ps1`로 실제 리소스에서 찾아 `azd` 환경에 저장합니다.

- `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP`
- `AZURE_IT_PG_HOST`, `AZURE_IT_PG_DATABASE` (`AZURE_IT_PG_USER`는 스크립트가 `az account show` 사용자 이름으로 설정)
- `AZURE_IT_BLOB_ENDPOINT`, `AZURE_IT_BLOB_CONTAINER`
- `AZURE_IT_SERVICEBUS_NAMESPACE`, `AZURE_IT_SERVICEBUS_QUEUE` (세션 활성화 테스트 전용 큐; 앱 큐와 달라야 함)
- `AZURE_IT_APP_SERVICEBUS_NAMESPACE`, `AZURE_IT_APP_SERVICEBUS_QUEUE` (앱 큐 충돌 방지 확인용)

## 데이터 읽기/쓰기 범위와 비용

- **쓰기:** `image_metadata` 테이블에 `azure-it-<UUID>` 1건 추가, 테스트 Blob 3건(Blob 테스트 1건 + Service Bus 원본/썸네일 2건) 업로드, 테스트 전용 큐에 세션 메시지 1건 발행.
- **읽기:** 방금 추가한 DB 행, 업로드한 Blob, 컨테이너 익명 접근 속성, 해당 세션 ID의 메시지 1건만 수신 및 완료. 기존 데이터나 앱 큐 메시지는 수정·소비하지 않습니다.
- **예상 비용:** 기존 배포된 PostgreSQL, Storage, Service Bus 리소스에서의 소량 트랜잭션 비용만 발생합니다(새 리소스를 만들지 않음).

## 실행 명령 (앱 루트 `java/`에서 실행)

```bash
# zsh/bash
../scripts/set-java-it-targets.sh
./scripts/run-azure-it.sh
```

```powershell
# PowerShell
../scripts/set-java-it-targets.ps1
./scripts/run-azure-it.ps1
```

## 결과 확인과 수동 정리

- 실행마다 `worker/target/azure-it-reports/run.*/reports/` 아래에 새 보고서가 생성되며, 스크립트는 `PostgresAzureIT`, `BlobAzureIT`, `ServiceBusAzureIT` 각각 `tests="1"`, `failures="0"`, `errors="0"`, `skipped="0"`을 확인합니다.
- 테스트 데이터는 자동 삭제되지 않으며 출력된 `azure-it-<UUID>` 식별자로 별도 승인 후 정리할 수 있습니다.
  - PostgreSQL: `DELETE FROM public.image_metadata WHERE id = '<출력된-ID>';`
  - Blob Storage: `azure-it/<UUID>/...` 경로의 Blob 삭제
