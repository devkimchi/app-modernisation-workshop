# DB 초기화 SQL

이 폴더의 SQL은 새 데모 DB에 테이블, 인덱스와 초기 데이터만 만듭니다. 앱은 시작할 때 DB를 변경하지 않으며, DB 사용자와 권한도 이 폴더에서 다루지 않습니다.

| 순서 | 파일 | 내용 | 재실행 |
| --- | --- | --- | --- |
| 1 | `001-schema.sql` | `SchoolContext` 기준의 테이블 7개와 인덱스 | 없는 개체만 만들고 기존 개체는 삭제하거나 변경하지 않습니다. |
| 2 | `002-seed.sql` | 예제 학생, 강사, 학과, 강좌와 수강 데이터 | `dbo.Person`에 행이 있으면 건너뜁니다. 오류가 나면 `XACT_ABORT`로 트랜잭션 전체를 되돌립니다. |

## 실행 방법

앱 루트에서 워크숍의 DB 초기화 스크립트를 실행합니다. 대상, 계정과 네트워크 준비는 [DEPLOY.md](../../DEPLOY.md)를 따릅니다.

```powershell
# PowerShell
../scripts/get-dotnet-db-info.ps1
../scripts/initialize-dotnet-db.ps1
```

스크립트는 Go 버전의 `sqlcmd`로 다음 SQL을 차례로 실행합니다.

1. `../scripts/dotnet-db-users.sql`: 웹 앱의 시스템 할당 관리 ID에 대한 DB 사용자를 만들고 `db_datareader`와 `db_datawriter`에 추가합니다. 사용자 이름은 Container App 이름이고, SID에는 관리 ID 서비스 주체의 애플리케이션 ID(appId)를 씁니다. 서버에 Microsoft Graph 조회 권한이 필요하지 않습니다.
2. 이 폴더의 SQL을 파일 이름의 번호 순서로 실행합니다.
3. `../scripts/dotnet-db-permissions.sql`: 사용자, 역할, 개별 권한과 앱 테이블을 확인합니다.

- 실행 계정은 `azd provision`을 실행한 사용자입니다. Bicep이 이 사용자를 Azure SQL의 Microsoft Entra 관리자로 지정하므로 `az login`도 같은 사용자로 합니다. ARM 역할만으로는 DB에 접속할 수 없습니다.
- `sqlcmd`는 `-b` 옵션으로 실행되므로 오류가 난 파일에서 멈추고 다음 파일을 실행하지 않습니다. 앞에서 실행한 파일의 변경은 남을 수 있으므로 DB 상태를 확인한 뒤 같은 스크립트로 다시 실행합니다.
- 새 데모 DB만 대상으로 합니다. 기존 DB를 삭제하거나 덮어쓰지 않습니다.

## 파일 작성 규칙

워크숍의 초기화 스크립트는 다음 내용이 있는 파일을 실행하지 않습니다. `ConfigurationHygieneTests`도 같은 규칙을 확인합니다.

- DB 사용자, 역할과 로그인 관리, `GRANT`, `REVOKE`, `DENY` 같은 권한 문
- `USE` 문, `$(변수)`와 `:setvar` 같은 sqlcmd 변수 및 명령, `<...>` 형태의 자리 표시자
- DB, 스키마, 테이블 삭제와 `TRUNCATE` 같은 파괴적인 문

파일을 추가하면 이름 앞에 실행 순서 번호(`003-`)를 붙입니다.
