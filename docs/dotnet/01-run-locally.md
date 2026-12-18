# 1. 원본 앱을 로컬에서 실행하기

[전체 목차](../../README.md) | [.NET 목차](README.md) | [이전: 준비](00-setup.md) | [다음: 평가와 계획](02-assess-and-plan.md) | [문제 해결](08-troubleshooting.md)

## 목표

.NET Framework 4.8 기반의 원본 앱을 빌드하고 주요 화면, 강좌 교재 이미지 업로드와 변경 알림을 확인합니다. 업그레이드 후에는 이 결과를 기준으로 앱의 동작을 비교합니다.

## 사전 준비

앞 단계에서 사용한 Copilot app 세션의 터미널에서 **앱 루트**(`dotnet` 디렉토리)로 이동합니다.

```powershell
# PowerShell
cd dotnet
```

앱 루트에 `ContosoUniversity.sln`, `ContosoUniversity.csproj`, `packages.config`, `Web.config`가 있는지 확인합니다.

```powershell
# PowerShell
dir
```

현재 Git 브랜치와 파일 변경 사항을 확인합니다.

```powershell
# PowerShell
git branch --show-current
git status --short
```

## 원본 빌드

워크숍의 원본 실행 스크립트로 NuGet 패키지를 복원하고 원본 앱을 빌드합니다. 스크립트는 `vswhere`로 Visual Studio 또는 Build Tools의 MSBuild와 웹 빌드 도구를 찾아 사용합니다. 원본 코드와 대상 프레임워크는 바꾸지 않습니다.

```powershell
# PowerShell
../scripts/run-dotnet-original.ps1
```

빌드 결과에 `Build succeeded.`가 표시되는지 확인합니다. `[FAIL]` 메시지가 나오면 앱을 실행하지 말고 [문제 해결](08-troubleshooting.md#net-로컬-실행)을 참고해 원인을 해결합니다.

> [!NOTE]
>
> 원본 프로젝트 파일에는 `packages.config`에 있는 `Microsoft.Bcl.HashCode`의 참조가 없어 빌드해도 이 어셈블리가 `bin`에 복사되지 않습니다. 스크립트는 빌드를 마친 뒤 복원한 패키지에서 이 어셈블리를 `bin`에 복사하고 `[INFO]` 메시지로 알립니다. 원본 소스는 바꾸지 않습니다.

직접 명령을 실행하는 대신 Copilot app 채팅에 다음과 같이 빌드를 요청해도 됩니다.

```text
이 세션의 `dotnet` 앱 루트에서 원본 앱을 빌드해 줘.
소스나 대상 프레임워크는 바꾸지 마.
워크숍의 `../scripts/run-dotnet-original.ps1`을 `-Run` 없이 실행해 복원과 빌드만 해 줘.
`dotnet build`로 대신 빌드하지 말고, 실행한 명령과 종료 코드를 기록해 줘.
빌드 중 문제가 생기면 임의로 수정하지 말고, 수정 전에 별도로 승인을 받아 줘.
설치가 필요할 때도 별도로 승인을 받아 줘.
```

## DB 초기화 확인과 앱 실행

원본 앱은 첫 요청을 처리할 때 `Global.asax.cs`에서 DB를 초기화합니다. `Data/DbInitializer.cs`는 `EnsureCreated()`로 DB가 없으면 만들고, 학생 데이터가 없으면 예제 데이터를 추가합니다. 연결 대상은 `Web.config`에 설정된 `(LocalDb)\MSSQLLocalDB` 인스턴스의 `ContosoUniversityNoAuthEFCore` DB입니다.

알림에는 MSMQ의 `.\Private$\ContosoUniversityNotifications` 큐를 사용합니다. 원본의 `Services/NotificationService.cs`는 큐가 없으면 만들고 `Everyone`에게 모든 권한을 부여합니다. 실습 전용 PC에서만 실행하고, 같은 이름의 DB나 큐를 다른 프로젝트에서 사용한다면 실행하지 않습니다.

앱을 실행하기 전에 연결 대상과 초기화 코드를 확인합니다.

```powershell
# PowerShell
Select-String -Path ./Web.config -Pattern 'connectionString|NotificationQueuePath'
Get-Content ./Data/DbInitializer.cs -TotalCount 20
```

LocalDB 인스턴스와 MSMQ 서비스 상태를 확인합니다. MSMQ 서비스는 `Running` 상태여야 합니다.

```powershell
# PowerShell
SqlLocalDB.exe info MSSQLLocalDB
Get-Service MSMQ
```

> [!NOTE]
>
> `SqlLocalDB.exe`를 찾을 수 없으면 LocalDB 설치 폴더(예: `C:/Program Files/Microsoft SQL Server/<버전>/Tools/Binn`)의 전체 경로로 실행합니다.

DB 대상과 초기화 동작을 확인했다면 IIS Express로 앱을 실행합니다. `-AllowDatabaseInitialization`은 위 내용을 확인했다는 표시이며, 이 옵션이 없으면 스크립트가 앱을 실행하지 않습니다.

```powershell
# PowerShell
../scripts/run-dotnet-original.ps1 -Run -AllowDatabaseInitialization
```

스크립트는 복원과 빌드를 다시 수행한 뒤 이 터미널에서 IIS Express를 실행합니다. 앱 주소는 `http://localhost:58801/`입니다. 다른 프로그램이 포트를 사용하고 있다면 해당 프로그램을 종료하지 말고 `-Port 58802`처럼 사용하지 않는 포트를 지정한 뒤, 스크립트가 출력한 주소를 사용합니다.

> [!NOTE]
>
> - IIS Express는 종료할 때까지 이 터미널에서 계속 실행됩니다. 브라우저에서 동작을 확인한 뒤 이 터미널에서 종료합니다.
> - 스크립트는 앱 루트의 `.vs/workshop`에 IIS Express 구성 파일을 새로 만들어 사용합니다. 전역 IIS Express 설정과 `Web.config`는 바꾸지 않습니다.
> - 원본 프로젝트처럼 Windows 인증을 사용합니다. 브라우저가 계정 정보를 요청하면 현재 Windows 계정으로 로그인합니다.

## 현재 앱의 동작 확인

브라우저에서 앱 주소(기본값 `http://localhost:58801/`)를 열고 다음을 확인합니다. 개인 정보가 없는 가짜 데이터를 사용하고, 입력한 값과 결과를 기록합니다.

- **Students**에서 목록의 정렬, 검색과 페이지 이동을 확인하고 학생을 추가, 수정, 삭제합니다.
- **Courses**, **Instructors**, **Departments** 화면과 **About**의 통계 화면을 확인합니다.
- **Courses**에서 **Create New** 또는 기존 강좌의 **Edit**를 선택합니다. **Teaching Material Image**에 개인 정보가 없는 5 MiB 이하의 PNG 이미지를 첨부해 저장하고, 강좌 목록과 상세 화면에서 이미지를 확인합니다.
- 학생이나 강좌를 추가하거나 수정한 뒤 화면 오른쪽 위에 알림이 표시되는지 확인합니다. 알림은 MSMQ 큐에서 메시지를 가져와 표시하므로, 브라우저 창을 여러 개 열면 다른 창이 메시지를 먼저 가져갈 수 있습니다. 브라우저 창 하나에서 확인합니다.

홈 화면이 열린 것만으로 DB와 큐가 정상이라고 판단하지 않습니다. DB나 MSMQ에서 오류가 발생하면 해결한 뒤 다시 확인합니다.

> [!NOTE]
>
> 학생이나 강사를 저장할 때 `12/31/9999 is not a valid value for DateTime` 오류가 나면 Windows의 지역 형식을 확인합니다. 자세한 내용은 [문제 해결](08-troubleshooting.md#net-로컬-실행)을 참고합니다.

## 로컬 앱 종료

IIS Express를 실행한 터미널에서 `Q`를 입력하거나 `Ctrl+C`를 눌러 앱을 종료합니다.

## 원본 앱 상태 커밋

개인 실습용으로 복제한 저장소에 원본 앱의 상태를 커밋으로 남깁니다. 기존 `.gitignore` 규칙을 유지하고 빌드 결과물과 비밀정보를 커밋 대상에서 제외합니다. 원본 앱의 `.gitignore`는 `bin/`, `obj/`, `packages/`, `.vs/`와 업로드한 파일을 이미 제외하므로, 이후 실습에서 생기는 파일의 규칙만 추가합니다.

```powershell
# PowerShell
Add-Content ./.gitignore "`n.azure/`nTestResults/`n.env`n.env.*"
```

앱 루트에서 `git add .`를 실행한 뒤 커밋에 포함될 변경 사항을 모두 검토합니다.

```powershell
# PowerShell
git status --short
git add .
git diff --cached --stat
git diff --cached
```

업로드한 파일, 로그, 토큰이나 비밀정보가 담긴 연결 설정은 커밋 대상에서 제외합니다. 다시 검토해 문제가 없을 때만 커밋합니다.

```powershell
# PowerShell
git commit -m "Baseline: verified .NET Framework sample"
```

Git 커밋 작성자 정보가 설정되어 있지 않다면 이 저장소에서만 사용할 이름과 이메일을 설정한 뒤 다시 커밋합니다.

```powershell
# PowerShell
git config user.name "Your Name"
git config user.email "you@example.com"
```

## 완료 및 다음 단계

- [ ] .NET Framework 4.8 원본 빌드를 마쳤습니다.
- [ ] IIS Express에서 앱 실행을 확인했습니다.
- [ ] LocalDB와 MSMQ 연결을 확인했습니다.
- [ ] 주요 화면, 강좌 교재 이미지 업로드와 변경 알림을 확인했습니다.
- [ ] 원본 앱의 상태를 커밋으로 남겼습니다.

위 항목을 모두 마쳤다면 다음 단계인 [2. 평가하고 계획 승인하기](02-assess-and-plan.md)로 이동합니다.
