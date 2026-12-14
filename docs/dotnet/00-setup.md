# 준비: 저장소 생성부터 샘플 다운로드까지

[전체 목차](../../README.md) | [.NET 목차](README.md) | [다음: 원본 실행](01-run-locally.md) | [문제 해결](08-troubleshooting.md)

## 실행 환경

.NET 트랙은 **Windows**의 **PowerShell 7**에서 진행합니다. 원본 앱은 MSBuild와 IIS Express로 빌드하고 실행하므로 Visual Studio IDE를 열 필요는 없습니다.

### 사전 설치 항목

- [GitHub Copilot app](https://gh.io/app)
- [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows)
- [Git](https://git-scm.com/downloads), [GitHub CLI](https://cli.github.com/)
- [Docker Desktop](https://docs.docker.com/desktop/)(Linux 컨테이너 사용)

## 템플릿으로 저장소 만들고 복제하기

1. [워크숍 템플릿](https://github.com/devkimchi/app-modernisation-workshop)에서 **Use this template > Create a new repository**를 선택하거나 [![GitHub에서 템플릿으로 저장소 만들기](https://img.shields.io/badge/GitHub-Create%20repository%20from%20template-2ea44f?style=flat&logo=github&logoColor=white)](https://github.com/new?template_name=app-modernisation-workshop&template_owner=devkimchi)을 클릭합니다.
2. Owner에서 **개인 계정**을 선택합니다. 저장소를 공개하지 않으려면 **Private**을 선택하고 **Include all branches**는 선택하지 않습니다.
3. 저장소를 만든 뒤 GitHub CLI(`gh`)를 사용할 수 있는 터미널에서 복제합니다. 아래 값을 실제 계정과 저장소 이름으로 바꾸세요(예: `octocat/app-modernisation-workshop`).

```powershell
# PowerShell
gh repo clone "<본인-계정>/<저장소-이름>"
cd "<저장소-이름>"
```

복제한 폴더가 **워크숍 루트**입니다. 템플릿 저장소 자체를 복제하거나 포크하지 마세요. 템플릿으로 만든 저장소의 이력은 원본과 별개이며, 원본의 변경 사항이 자동으로 반영되지 않습니다.

## Copilot app에서 세션 열기

1. Copilot app을 실행하고 복제한 워크숍 저장소를 추가합니다.
2. 해당 저장소의 새 세션을 엽니다.
3. 세션의 채팅창에 "**터미널을 열어줘**"라고 요청합니다.
4. 열린 터미널의 현재 위치가 `README.md`와 `scripts/`가 있는 **워크숍 루트**인지 확인합니다.

이후 명령은 별도 안내가 없으면 이 세션의 터미널에서 실행합니다.

## 필수 도구 점검과 설치

### Windows 실행 정책

첫 스크립트를 실행하기 전에 PowerShell 실행 정책을 확인합니다.

```powershell
# PowerShell
Get-ExecutionPolicy
```

`Restricted`이면 다음 명령을 실행해 **현재 PowerShell 창에서만** 실행 정책을 변경합니다.

```powershell
# PowerShell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
```

> [!CAUTION]
>
> `CurrentUser` 범위로 설정하면 모든 PowerShell 창에 적용됩니다. 보안에 영향을 줄 수 있으므로 권장하지 않습니다.

### 설치 여부 점검

**워크숍 루트**에서 다음 명령을 실행합니다.

```powershell
# PowerShell
./scripts/check-prerequisites.ps1 -Track dotnet
```

#### 설치 여부 점검 결과

| 결과 | 색상 | 할 일 |
| --- | --- | --- |
| ![PASS](https://img.shields.io/badge/PASS-green) | 초록 | 점검 통과. 앱 실행이나 배포까지 확인한 것은 아님 |
| ![FAIL](https://img.shields.io/badge/FAIL-red) | 빨강 | 누락된 도구를 설치하거나 설정을 보완한 뒤 다시 점검 |
| ![WARN](https://img.shields.io/badge/WARN-yellow) | 노랑 | 경고 내용과 점검 범위를 확인 |
| ![MANUAL](https://img.shields.io/badge/MANUAL-cyan) | 청록 | Copilot 로그인과 라이선스, 조직 정책, 터미널 접근 권한, Azure 권한을 직접 확인 |
| ![INFO](https://img.shields.io/badge/INFO-blue) | 파랑 | 참고 정보 |

### 도구 설치 및 업데이트

누락된 도구를 설치하고 필요한 도구를 업데이트합니다. **각 항목에서 `y`를 입력해 승인한 도구만** 업데이트하며, 이미 최신 버전인 도구는 묻지 않고 건너뜁니다. 누락된 도구만 설치하려면 `-Update`를 생략합니다.

```powershell
# PowerShell
./scripts/install-prerequisites.ps1 -Track dotnet -Update
```

설치와 Azure 환경 준비가 끝나면 설치 스크립트가 `check-prerequisites`를 다시 실행합니다. 실행할 스크립트는 `[INFO]` 메시지로 안내합니다.

#### 도구별 설치 및 업데이트 방법

| 대상 | 설치 및 업데이트 방법 |
| --- | --- |
| [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows) | winget으로 설치합니다. 실행 경로, MSI 등록 정보와 winget 출처가 확인된 설치본만 업데이트합니다. |
| [Node.js](https://nodejs.org/) 22 이상 | [nvm-windows](https://github.com/nvm-windows/nvm)를 사용합니다. Node.js가 없거나 버전이 22 미만이면 22.x를 설치합니다. 업데이트를 선택하면 같은 메이저 버전에서 가장 최신인 정식 버전을 추가합니다. |
| [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0) | winget으로 설치합니다. 업데이트를 선택하면 설치된 버전이 최신 정식 10.x보다 낮을 때만 업데이트합니다. 다른 메이저 버전의 SDK와 `global.json`은 바꾸지 않습니다. |
| [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), [azd](https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd) | winget으로 누락된 도구를 설치합니다. 이미 설치된 도구는 원래 사용한 설치 관리자로 직접 업데이트합니다. |
| [GitHub CLI](https://cli.github.com/) 2.45.0 이상 | winget으로 누락된 도구를 설치합니다. |
| [Modernize CLI](https://github.com/microsoft/modernize-cli) | winget으로 누락된 도구를 설치합니다. |

> [!NOTE]
>
> - 설치 중 권한 확인 창이 나타나면 내용을 확인한 뒤 승인합니다.
> - `nvm use`로 사용할 Node.js 버전을 선택합니다.

### Windows 빌드 및 실행 도구 설치

[실습 1: 원본 앱을 로컬에서 실행하기](01-run-locally.md)에서 원본 앱을 빌드하고 실행하려면 다음 구성 요소가 필요합니다. 위 설치 스크립트는 이 구성 요소를 설치하지 않으므로, 설치 여부 점검에서 `FAIL`로 표시된 항목만 직접 준비합니다.

| 점검 항목 | 구성 요소 | 준비 방법 |
| --- | --- | --- |
| `framework-build` | MSBuild와 웹 빌드 도구 | [Visual Studio 2022/2026 또는 Build Tools](https://visualstudio.microsoft.com/downloads/)를 설치합니다. Visual Studio는 **ASP.NET 및 웹 개발**, Build Tools는 **Web development build tools** 워크로드를 선택합니다. |
| `framework-runtime`, `framework-targeting` | .NET Framework 4.8 런타임과 4.8 Targeting Pack | 4.8 이상 런타임과 4.8 Targeting Pack이 모두 필요합니다. Visual Studio Installer의 **개별 구성 요소**에서 **.NET Framework 4.8 targeting pack**을 선택합니다. |
| `iis-express` | IIS Express | Visual Studio Installer의 개별 구성 요소나 [IIS Express 10](https://www.microsoft.com/download/details.aspx?id=48264)을 설치합니다. |
| `localdb` | SQL Server Express LocalDB | Visual Studio Installer의 개별 구성 요소나 [SQL Server Express](https://www.microsoft.com/sql-server/sql-server-downloads) 설치 프로그램의 LocalDB를 설치합니다. |
| `msmq-feature`, `msmq-service` | MSMQ Server | **Windows 기능 켜기/끄기**에서 **Microsoft Message Queue (MSMQ) Server**를 선택하고 필요하면 PC를 다시 시작합니다. 자세한 방법은 [MSMQ 설치 안내](https://learn.microsoft.com/dotnet/framework/wcf/samples/installing-message-queuing-msmq)를 참고합니다. |

구성 요소를 설치한 뒤 새 PowerShell 창의 **워크숍 루트**에서 설치 여부 점검을 다시 실행합니다.

### sqlcmd 설치

[실습 6: azd로 ACA에 배포하기](06-deploy-aca.md)에서 Azure SQL DB를 초기화할 때는 `sqlcmd`로 접속합니다. `sqlcmd`에는 SQL Server와 함께 설치되는 ODBC 버전과 따로 설치하는 Go 버전이 있습니다. `az login`으로 로그인한 Microsoft Entra 계정으로 비밀번호 없이 접속하려면 이 방식을 지원하는 Go 버전이 필요합니다. 위 설치 스크립트는 `sqlcmd`를 설치하거나 점검하지 않으므로 별도로 준비합니다.

먼저 다음 명령으로 설치된 `sqlcmd`의 종류를 확인합니다. Go 버전은 `Version: 1.x` 형식의 버전을 표시하고, ODBC 버전은 `Microsoft (R) SQL Server Command Line Tool`을 표시합니다. Go 버전이 표시되면 설치를 건너뜁니다.

```powershell
# PowerShell
sqlcmd "-?"
```

명령을 찾을 수 없거나 ODBC 버전이 표시되면 winget으로 Go 버전을 설치합니다. 기존 ODBC 버전은 삭제되지 않습니다.

```powershell
# PowerShell
winget install --id Microsoft.Sqlcmd --exact --source winget
```

새 PowerShell 창을 열고 위 확인 명령을 다시 실행합니다. 계속 ODBC 버전이 표시되면 [문제 해결](08-troubleshooting.md#사전-점검과-다운로드)을 참고합니다.

### 인증과 권한 확인

워크숍 루트의 터미널에서 다음 명령을 차례로 실행하고, 각 서비스에서 실습에 사용할 계정으로 로그인합니다.

```powershell
# PowerShell
az login
azd auth login
gh auth login
```

> [!NOTE]
>
> `az login`을 실행할 때 실습에 사용할 구독을 선택합니다.

다음 명령으로 선택한 Azure 구독과 각 도구의 로그인 상태를 확인합니다.

```powershell
# PowerShell
az account show
azd auth login --check-status
gh auth status
```

## Copilot app과 Modernize CLI 준비

같은 터미널에서 다음 명령으로 설치 여부와 버전을 확인하고 Modernize CLI의 주요 명령을 살펴봅니다.

```powershell
# PowerShell
gh --version
modernize --version
modernize assess --help
modernize plan create --help
modernize plan execute --help
```

> [!NOTE]
>
> `modernize help models`로 사용할 수 있는 모델을 확인합니다. 선호하는 모델이 없다면 `auto`를 선택해도 됩니다.

### Copilot app 플러그인 설치

Copilot app의 **Customize**에서 다음 두 플러그인을 설치합니다. 마켓플레이스를 추가한 뒤 각 플러그인을 별도로 설치해야 합니다.

1. Copilot app 왼쪽 사이드바에서 **Customize**를 선택합니다.
2. 마켓플레이스 설정을 열고 GitHub 저장소 [`microsoft/azure-skills`](https://github.com/microsoft/azure-skills)와 [`justinyoo/skills`](https://github.com/justinyoo/skills)를 마켓플레이스로 추가합니다.
3. **Browse**에서 `Azure`와 `justinyoo-skills`를 찾아 각각 **Install**을 선택합니다.
4. **Installed**에서 두 플러그인이 설치되어 있고 켜져 있는지 확인합니다.

자세한 사용 방법은 [Copilot app 사용자 지정](https://docs.github.com/en/copilot/how-tos/github-copilot-app/customize-github-copilot-app)을 참고하세요. Azure 플러그인은 `npx`로 Azure MCP Server를 실행하며 로컬 `.npmrc` 설정을 사용합니다. 신뢰할 수 있는 기기에 설치하고, 워크숍에서 명시적으로 필요한 경우가 아니면 Azure 리소스 변경 작업을 승인하지 마세요.

## 샘플 다운로드하기

같은 **워크숍 루트**에서 실행합니다. 다운로드 대상인 `dotnet` 폴더는 없거나 비어 있어야 합니다.

```powershell
# PowerShell
./scripts/download-sample.ps1 -Track dotnet
```

## 완료 및 다음 단계

- [ ] 필수 사전 점검을 마쳤습니다.
- [ ] Windows 빌드 및 실행 도구와 `sqlcmd`를 준비했습니다.
- [ ] `az login`, `azd auth login`, `gh auth login`을 실행해 로그인을 마쳤습니다.
- [ ] Copilot app에 `Azure`와 `justinyoo-skills` 플러그인을 설치했습니다.
- [ ] 샘플의 `dotnet/ContosoUniversity.sln` 파일이 있는지 확인했습니다.

위 항목을 모두 마쳤다면 다음 단계인 [1. 원본 실행](01-run-locally.md)으로 이동합니다.
