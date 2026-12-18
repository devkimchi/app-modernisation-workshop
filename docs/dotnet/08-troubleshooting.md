# 문제 해결

[전체 목차](../../README.md) | [.NET 목차](README.md)

## 먼저 오류 위치를 구분하기

오류가 난 명령, 실행 폴더와 셸, 선택한 컨테이너 엔진, 종료 코드와 **비밀정보를 제거한** 로그를 기록합니다. 원본 앱, 업그레이드, Azure 권한, 네트워크 중 어디에서 발생한 문제인지 구분합니다. 관리자 권한으로 실행하거나 네트워크를 전체 개방해 문제를 우회하지 않습니다.

## 사전 점검과 다운로드

| 증상 | 확인과 조치 |
| --- | --- |
| PowerShell 7 누락 | Windows PowerShell 5.1에서 `./scripts/install-prerequisites.ps1 -Track dotnet`을 실행하면 설치를 제안하고 별도 동의를 받습니다. 다른 스크립트는 본 작업을 시작하기 전에 종료합니다. |
| `pwsh`를 찾을 수 없음 | 기본 설치 경로와 갱신된 PATH에서도 찾지 못한 경우입니다. PowerShell 7을 준비하고 새 터미널에서 확인합니다. |
| Windows 스크립트 실행 차단 | `Get-ExecutionPolicy`가 `Restricted`이면 `Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned`를 현재 창에만 적용하고 `./scripts/check-prerequisites.ps1 -Track dotnet`을 다시 실행합니다. 시스템과 사용자 범위는 바꾸지 않습니다. 조직 정책이면 관리자에게 문의합니다. |
| 인코딩 또는 줄바꿈 오류 | `.ps1`은 Windows PowerShell 5.1에서도 올바르게 읽도록 UTF-8 BOM과 LF를 유지합니다. 편집기에서 다시 저장하면서 바뀌었다면 변경 내용을 보존하며 BOM과 LF를 복원합니다. |
| `MANUAL`인데 종료 코드 0 | 수동 항목은 미검증입니다. Copilot 로그인과 사용 권한, RBAC와 쿼터를 직접 확인합니다. |
| 엔진 인자 충돌 | `AZD_CONTAINER_RUNTIME`과 `-ContainerEngine`을 같은 값으로 맞춥니다. |
| 다운로드 대상이 비어 있지 않음 | 숨김 파일과 `.git`도 기존 내용입니다. 기존 파일을 보존하고 새 빈 폴더를 지정합니다. |
| 보호 경로, 심볼릭 링크 또는 junction 오류 | 홈, 파일 시스템 루트, 워크숍 루트와 `docs`, `scripts`, `tests`를 피하고 링크를 거치지 않는 일반 디렉터리를 선택합니다. 자동 삭제로 우회하지 않습니다. |
| Git fetch, 프록시 또는 인증서 오류 | 회사 프록시와 인증서 체인, 지정된 커밋 SHA에 접근할 수 있는지 확인합니다. TLS 검증을 끄거나 다운로드 대상을 최신 `main`으로 바꾸지 않습니다. |
| 다운로드 도중 디스크 오류 | 미완료 파일을 확인하고 새 빈 경로로 재시도합니다. `.workshop-download-*`를 다른 실행이 사용하는지 확인하지 않고 일괄 삭제하지 않습니다. |
| 설치 여부 점검의 `sqlcmd` 항목이 `FAIL` | `Path`에 Go 버전의 `sqlcmd`가 없는 경우입니다. ODBC 버전만 있으면 이 점검을 통과하지 않습니다. `./scripts/install-prerequisites.ps1 -Track dotnet`이나 winget으로 Go 버전을 설치한 뒤 새 PowerShell 창에서 `Get-Command sqlcmd -All | Select-Object Source`를 실행해 Go 버전의 설치 경로(기본값 `C:/Program Files/SqlCmd`)가 목록에 있는지 확인합니다. 점검과 DB 초기화 스크립트는 이 목록에서 Go 버전을 찾아 사용하므로 `Path`의 순서를 바꾸거나 기존 ODBC 버전을 삭제하지 않아도 됩니다. |

점검 종료 코드 `0`은 필수 자동 검사 통과, `1`은 환경 검사 실패, `2`는 인자 오류를 뜻합니다. PowerShell에서는 `$LASTEXITCODE`로 확인합니다. 실제 앱 실행, `linux/amd64` 이미지 빌드와 배포 성공 여부는 별도 실습에서 확인합니다. 다운로드 직전 점검이 실패하면 다운로드하지 않습니다. 준비 절차는 [실습 준비](00-setup.md)를 따릅니다.

## 사전 준비 수동 복구

앞서 거부했거나 실패한 작업 중 필요한 것만 다시 수행하고 같은 환경에서 점검합니다. 모든 설치와 업데이트는 항목별 동의를 받습니다. CI나 비대화형 환경에서는 자동 승인하거나 실행하지 않습니다.

### Windows 도구와 .NET SDK

필요한 업데이트는 워크숍 루트에서 `./scripts/install-prerequisites.ps1 -Track dotnet -Update`를 실행해 항목별로 승인합니다. 누락된 도구만 설치하려면 `-Update`를 생략합니다. Windows PowerShell 5.1에서 이 스크립트를 실행하면 PowerShell 7 설치만 제안하며, winget 자체는 설치하지 않습니다.

- **.NET 10 SDK**: `dotnet --list-sdks`로 정식 10.x SDK가 있는지 확인합니다. 런타임만 설치했거나 미리 보기 SDK만 있으면 점검을 통과하지 않습니다. 업데이트는 설치된 버전이 winget의 최신 정식 10.x보다 낮을 때만 별도 동의를 받아 진행합니다. 다른 메이저 버전의 SDK와 `global.json`은 바꾸지 않지만, 같은 기능 밴드의 이전 패치는 설치 관리자가 교체할 수 있습니다.
- **PowerShell 업데이트**: 실행 경로, MSI 등록 정보와 winget 출처가 일치하는 정식 PowerShell 7 설치본에만 업데이트를 제안합니다. Store나 ZIP 등 스크립트가 관리 방식을 확인할 수 없는 설치본은 원래 설치 방법으로 업데이트합니다. 업데이트가 예약됐더라도 완료된 것은 아니며, 스크립트는 종료 코드 1로 멈춥니다. 현재 pwsh를 닫은 뒤 업데이트 프로세스의 `PASS` 또는 `FAIL`을 확인하고 새 터미널에서 다시 점검합니다.
- **Azure CLI, azd, GitHub CLI, Modernize CLI와 Go 버전의 sqlcmd**: 누락된 도구는 winget으로 설치하며 기존 설치본 업데이트는 원래 설치 관리자를 사용합니다.

설치 스크립트는 OS 전체를 업그레이드하거나 자동으로 다시 시작하지 않습니다. 관리자 승인과 winget 약관은 직접 확인합니다.

### Node.js 설치와 활성화

워크숍 기준은 **Node.js 22 이상**입니다. 없거나 22 미만이면 22.x를 추가합니다. 업데이트할 때는 같은 메이저 버전에서 가장 최신인 정식 버전을 선택합니다. 기존 버전은 삭제하지 않습니다.

- nvm-windows가 없으면 winget의 `AuthorSoftware.NVMWindows` 설치부터 제안합니다. 2.x는 `nvm config get root mode --json`의 루트와 shim 및 링크 경로를, 1.x는 `NVM_HOME`, `NVM_SYMLINK`, `settings.txt`와 활성 `node.exe`를 확인합니다.
- 다른 방식으로 설치한 Node.js나 일반 디렉터리가 해당 경로에 있으면 자동으로 덮어쓰지 않습니다. [nvm-windows 안내](https://github.com/nvm-windows/nvm)를 참고해 기존 설치 방식을 확인하고 직접 전환합니다.
- 설치와 `nvm use`를 통한 버전 선택은 각각 동의를 받습니다. 버전을 선택하면 Windows에서 공통으로 사용하는 Node.js 버전이 바뀌어 이후 터미널에도 영향을 줍니다. 이미 실행 중인 Node 프로세스는 바뀌지 않습니다.
- 2.x에서 `auto_install=true`이면 점검만으로 설치가 시작될 수 있어 스크립트가 중단합니다. `nvm config get auto_install --json`으로 확인하고 설정 변경은 직접 결정합니다. `.nvmrc`, `.node-version`, `package.json`은 수정하지 않습니다. Windows에서 선택한 버전과 프로젝트에서 실제 사용하는 버전이 다르면 실패로 알립니다.

`npx`로 도구 서버를 다운로드하지 못하면 Node.js와 npm의 실제 경로, 네트워크, 프록시와 npm 레지스트리 설정을 확인합니다. 도구 서버 오류가 나면 .NET 10 SDK의 경로도 함께 확인합니다. TLS 검증을 끄지 않습니다. 오류 메시지와 비밀정보를 제거한 로그를 기록합니다. 패키지 다운로드에 성공했더라도 전체 현대화가 성공한 것은 아닙니다.

### Azure 인증과 공급자 등록

로그인 누락, 권한 부족과 네트워크 문제를 먼저 구분합니다. Azure CLI와 azd 인증은 별개입니다. 필요한 로그인, 구독 변경과 확장 설치는 각각 승인한 뒤 직접 실행합니다.

```powershell
# PowerShell
az login
az account list --output table
az account set --subscription "<본인-구독-ID>"
az account show --query "{name:name,subscriptionId:id,tenantId:tenantId}" --output table
az extension add --name containerapp --upgrade
azd auth login
azd auth login --check-status
```

공급자 등록에 실패하면 대상 구독과 등록 권한을 확인합니다. 오류 메시지에 표시된 미등록 공급자만 등록합니다. 이 작업은 구독 설정을 변경하며, `--wait`로 등록 완료를 기다리는 데 시간이 걸릴 수 있습니다.

```powershell
# PowerShell
az provider register --namespace "<미등록-공급자>" --wait
az provider show --namespace "<미등록-공급자>" --query registrationState --output tsv
```

공통으로 필요한 공급자는 `Microsoft.App`, `Microsoft.OperationalInsights`, `Microsoft.Storage`, `Microsoft.ContainerRegistry`, `Microsoft.ServiceBus`이며, .NET 트랙에는 `Microsoft.Sql`도 필요합니다. 네트워크 리소스를 추가하면 `Microsoft.Network` 등도 확인합니다. 로그인이나 공급자 등록에 성공해도 역할 할당, DB Entra 관리자 설정이나 DB 내부 사용자 생성에 필요한 권한까지 보장되지는 않습니다.

### .NET Framework 빌드 구성 요소

기본 MSBuild만으로는 원본 웹 프로젝트를 빌드할 수 없습니다. Visual Studio Installer에서 Visual Studio의 `Microsoft.VisualStudio.Workload.NetWeb` 또는 Build Tools의 `Microsoft.VisualStudio.Workload.WebBuildTools` 워크로드를 준비합니다. 설치본에 다음 파일이 있어야 합니다.

- `MSBuild/Current/Bin/MSBuild.exe`
- `MSBuild/Microsoft/VisualStudio/v17.0` 또는 `v18.0` 아래의 `WebApplications/Microsoft.WebApplication.targets`

IIS Express에는 실행 파일과 함께 `AppServer/applicationhost.config` 템플릿이 필요합니다. 원본은 .NET Framework용 MSBuild와 IIS Express로 빌드하고 실행하며, `dotnet build`나 `dotnet run`으로 대신하지 않습니다.

원본 README와 `packages.config`에는 4.8.2가 표시되지만, 고정 커밋의 프로젝트 대상은 `v4.8`입니다. **4.8 이상 런타임과 4.8 Targeting Pack**을 각각 준비합니다. 4.8.1 런타임만으로는 4.8 Targeting Pack을 대체할 수 없습니다. [공식 버전 확인 안내](https://learn.microsoft.com/dotnet/framework/migration-guide/how-to-determine-which-versions-are-installed)를 따르고, 4.8.2 설치 파일을 출처가 불분명한 사이트에서 받지 마세요.

## .NET 로컬 실행

| 증상 | 확인과 조치 |
| --- | --- |
| Framework 참조 어셈블리 누락 | 런타임과 별개로 **4.8 Targeting Pack**을 설치합니다. 4.8.2 설치 파일을 찾거나 프로젝트의 대상 프레임워크를 임의로 바꾸지 않습니다. |
| `framework-build` 검사 실패 | Visual Studio 2022/2026 또는 Build Tools를 사용할 수 있습니다. `vswhere`로 찾은 설치본의 MSBuild 실행 파일과 `WebApplications/Microsoft.WebApplication.targets`를 확인합니다. Build Tools에는 Web development build tools 워크로드가 필요합니다. IDE를 실행할 필요는 없습니다. |
| MSB4019 또는 웹 타깃 import 실패 | `dotnet build`가 아니라 원본 실행 스크립트가 호출하는 .NET Framework용 MSBuild를 사용합니다. 스크립트는 해당 설치본의 `VSToolsPath`와 `VisualStudioVersion`을 전달합니다. 프로젝트의 import를 삭제해 우회하지 않습니다. |
| 패키지 또는 HintPath 누락 | 원본은 `packages.config`를 사용하며 앱 루트의 `packages`를 참조합니다. 원본 실행 스크립트의 복원 단계(`/t:Restore /p:RestorePackagesConfig=true`)가 성공했는지 먼저 확인하고 프록시와 패키지 소스 오류를 해결합니다. |
| `Microsoft.Bcl.HashCode`를 로드할 수 없음 | 원본 프로젝트 파일에 이 패키지의 참조가 없어 생기는 오류입니다. 원본 실행 스크립트로 다시 빌드하고, 출력에 이 어셈블리를 `bin`에 복사했다는 `[INFO]` 메시지가 있거나 `bin/Microsoft.Bcl.HashCode.dll`이 있는지 확인합니다. 복원한 패키지가 없다는 `[FAIL]`이 나오면 복원 단계의 오류부터 해결합니다. |
| 학생이나 강사 저장 시 `12/31/9999 is not a valid value for DateTime` 오류 | 원본 모델의 날짜 범위 검사가 Windows의 지역 형식으로 날짜를 해석해 생기는 오류입니다. 영어(오스트레일리아)나 영어(영국)처럼 일, 월 순서로 날짜를 쓰는 형식에서 발생합니다. Windows **설정 > 시간 및 언어 > 언어 및 지역**에서 **지역 형식**을 한국어나 영어(미국)로 바꾸고 IIS Express를 다시 시작합니다. 지역 형식을 바꿀 수 없다면 학생과 강사의 저장 확인을 건너뛰고 그 사실을 기록합니다. |
| `-AllowDatabaseInitialization` 오류 | `-Run`에는 이 옵션이 필요합니다. [실습 1: 원본 앱을 로컬에서 실행하기](01-run-locally.md#db-초기화-확인과-앱-실행)에서 DB 대상과 초기화 동작을 확인한 뒤 지정합니다. |
| IIS Express가 종료되거나 주소에 접속할 수 없음 | 앱을 실행한 터미널의 로그와 종료 코드를 확인합니다. 기본 주소는 `http://localhost:58801/`이며 Visual Studio 프로필의 `https://localhost:44300/`과 다릅니다. 포트가 충돌하면 `-Port`로 다른 포트를 지정하고, 관리자 권한 실행이나 URL ACL, 방화벽 전역 변경으로 우회하지 않습니다. |
| HTTP 401, 500.19 또는 500.21 오류 | 생성된 구성은 원본 프로젝트처럼 Windows 인증을 켜고 익명 인증을 끕니다. Windows 통합 인증을 지원하는 브라우저를 사용하고, 계정 정보를 묻는 창이 나타나면 현재 Windows 계정으로 로그인합니다. CLR v4 Integrated 풀과 IIS Express의 ASP.NET 모듈 오류를 로그에서 구분합니다. 전역 인증 설정을 바꾸거나 관리자 권한으로 실행하지 않습니다. |
| DB 연결 또는 초기화 오류 | `SqlLocalDB.exe info MSSQLLocalDB`로 인스턴스 상태를 확인하고 `Web.config`의 연결 대상과 대조합니다. 일반 SQL Server나 다른 DB를 대신 연결하지 않습니다. |
| MSMQ 오류 | Windows 기능, 서비스 실행 상태, 큐 이름과 권한을 확인합니다. IIS Express를 관리자 권한으로 실행해 우회하지 않습니다. Linux 환경으로 MSMQ를 가져가지 않습니다. |
| 알림이 표시되지 않음 | 다른 브라우저 창이나 탭이 알림을 먼저 가져갔는지 확인합니다. MSMQ 서비스 상태와 `Web.config`의 `NotificationQueuePath`도 확인합니다. |
| `dotnet-sdk` 검사 실패 | `dotnet --list-sdks`를 확인합니다. 설치 스크립트에서 SDK 설치를 승인하거나 [공식 설치 안내](https://dotnet.microsoft.com/download/dotnet/10.0)를 따릅니다. |
| LocalDB나 IIS Express가 없음 | [준비: Windows 빌드 및 실행 도구 설치](00-setup.md#windows-빌드-및-실행-도구-설치)를 참고합니다. |

## 평가와 계획

| 증상 | 확인과 조치 |
| --- | --- |
| `modernize`를 찾을 수 없음 | 앱 터미널의 실제 PATH와 `modernize --version`을 확인합니다. 설치 후 새 터미널을 열거나 Copilot app을 다시 시작합니다. |
| gh 버전 또는 인증 실패 | `gh --version`으로 2.45.0 이상인지 확인하고 필요하면 참가자가 `gh auth login`을 실행합니다. 앱 로그인, gh 인증과 모델 사용 권한은 별개입니다. |
| 앱을 찾지 못함 | 현재 폴더의 `ContosoUniversity.sln`과 `ContosoUniversity.csproj`, `git rev-parse --show-toplevel`과 선택한 작업 공간을 확인합니다. 앱이 아닌 자료 폴더를 평가하지 않습니다. |
| 평가나 계획이 중단됨 | CLI 버전, 실패한 도구, 네트워크와 인증 상태, 실제 산출물 경로를 기록합니다. 완료되지 않은 결과는 성공으로 표시하지 않습니다. |
| Full analysis 결과가 없음 | Assess 설정과 실제 완료 범위를 확인합니다. `assess` 명령만으로 Full analysis가 자동 선택된다고 가정하지 않습니다. |
| SQL Server 평가 항목이 실패함 | Full analysis는 앱의 연결 설정을 근거로 [SQL Server 마이그레이션 준비도 평가](https://learn.microsoft.com/azure/developer/github-copilot-app-modernization/modernization-agent/assess-sql-server)(미리 보기)를 추가로 실행할 수 있습니다. 이 평가에는 Azure CLI 2.75.0 이상과 `datamigration` 확장, 원본 DB에 접근할 수 있는 Windows 환경이 필요합니다. 준비하지 않았다면 해당 결과를 미완료로 기록합니다. |
| 계획이 보고서나 지침을 참조하지 않음 | 실제 평가 보고서와 지침 경로를 확인하고 [실습 2: 평가하고 계획 승인하기](02-assess-and-plan.md)의 입력과 `plan.md`, `tasks.json`을 대조합니다. |
| 목표 버전이나 실행 환경이 다름 | 계획의 대상 프레임워크가 `net10.0`이고 최종 실행 환경이 Linux 컨테이너인지 확인합니다. .NET 8, 9, 11이나 Windows 컨테이너로 바뀌었다면 계획을 수정하고 다시 검토합니다. |
| 계획 범위가 너무 큼 | 하나의 계획에 필요한 작업만 남기고 단계 순서와 검증 실패 시 중단 조건을 확인합니다. 문서에 없는 `--task`, `--phase`, `--until` 옵션을 임의로 사용하거나 `--force`로 승인 절차를 우회하지 않습니다. |
| 재실행 시 같은 계획이 있음 | 실제 산출물과 완료한 작업을 먼저 확인합니다. `--overwrite`로 검토 없이 덮어쓰지 않습니다. |

`modernize help models`로 CLI에서 사용할 모델을 확인합니다. 무인 자동 승인이나 전체 권한 허용으로 실패를 우회하지 않습니다. 화면이나 입력에 문제가 있으면 창 크기, 현재 셸과 비밀정보를 제거한 오류 메시지를 강사에게 전달합니다.

## 업그레이드와 Azure 서비스 이전

| 증상 | 확인과 조치 |
| --- | --- |
| 계획 실행 후 변경 사항이 없음 | Modernize가 자동 커밋했을 수 있습니다. [실습 3: .NET 10으로 업그레이드하기](03-upgrade.md)에서 기록한 `$before`를 기준으로 `git log`와 `git diff`를 확인합니다. 미완료 작업은 성공으로 표시하지 않습니다. |
| 다른 Copilot 세션에 영향 | 작업을 중단하고 실행 전후의 전역 설정과 CLI 버전을 기록합니다. 사용자 전역 디렉터리를 지우거나 내부 파일을 임의로 수정하지 않습니다. |
| 원본 기준 단계 실패 | 원본 실행 스크립트로 원본 앱이 빌드되는지 먼저 확인합니다. LocalDB나 MSMQ가 필요한 테스트는 실행 조건을 확인하고, 테스트를 삭제하거나 건너뛰어 통과시키지 않습니다. |
| 기준 단계가 `passUnitTests` 미통과로 실패하고 나머지 작업이 실행되지 않음 | 원본에는 테스트 프로젝트가 없고 Modernize의 기준 단계는 동작 기준만 기록하므로, 이 단계에 단위 테스트 통과 조건이 있으면 실패합니다. `.metadata/tasks.json`에서 첫 작업의 `successCriteria`를 확인합니다. [실습 2: 평가하고 계획 승인하기](02-assess-and-plan.md#계획-문서-만들기plan)의 프롬프트로 계획을 다시 만들고, 실패한 실행의 커밋은 `git log --oneline "$before..HEAD"`로 확인한 뒤 되돌릴지 결정합니다. |
| 실행 결과에 `SUCCESS`가 표시됐지만 일부 작업이 실패함 | `Modernization Plan Execution Summary`에서 작업별 상태를 확인합니다. 실패(`Failed`)한 작업이 있으면 그 뒤의 작업은 실행되지 않고 `Unknown`으로 남습니다. 실패 이유를 확인해 해결한 뒤 `Execute`로 계획을 다시 실행하면 실패한 작업부터 이어서 진행합니다. |
| 업그레이드 작업이 지침이나 MCP 도구를 찾지 못해 실패함 | 실패 이유에 `scenario-initialization`이나 `task-execution` 같은 지침을 사용할 수 없다는 내용이 있으면 프로젝트는 바뀌지 않은 상태입니다. `Execute`로 다시 실행하고, 같은 이유로 반복해서 실패하면 `M` 키나 `--model` 옵션으로 다른 모델을 선택해 다시 실행합니다. |
| 스냅샷 적용 스크립트가 `Could not move the dotnet application` 오류로 실패함 | 앱 폴더를 사용하는 프로그램이 있어 폴더를 옮기지 못한 경우입니다. 이때 앱 폴더는 바뀌지 않습니다. Modernize CLI, IIS Express, 편집기와 앱 폴더에서 연 터미널을 닫고, `dotnet build-server shutdown`으로 빌드 서버를 종료한 뒤 워크숍 저장소 루트에서 스크립트를 다시 실행합니다. |
| 업그레이드 빌드 실패 | 앱 루트에서 `dotnet --version`과 `global.json`을 확인합니다. SDK 형식 프로젝트, NuGet 패키지 버전과 EF Core, ASP.NET Core의 API 변경을 대조합니다. 실패한 검사를 삭제하지 않습니다. |
| 모의 테스트 실패 또는 누락 | `dotnet test` 결과와 실행된 테스트 수를 확인합니다. 실제 Azure 연결 없이 검증하고 실패하거나 실행되지 않은 테스트를 성공으로 처리하지 않습니다. |
| Windows 전용 의존성이 남음 | `System.Web`, `System.Messaging`, LocalDB 연결 문자열과 `\`로 고정한 파일 경로를 찾습니다. 패키지 이름만 바꾼 임시 어댑터가 Linux 컨테이너에서 동작한다고 판단하지 않습니다. |
| 이전 코드의 동작이나 권한이 불명확함 | [실습 4: Azure 서비스로 의존성 이전하기](04-migrate-azure-services.md)의 요구사항과 코드, 테스트를 대조합니다. 확인하지 못한 항목은 미확인으로 기록합니다. |
| 통합 테스트나 실행 스크립트가 없음 | [실습 4: Azure 서비스로 의존성 이전하기](04-migrate-azure-services.md#azure-통합-테스트-준비)의 "Azure 통합 테스트 준비"에서 테스트 프로젝트와 실행 스크립트를 생성하고 검토합니다. 이 단계에서는 실제 Azure 연결 테스트를 실행하지 않습니다. |
| Dockerfile, Bicep이나 DB 초기화 절차가 불명확함 | [실습 5: azd 배포 산출물 준비하기](05-prepare-azd.md)에서 앱 코드와 산출물, 훅과 권한을 대조합니다. 리소스 생성이나 DB 변경 없이 누락된 사항과 승인할 범위를 먼저 확인합니다. |

## 엔진, azd와 Azure

### 대체 엔진 설정

실습 문서는 Docker를 기준으로 합니다. Podman을 사용한다면 [공식 설치 안내](https://podman.io/docs/installation)를 따르되, 기존 머신과 연결 설정부터 확인합니다. 설치 스크립트는 엔진을 자동으로 설치하지 않습니다. 원본 앱의 MSBuild, IIS Express, LocalDB와 MSMQ 실행은 계속 Windows에서 진행합니다.

엔진은 명령에 지정한 인자, `AZD_CONTAINER_RUNTIME`, 기본값 `docker` 순서로 선택합니다. 인자와 환경 변수의 값이 다르면 실패하며 다른 엔진으로 자동 전환하지 않습니다. `podman info`로 실제 연결을 확인합니다. Docker 호환 제품은 Linux 컨테이너 실행, `linux/amd64` 빌드, 포트 접근과 ACR 게시까지 확인한 경우에만 사용합니다.

**워크숍 루트**에서 실행합니다. 환경 변수는 실습할 터미널마다 설정합니다.

```powershell
# PowerShell
$env:AZD_CONTAINER_RUNTIME = 'podman'
./scripts/check-prerequisites.ps1 -Track dotnet -ContainerEngine podman
./scripts/install-prerequisites.ps1 -Track dotnet -ContainerEngine podman
./scripts/download-sample.ps1 -Track dotnet -ContainerEngine podman
```

필요한 설치만 직접 승인하고 다운로드는 점검 후 한 번만 수행합니다. 앱 루트에서 계획을 작성할 때도 컨테이너 엔진을 Podman으로 지정합니다. Dockerfile, `remoteBuild: false`와 로컬 빌드 요구사항은 유지합니다. Podman은 내장 `podman build`를 사용하므로 Docker Buildx가 필요하지 않습니다. azd는 **1.37.3 이상**을 사용합니다.

정리할 때도 같은 엔진을 사용합니다. [실습 7: 리소스와 로컬 실행 정리하기](07-cleanup.md)의 `docker image ls`와 `docker image rm`을 `podman image ls`와 `podman image rm`으로 바꿔 이번 실습에서 만든 이미지만 정리합니다. 다른 프로젝트의 리소스, 모든 볼륨과 엔진 머신을 삭제하거나 엔진 전체에 `system prune`을 실행하지 않습니다.

### 프로비저닝과 배포 오류

[실습 5: azd 배포 산출물 준비하기](05-prepare-azd.md)와 [실습 6: azd로 ACA에 배포하기](06-deploy-aca.md)의 산출물과 승인 범위를 대조합니다. 실패한 명령의 결과를 확인하기 전에는 다음 단계로 진행하지 않습니다.

| 증상 | 확인과 조치 |
| --- | --- |
| Docker CLI는 있지만 연결 실패 | Docker Desktop이 실행 중인지, Linux 컨테이너를 사용하는지, 컨텍스트가 올바른지 확인합니다. 점검 스크립트는 서버를 시작하지 않습니다. |
| Podman 연결 실패 | 실제 서버, 머신과 연결을 확인하고 필요한 경우에만 시작합니다. 목록만으로 연결 성공을 판단하지 않습니다. |
| `az` 로그인만 성공 | azd 인증, 테넌트, 구독과 환경을 별도로 확인합니다. |
| 리전, SKU 또는 쿼터 오류 | 해당 리전에서 사용할 수 있는 SKU와 남은 쿼터를 확인합니다. 비용과 네트워크 계획이 바뀌면 다시 승인합니다. |
| `azd provision`이 배포 전 경고를 표시하고 계속할지 물음 | 경고 내용을 확인한 뒤 결정합니다. `AllowAllWindowsAzureIps`에 예약어가 있다는 경고는 Azure SQL이 Azure 서비스 허용 규칙에 쓰는 고정 이름이므로 이 규칙을 승인했다면 계속할 수 있습니다. 역할 할당 권한을 확인하지 못했다는 경고는 `az login`한 사용자에게 역할 할당 권한(Owner 또는 Role Based Access Control Administrator)이 있는지 확인합니다. |
| 사용자 할당 관리 ID를 만들 때 `BadRequest: Bad request.` | 구독에서 사용자 할당 관리 ID를 만들 수 없는 경우입니다. `az identity create`로도 같은 오류가 나는지 확인합니다. Copilot app 채팅에 오류를 전달해 웹 앱이 시스템 할당 관리 ID를 쓰도록 Bicep과 앱 설정을 바꾸고, 변경 범위를 검토한 뒤 다시 프로비저닝합니다. DB 초기화 스크립트는 시스템 할당 관리 ID도 찾아 Container App 이름으로 DB 사용자를 만듭니다. |
| 시스템 할당 관리 ID를 쓰는 Container App을 만들 때 레지스트리 인증 오류가 나거나 프로비저닝이 끝나지 않음 | 앱을 만들 때 레지스트리를 설정하면 AcrPull 역할이 생기기 전에 인증을 확인합니다. Copilot app 채팅에 오류를 전달해 앱을 레지스트리 설정 없이 임시 이미지로 먼저 만들고, AcrPull 역할을 부여한 뒤 레지스트리를 설정하도록 Bicep을 나눕니다. [05 스냅샷](../../snapshots/dotnet/05/infra/web-app.bicep)이 이 구성을 사용합니다. 이전 배포가 아직 진행 중이면 Azure 포털의 리소스 그룹 **배포**에서 끝난 것을 확인한 뒤 다시 프로비저닝합니다. |
| 오류 뒤 azd가 GitHub Copilot의 도움을 받을지 물음 | `Explain this error`로 원인을 확인하거나 `Skip`을 선택합니다. 변경 범위를 검토하지 않은 상태에서 `Fix this error`로 자동 수정하지 않습니다. 이 질문이 떠 있는 동안 다음 명령을 입력하고 Enter를 누르면 항목이 선택될 수 있으므로, 오류가 나면 화면을 먼저 확인합니다. |
| ACR Tasks 제한 | `remoteBuild: false`와 로컬 엔진을 유지합니다. 무료 구독 제한을 권한 우회로 해결하지 않습니다. |
| `azd package` 실패 | Dockerfile과 빌드 컨텍스트, .NET 프로젝트 경로, .NET 10 Linux 기본 이미지, 디스크, 메모리와 엔진을 확인합니다. |
| `azd deploy`가 다시 빌드함 | 가능한 동작입니다. 패키징 후 소스를 바꾸지 않고 실제 게시 및 배포된 이미지의 태그와 다이제스트를 기록합니다. |
| ACR 이미지 게시 또는 가져오기 실패 | 로컬 게시 주체의 푸시 권한과 ACA 관리 ID의 가져오기 권한을 구분합니다. 레지스트리가 ABAC 모드라면 해당 저장소 권한도 확인합니다. |
| azd가 ACA를 찾지 못함 | 서비스 이름, `azd-service-name` 또는 `resourceName`과 Bicep 출력을 대조합니다. |
| 스크립트가 대상을 찾지 못하거나 후보가 여러 개 | 출력된 후보와 찾은 방법을 확인하고 안내된 옵션(예: `-Server`)으로 승인한 대상을 지정합니다. 리소스 그룹은 azd의 `AZURE_RESOURCE_GROUP` 값이나 `azd-env-name` 태그로 찾습니다. |
| 관리 ID를 하나로 정하지 못함 | 웹 앱에 사용자 할당 관리 ID가 여러 개면 앱 환경 변수에 앱용 관리 ID의 client ID가 있는지 확인합니다. 사용자 할당 관리 ID가 없으면 시스템 할당 관리 ID를 사용합니다. |
| Entra 관리자가 아니라는 오류 | `az login`한 사용자가 Azure SQL 서버의 Microsoft Entra 관리자인지 확인합니다. 그룹을 통해 받은 관리자 권한은 스크립트가 인식하지 않습니다. |
| 테이블 SQL을 건너뛰거나 실행하지 않음 | 출력된 이유(자리 표시자, 사용자나 권한 문, sqlcmd 변수 등)를 확인하고 [실습 5: azd 배포 산출물 준비하기](05-prepare-azd.md#발견-사항-조치)의 "발견 사항 조치"에서 SQL에 테이블, 인덱스와 초기 데이터만 남깁니다. 실행할 파일이 여러 개면 파일 이름에 순서 번호를 붙이거나 `-SqlPath`로 순서를 지정합니다. |
| 수정 버전이 준비되지 않음 | 앱의 수신 포트와 ingress의 `targetPort`, root가 아닌 실행 사용자의 파일 권한, startup/readiness 프로브, 콘솔 및 시스템 로그를 확인합니다. |
| DB 인증 실패 | Entra 관리자, 웹 앱 관리 ID의 DB 사용자와 권한을 확인합니다. Azure 리소스의 Contributor와 DB 로그인 권한은 다릅니다. |
| DB 사용자 생성 실패 | 초기화 스크립트는 client ID로 사용자를 만들므로 서버에 Microsoft Graph 조회 권한이 필요하지 않습니다. 같은 이름의 사용자가 다른 ID에 연결되어 있다는 오류가 나오면 기존 사용자를 확인하고, 삭제나 변경은 대상과 영향을 확인한 뒤 별도로 승인합니다. |
| DB 연결 시간 초과 | DNS, TLS, 방화벽, 송신 경로와 TCP 1433 포트를 확인합니다. ACA 수신 IP를 송신 IP로 사용하거나 모든 IP를 허용하지 않습니다. |
| `sqlcmd` 인증 실패 | `Get-Command sqlcmd -All`의 목록에 Go 버전이 있는지 확인합니다. `az login`으로 서버의 Entra 관리자 계정에 로그인했는지도 확인합니다. |
| Blob 또는 Service Bus에서 403 응답 | 실제 관리 ID, 데이터 접근 역할과 적용 범위를 확인합니다. 권한이 반영될 시간을 둔 뒤 제한적으로 재시도합니다. 구독 전체로 권한을 확대하지 않습니다. |
| 알림이 표시되지 않음 | Service Bus 큐 이름과 메시지 형식, dead-letter 큐와 재시도 설정을 확인합니다. 다른 브라우저 창이나 테스트가 알림을 먼저 가져갔는지도 확인합니다. HTTP 200만으로 알림 처리의 성공을 판단할 수는 없습니다. |
| 재배포 후 쿠키나 위조 방지 토큰 오류 | Data Protection 키가 비공개 Blob에 보존되는지, 앱 이름이 고정됐는지, 관리 ID에 해당 Blob 권한이 있는지 확인합니다. 컨테이너 로컬 디스크에 키를 저장하지 않습니다. |
| 승인 질문이 나오지 않음 | azd가 비대화형으로 실행되도록 설정됐는지, `AZD_NON_INTERACTIVE`를 지원하는지 확인합니다. 작업 전에 대상과 비용을 직접 승인하고 훅도 검토합니다. |

### Azure 통합 테스트와 end-to-end 테스트

[실습 6: azd로 ACA에 배포하기](06-deploy-aca.md#azure-통합-테스트-실행)의 "Azure 통합 테스트 실행"에서는 로컬 Azure CLI 사용자의 권한을 사용합니다. 이 결과만으로 배포된 앱의 관리 ID 인증까지 확인할 수는 없습니다.

| 증상 | 확인과 조치 |
| --- | --- |
| 스크립트나 통합 테스트 프로젝트가 없음 | [실습 4: Azure 서비스로 의존성 이전하기](04-migrate-azure-services.md#azure-통합-테스트-준비)의 "Azure 통합 테스트 준비"에서 테스트와 스크립트가 생성되고 연결됐는지 확인합니다. 없거나 불분명하면 실제 테스트를 실행하지 않습니다. |
| 대상 조회 실패 또는 구독 불일치 | Azure CLI 로그인 사용자와 azd 환경의 구독을 대조합니다. `AZURE_IT_*` 값이 없으면 [실습 6: azd로 ACA에 배포하기](06-deploy-aca.md#azure-통합-테스트-실행)의 테스트 대상 설정 스크립트를 실행합니다. `<...>` 같은 예시 값이 남아 있으면 보완한 뒤 다시 확인합니다. |
| DB 인증 실패 | Azure CLI 사용자에게 Azure SQL DB 접근 권한이 있는지, `AzureCliCredential`, Entra 인증과 TLS를 확인합니다. |
| 테스트 큐가 앱 큐와 같거나 확인되지 않음 | 실제 배포 설정과 저장한 앱 큐 값을 대조하고 메시지를 공유하지 않는 테스트 전용 큐를 확인합니다. 테스트 대상 설정 스크립트가 큐를 정하지 못하면 `-AppQueue`와 `-TestQueue`로 지정합니다. 구분할 수 없으면 실행하지 않습니다. 리소스와 권한 변경은 별도 승인을 받습니다. |
| 테스트가 건너뛰어지거나 실행되지 않음 | 이번 실행의 결과에서 DB, Blob, Service Bus 테스트가 각각 실행되고 성공했는지 확인합니다. 종료 코드나 빌드 성공만으로 테스트 성공을 판단하지 않습니다. |
| end-to-end 결과가 불명확함 | [실습 6: azd로 ACA에 배포하기](06-deploy-aca.md#end-to-end-테스트-작성과-실행)의 "End-to-end 테스트 작성과 실행"에서 강좌 교재 이미지 업로드와 조회, 변경 알림을 확인합니다. HTTP 200이나 비공개 Blob의 연결 오류만으로 성공을 판단하지 않습니다. |

실제 테스트 전에 대상, 권한, 네트워크, 비용과 데이터 변경 범위를 확인하고 명시적으로 승인합니다. 테스트 데이터를 정리할 때도 범위와 영향을 확인하고 별도 승인을 받습니다.

## 리소스와 로컬 실행 정리

[실습 7: 리소스와 로컬 실행 정리하기](07-cleanup.md)에서 본인 실습 환경과 리소스를 확인합니다. 실패한 배포에도 리소스가 남을 수 있습니다.

| 증상 | 확인과 조치 |
| --- | --- |
| 환경이나 리소스 그룹을 확인할 수 없음 | 다른 환경을 대신 선택하거나 임의의 그룹을 삭제하지 않습니다. Azure 포털의 환경명, 태그와 활동 로그를 확인합니다. |
| `azd down` 실패 | 환경과 리소스 그룹, 잠금과 삭제 권한을 확인합니다. 다른 리소스를 지우지 말고 남은 ID와 비용 책임을 기록합니다. |
| 삭제 옵션의 영향이 불명확함 | `--force`는 삭제 확인을 생략합니다. `--purge`는 soft delete 대상 리소스를 확인 없이 영구 삭제합니다. 사용 전에 대상과 복구 가능성, 영향을 확인하고 별도 승인을 받습니다. |
| IIS Express나 `dotnet` 프로세스가 남음 | 명령줄과 실행 경로로 이번 앱의 프로세스인지 확인합니다. 확인한 PID만 종료하며 프로세스 이름으로 일괄 종료하지 않습니다. |
| 이미지나 컨테이너가 남음 | 실습에서 사용한 엔진과 이미지 이름, 생성 시점을 확인합니다. 확인한 이미지와 컨테이너만 정리하며 다른 프로젝트나 전체 엔진은 삭제하지 않습니다. |

## 여기서 멈춰야 하는 경우

권한이나 비용을 승인받지 못했거나 원본 동작과 필수 검사 결과를 확인하지 못했다면 다음 단계로 진행하거나 성공으로 표시하지 않습니다. 비밀정보를 제거한 결과를 남기고 생성한 리소스의 정리 범위를 확인합니다. 모의 테스트에 통과했더라도 실제 도구 설치, 컨테이너 엔진 동작, Modernize 전체 실행과 Azure 통합까지 검증된 것은 아닙니다.
