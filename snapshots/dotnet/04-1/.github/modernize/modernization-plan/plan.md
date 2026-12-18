# Modernization Plan: Contoso University to Linux Azure Container Apps

**Project**: ContosoUniversity

## Technical Framework

- **Language**: C#; .NET Framework 4.8 원본
- **Framework**: ASP.NET MVC 5 / EF Core 3.1.32에서 ASP.NET Core MVC / EF Core로 전환
- **Build Tool**: 원본은 MSBuild, 현대화 앱은 .NET 10 SDK와 SDK-style 프로젝트
- **Database**: LocalDB에서 Azure SQL Database로 이전
- **Key Dependencies**: ASP.NET MVC, EF Core 3.1.32, Microsoft.Data.SqlClient 2.1.4, MSMQ, 로컬 파일 저장소
- **Target**: Linux Azure Container Apps; .NET 10 (`net10.0`)

## Overview

ContosoUniversity는 ASP.NET MVC 5와 EF Core 3.1.32로 구현된 단일 웹 앱입니다. 계획은 원본 빌드와 동작 기준을 먼저 기록하고, 그 기준을 유지하면서 .NET 10 ASP.NET Core MVC로 업그레이드하며, Azure 서비스 연동과 배포 산출물을 순서대로 준비합니다.

새 아키텍처는 다음을 보존합니다.

- 학생, 강좌, 강사, 학과의 조회·생성·수정·삭제와 목록 정렬·검색·페이지 이동
- 강좌 교재 이미지 업로드·조회와 생성·수정·삭제 알림
- 학과 동시성 충돌과 기존 Razor 화면 및 유효성 검사
- 단일 웹 앱 구조와 웹 앱 내부의 알림 보내기·받기 흐름

## Migration Impact Summary

| Application | Original Service | New Azure Service | Authentication | Comments |
|---|---|---|---|---|
| ContosoUniversity | .NET Framework 4.8 / IIS Express | Linux ACA | Managed Identity | Razor 구조와 CRUD 동작 유지 |
| SchoolContext | LocalDB | Azure SQL Database | Managed Identity / Entra admin for init | 앱 시작 시 스키마 변경 금지 |
| NotificationService | MSMQ | Azure Service Bus | Managed Identity | 중복, 재시도, dead-letter, 종료 처리 명시 |
| Course image files | 로컬 드라이브 경로 | 비공개 Blob Storage | Managed Identity | 공개 Blob과 무기한 SAS 금지 |
| Data Protection | 로컬 키 저장소 | 비공개 Blob | Managed Identity | 앱 이름 고정 |

## Sequence and Validation Gates

1. **원본 기준 기록**: 원본에는 테스트 프로젝트가 없습니다. `../scripts/run-dotnet-original.ps1`이 사용하는 MSBuild로 원본 빌드를 검증하고, 화면·CRUD·검색·페이지 이동·이미지·알림의 동작 기준을 기록합니다. 빌드 실패 또는 기준 기록 미완료이면 다음 단계로 진행하지 않습니다.
2. **.NET 10 업그레이드**: SDK-style 프로젝트와 ASP.NET Core 시작 구성, DI, 미들웨어, Razor 및 정적 파일로 전환합니다. 이 단계에서 회귀 테스트 프로젝트를 작성하고 실행합니다.
3. **Azure 연동 변환**: Azure SQL, Service Bus, 비공개 Blob과 Data Protection 키 저장소를 구현하고 단위 테스트를 추가합니다. Windows 전용 의존성과 드라이브 문자 경로를 제거합니다.
4. **보안 검증**: CVE와 비밀정보 노출을 검사하고 관리 ID와 최소 권한을 확인합니다.
5. **배포 산출물**: Dockerfile, `azure.yaml`, Bicep과 별도 DB 초기화 절차를 준비합니다. 이미지는 로컬 컨테이너 엔진으로 빌드합니다.
6. **참가자 실행 절차**: Azure 리소스 생성과 배포는 계획 실행에 포함하지 않습니다. 참가자가 azd로 리소스 생성, 이미지 게시와 배포를 별도 승인 후 진행합니다.

각 단계는 빌드, 테스트 또는 산출물 검증이 실패하면 후속 단계를 시작하지 않습니다.

## Package and Compatibility Decisions

- 목표 프레임워크는 항상 `net10.0`입니다.
- EF Core는 ASP.NET Core 호환성을 확인한 뒤 EF Core 10 계열로 통일하고, TPH 상속, 복합 키, 일대일 관계, SQL Server 모델과 쿼리 번역을 회귀 기준과 대조합니다.
- 원본 EF Core 3.1.32와 Microsoft.Data.SqlClient 2.1.4는 취약점 및 호환성 때문에 유지하지 않습니다. 최종 버전은 NuGet 호환성 검증과 빌드 결과로 확정하며, 버전 근거와 변경 파일을 작업 결과에 기록합니다.
- ASP.NET MVC 5/Razor 패키지와 `Microsoft.AspNet.Web.Optimization`은 ASP.NET Core MVC 및 표준 정적 파일로 대체합니다.
- Azure SDK 패키지와 EF Core, Newtonsoft.Json 등 버전은 호환성 트리와 실제 빌드 결과를 기준으로 선택합니다. 수동 assembly binding redirects와 프레임워크 포함 패키지는 제거합니다.

## Azure and Operational Requirements

- SQL 인증은 관리 ID를 사용합니다. DB 초기화 계정은 별도 Entra 관리자 역할로 한정하고, ARM 역할과 DB 권한을 구분합니다.
- Azure SQL 스키마와 초기 데이터는 앱 시작 시 생성하거나 변경하지 않습니다. 로컬 PC의 Azure CLI에 Entra 관리자로 로그인한 후 `sqlcmd`로 별도 DB 초기화 스크립트를 실행합니다.
- Service Bus는 같은 웹 앱의 내부 프로듀서와 소비자로 사용합니다. 중복 수신을 억제하고 재시도, 재해 데드레터 이동, 종료 시 메시지 처리를 명시합니다.
- 강좌 이미지는 비공개 Blob에 저장하고 애플리케이션이 짧은 수명 범위 안의 접근 가능 URL 또는 서버 프록시 조회를 사용합니다.
- Data Protection 키는 고정 앱 이름과 비공개 Blob 컨테이너에 보존합니다.
- 컨테이너는 Linux 이미지를 로컬 엔진으로 빌드하며 원격 빌드나 ACR Tasks를 사용하지 않습니다.

## Explicitly Excluded from Execution

- Azure 리소스 생성 및 삭제
- Azure SQL 스키마 변경, 초기 데이터 삽입 및 데이터 이전
- 컨테이너 이미지 게시
- Azure Container Apps 배포

이 작업은 참가자가 별도 절차에서 azd로 승인 후 직접 수행합니다.

## Open Questions & Questionnaire

- [x] 대상 프레임워크 → A: .NET 10 (`net10.0`)
- [x] 대상 컴퓨팅 → A: Linux Azure Container Apps
- [x] 데이터베이스 → A: Azure SQL Database
- [x] 파일과 키 저장소 → A: 비공개 Blob Storage
- [x] 메시징 → A: Azure Service Bus
- [x] 인증 → A: 관리 ID와 최소 권한
- [x] 원본 테스트 기준 → A: 원본에는 테스트 프로젝트가 없으므로 빌드 성공과 동작 기준 기록만 수행
- [x] 회귀 테스트 시점 → A: .NET 10 업그레이드 단계에서 작성 및 실행
- [x] 실제 Azure 실행 범위 → A: 계획 및 산출물만 준비하고 실제 리소스 생성·이전·게시·배포는 제외
