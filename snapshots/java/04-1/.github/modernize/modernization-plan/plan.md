# Modernization Plan: Java 8 웹/워커 앱을 JDK 25 + Linux Azure Container Apps로 현대화

**Project**: assets-manager (web, worker)

> 이 문서는 계획만 담습니다. 실행하지 않았습니다. 상세 작업은 `.metadata/tasks.json`에 있습니다.

---

## Technical Framework

- **Language**: Java 8
- **Framework**: Spring Boot 2.7.18 (Spring Framework 5.x, javax.*)
- **Build Tool**: Maven (Maven Wrapper), 멀티 모듈(web, worker)
- **Database**: PostgreSQL (로컬 localhost, Hibernate `ddl-auto=update`)
- **Key Dependencies**: Spring MVC/Thymeleaf, Spring Data JPA, Spring AMQP(RabbitMQ), AWS SDK v2 S3 2.25.13, Lombok

---

## Overview

> 이 이전은 Java 8 앱을 정식 JDK 25와 Azure 서비스로 옮겨 Linux Azure Container Apps에 배포할 준비를 합니다. 현재 앱은 RabbitMQ, 로컬 파일/S3, 로컬 PostgreSQL을 사용합니다. 새 구조는 다음과 같습니다.
>
> - Java 8 테스트 기준선을 먼저 만들고 JDK 25 업그레이드 뒤 같은 테스트로 회귀를 확인합니다.
> - Service Bus, PostgreSQL Flexible Server, 비공개 Blob을 관리 ID와 최소 권한으로 사용합니다.
> - azd, Bicep, 로컬 컨테이너 엔진으로 배포 산출물만 준비합니다.
>
> 각 단계는 앞 단계의 검증이 통과해야 시작합니다. 실패하면 다음 단계로 진행하지 않습니다.

## Migration Impact Summary

| Application | Original Service | New Azure Service | Authentication | Comments |
|---|---|---|---|---|
| web, worker | Java 8 / Boot 2.7 | JDK 25 / Boot 4.1.2 | - | 정식 JDK, 승인 시만 버전 변경 |
| web, worker | RabbitMQ | Azure Service Bus | Managed Identity | 중복/재시도/dead-letter/종료 유지 |
| web, worker | PostgreSQL | PostgreSQL Flexible Server | Managed Identity (Entra) | TLS, DB principal은 워크숍 스크립트 |
| web, worker | 로컬 파일, S3 | 비공개 Blob Storage | Managed Identity | 공개/무기한 SAS 금지 |
| web, worker | 로컬 실행 | Linux Container Apps | 사용자 할당 MI(기본)/시스템 할당 | 로컬 엔진 빌드, 원격 빌드 금지 |

---

## 작업 순서와 게이트

| # | 작업 | 유형 | 스킬 | 선행 |
|---|---|---|---|---|
| 001 | Java 8 테스트 보강과 기준선 검증 | transform | 없음 | - |
| 002 | JDK 25 + Spring Boot 4.1.2 업그레이드, 로컬 회귀 | upgrade | - | 001 |
| 003 | RabbitMQ → Service Bus (+ 단위 테스트) | transform | migration-amqp-rabbitmq-servicebus, migration-mi-servicebus | 002 |
| 004 | PostgreSQL → Flexible Server 관리 ID | transform | migration-mi-postgresql | 003 |
| 005 | 로컬 파일/S3 → 비공개 Blob | transform | migration-s3-to-azure-blob-storage | 004 |
| 006 | CVE 점검과 수정 | security | validate-cves-and-fix | 005 |
| 007 | Bicep, 관리 ID 모드, `infra/sql/001-schema.sql` | infrastructure (provision=false) | infrastructure-bicep-generation | 006 |
| 008 | Dockerfile, azure.yaml (로컬 빌드) | containerization | containerization | 007 |

> 업그레이드가 보통 첫 작업이지만, 요청에 따라 Java 8 기준 테스트(001)를 먼저 두고 002가 001에 의존합니다. 통합 테스트/baseline 작업은 요청되지 않아 포함하지 않으며, 실행하지 않은 통합 테스트는 결과에 "미실행"으로 구분합니다. 배포 작업(deployment)은 실행 제외 정책에 따라 넣지 않고 참가자 절차로 분리합니다.

### 공통 게이트와 중단/복구

- JDK 선택: macOS/Linux `source ../scripts/use-java.sh --jdk 8|25`, Windows PowerShell 7 `. ../scripts/use-java.ps1 -Jdk 8|25`. 같은 셸에서 `./mvnw`를 쓰고 JDK/Maven 버전, 종료 코드, 실제 테스트 수를 기록합니다.
- 어떤 작업이든 빌드 실패, 테스트 실패, 테스트 수 감소(삭제/@Disabled)가 있으면 즉시 중단하고 다음 작업을 시작하지 않습니다.
- 복구: 작업 단위로 커밋하고 실패 시 해당 작업 변경만 되돌립니다. 002 실패 시 JDK 8 기준선(001)으로 복귀합니다.

### 버전 근거와 호환성

- JDK 25 정식(GA) 사용, EA 금지. Boot 4.x/Spring 7.x는 Java 25와 Jakarta EE 호환(javax→jakarta) 표에 근거합니다.
- Spring Boot 4.1.2는 rulebook 목표입니다. 실행 시 Maven Central에서 존재와 지원 조건을 먼저 확인하고, 부재/비호환이면 중단하여 근거와 함께 다른 안정 버전 승인을 받습니다. 유료 지원/저장소를 전제하지 않습니다.
- 확인 대상: Hibernate 7, Jackson 3(Rabbit/JSON 변환 코드), Lombok, AWS SDK v2, PostgreSQL JDBC, Thymeleaf, Spring Cloud Azure 릴리스 트레인의 Boot 4.1.x 호환.

### 변경 예정 파일

- 모든 단계: `pom.xml`, `web/pom.xml`, `worker/pom.xml`, 두 `application.properties`
- 001: `web/src/test/**`, `worker/src/test/**`, `baseline-java8-results.md`
- 002: 모든 `javax.*` import(ImageMetadata, LocalFileStorageService, LocalFileProcessingService 등), `RabbitConfig`
- 003: web/worker `RabbitConfig`, `AbstractFileProcessingService`, `BackupMessageProcessor`, 발행 서비스
- 004: `ImageMetadata`, 리포지토리, 데이터 소스 설정
- 005: `StorageService`, `AwsS3Service`, `LocalFileStorageService`, `AwsS3Config`, `S3Controller`, worker 처리/`StorageUtil`
- 007: `java/infra/main.bicep`, `main.parameters.json`, `modules/*`, `sql/001-schema.sql`, `README.md`
- 008: `web/Dockerfile`, `worker/Dockerfile`, `.dockerignore`, `java/azure.yaml`

### 보존할 동작

- web/worker 분리, 화면, 업로드, 파일 조회, 비동기 썸네일. 프런트엔드 재작성 없음.
- dev 프로필은 업로드 시 DB 메타데이터를 기록하지 않음. 비dev(S3 처리) 경로의 DB 기록·조회는 별도 이전 대상으로 구분해 검증.
- 메시지 중복 수신, 재시도, dead-letter, 종료 시 처리.

### 보안

- 관리 ID, 최소 권한(Service Bus Sender/Receiver, Blob Data Contributor, AcrPull), TLS. 비밀정보를 코드/설정/Git에 두지 않음.
- Bicep: 기본은 web/worker 각각 사용자 할당 관리 ID, 매개변수로 시스템 할당 전환. 시스템 할당 시 앱을 레지스트리 없이 생성 → AcrPull 부여 → 레지스트리 설정 순서.
- DB 내부 principal/권한은 ARM 역할과 구분하며 워크숍 스크립트(`../scripts`)가 처리. `001-schema.sql`에는 `public` 스키마의 테이블과 인덱스만 포함(사용자 생성, GRANT, `pgaadauth_*`, `<...>`, psql 변수 금지).
- 마이그레이션을 수행할 계정은 참가자 절차에서 별도로 지정.

---

## 실행 제외 — 참가자가 별도 승인 후 azd로 직접 진행

계획 실행에서 다음은 하지 않습니다: Azure 리소스 생성, DB 변경과 데이터 이전, 이미지 게시, 배포와 삭제, AWS 접근과 S3 데이터 이전.

참가자 절차(`infra/README.md`에 작성): (1) `azd auth login`, 구독/위치 선택 → (2) `azd provision`(리소스 생성) → (3) 이전 계정 지정 후 `infra/sql/001-schema.sql` 적용과 DB principal/권한 워크숍 스크립트 실행 → (4) 필요 시 S3→Blob 데이터 이전(별도 승인) → (5) `azd deploy`(로컬 엔진 빌드, 이미지 게시) → (6) 확인 후 `azd down`(삭제, 별도 승인).

## Open Questions & Questionnaire

`ask_user`를 사용할 수 없어 기본값으로 진행했습니다.

- [ ] Spring Boot 4.1.2 실존/호환 여부는 002 실행 시 확인하고, 아니면 승인 요청
- [ ] 로컬 개발(dev)용 파일 저장 구현을 유지할지 Blob(에뮬레이터)로 통일할지는 005에서 코드 분석 후 결정
- [ ] 통합 테스트: 요청되지 않아 제외(단위 테스트만)
