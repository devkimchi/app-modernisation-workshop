# .NET 트랙: Contoso University

[전체 목차](../../README.md) | [다음: 준비](00-setup.md) | [문제 해결](08-troubleshooting.md)

## 목표

.NET Framework 4.8/ASP.NET MVC 5 앱을 **.NET 10**/ASP.NET Core MVC로 업그레이드하고 Azure 서비스와 연동합니다. 이후 Linux 컨테이너로 ACA에 배포합니다. 기존 화면과 학생, 강좌, 강사, 학과 관리 기능은 유지합니다.

## 순서

| 순서 | 실습 | 완료 시 확인할 것 |
| --- | --- | --- |
| 0 | [준비](00-setup.md) | 저장소 생성과 복제, 사전 점검과 보완, Modernize CLI 준비 및 샘플 다운로드 |
| 1 | [원본 로컬 실행](01-run-locally.md) | .NET Framework 4.8 앱의 화면, LocalDB와 MSMQ 동작 확인 및 원본 상태 커밋 |
| 2 | [평가와 계획](02-assess-and-plan.md) | 평가 결과, rulebook, 단일 현대화 계획 |
| 3 | [.NET 10 업그레이드](03-upgrade.md) | .NET 10 빌드와 기존 기능의 회귀 테스트 |
| 4 | [Azure 서비스 이전](04-migrate-azure-services.md) | Azure SQL, Service Bus, 비공개 Blob 연동 코드와 단위 테스트, Windows 전용 의존성 제거 |
| 5 | [azd 배포 준비](05-prepare-azd.md) | Dockerfile, `azure.yaml`, Bicep 및 비용과 권한 검토 |
| 6 | [ACA 배포](06-deploy-aca.md) | 프로비저닝, 로컬 이미지 빌드, 배포, 실제 기능 확인 |
| 7 | [정리](07-cleanup.md) | Azure 리소스와 로컬 실습 프로세스 정리 |
| 8 | [문제 해결](08-troubleshooting.md) | 진행 중 발생한 오류의 원인과 조치 확인 |

Windows의 PowerShell 7 터미널에서 진행합니다. 원본 앱은 워크숍 스크립트가 찾은 MSBuild와 IIS Express로 빌드하고 실행하므로 Visual Studio IDE를 열 필요는 없습니다.

Copilot app 터미널에서 Modernize CLI로 앱을 평가하고 하나의 현대화 계획을 작성합니다. CLI 화면에서 계획을 검토한 뒤 실행합니다. 실제 Azure 배포와 정리는 참가자가 azd로 직접 진행합니다.

각 실습의 완료 조건에 따라 실제 앱 동작을 확인하세요. 문제가 생기면 [문제 해결](08-troubleshooting.md)을 참고하세요.
