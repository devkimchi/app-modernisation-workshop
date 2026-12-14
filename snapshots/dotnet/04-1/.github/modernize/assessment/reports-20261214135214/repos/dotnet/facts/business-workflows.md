# Core Business Workflows

Contoso University는 학생, 강사, 학과와 강좌 정보를 관리하고 학생의 수강 및 성적 정보를 조회하는 학교 업무 애플리케이션입니다. 주요 사용 흐름은 학생 등록, 강좌·강사 배정 관리와 변경 알림 확인입니다.

## Domain Entities

| Entity | Service / Bounded Context | Description | Key Relationships |
|---|---|---|---|
| Person | 학교 인사·학생 관리 | 학생과 강사의 공통 인적 정보를 나타내는 기반 개념입니다. | Student와 Instructor의 상위 개념입니다. |
| Student | 학생 관리 | 학교에 등록된 학생과 등록일을 나타냅니다. | 여러 Enrollment를 통해 Course와 연결됩니다. |
| Instructor | 강사·교직원 관리 | 강사와 채용일을 나타냅니다. | CourseAssignment로 강좌를 담당하고, OfficeAssignment로 사무실을 배정받으며, Department를 관리할 수 있습니다. |
| Department | 학과 관리 | 예산과 시작일을 가진 학과를 나타냅니다. | 여러 Course를 소유하고 Instructor를 관리자로 둘 수 있습니다. |
| Course | 교육과정 관리 | 학과가 제공하는 강좌와 학점을 나타냅니다. | 하나의 Department에 속하고 Enrollment 및 CourseAssignment를 통해 학생·강사와 연결됩니다. |
| Enrollment | 수강 관리 | 한 학생의 한 강좌 수강 및 선택적 성적을 나타냅니다. | Student와 Course를 연결합니다. 성적은 미입력일 수 있으며 입력된 경우 A, B, C, D, F 중 하나입니다. |
| CourseAssignment | 강의 배정 | 강사와 강좌 간 담당 관계를 나타냅니다. | Instructor와 Course의 다대다 관계를 연결합니다. |
| OfficeAssignment | 사무실 배정 | 강사 한 명의 사무실 위치를 나타냅니다. | Instructor와 일대일 관계입니다. |
| Notification | 변경 알림 | 학교 엔터티의 생성·수정·삭제 내용을 알림 메시지로 표현합니다. | 알림 대상의 종류와 식별자를 참조하며, 현재 알림 서비스는 메시지 큐를 통해 소비자에게 전달합니다. |

## Service-to-Domain Mapping

| Service | Domain Context | Owned Entities | External Dependencies |
|---|---|---|---|
| ContosoUniversity 웹 애플리케이션 | 학생·교육과정·학과·강사 관리 | Person, Student, Instructor, Department, Course, Enrollment, CourseAssignment, OfficeAssignment | 관계형 학교 데이터베이스 |
| 알림 기능 (웹 애플리케이션 내부) | 변경 알림 | Notification | 알림 메시지 큐; 별도 배포 서비스는 확인되지 않았습니다. |

애플리케이션은 단일 MVC 웹 애플리케이션으로 구성되어 별도 마이크로서비스 간 REST/API 호출이나 공유 데이터베이스 경계는 없습니다. 학교 데이터의 원본은 학교 데이터베이스이며, 알림 기능은 엔터티 변경 후 메시지 큐로 이벤트를 보내고 알림 화면이 큐에서 메시지를 읽습니다. Student와 Course 간 수강 정보는 Enrollment로, Instructor와 Course 간 담당 정보는 CourseAssignment로 연결됩니다.

## Primary Workflows

### Workflow 1: 학생 등록 및 변경 알림

직원이 `POST /Students/Create`로 학생 정보를 제출합니다. 시스템은 Person 공통 필수 이름 규칙과 Student의 등록일 검증을 적용하고, 유효하지 않으면 입력 화면에 오류를 표시합니다. 유효한 경우 학생을 학교 데이터베이스에 저장한 다음 Student 생성 알림을 큐에 보냅니다. 알림 전송 실패는 학생 저장을 되돌리지 않으며, 학생 등록은 성공으로 처리됩니다. 등록일 기본값은 오늘이며, 학생 목록에서는 이름·등록일 검색, 정렬 및 페이지 단위 조회를 지원합니다.

학생 상세 화면에서는 기존 Enrollment와 Course를 함께 조회할 수 있지만, 현재 컨트롤러에는 학생의 수강 신청이나 성적 변경을 생성하는 사용자 흐름이 없습니다. 초기 데이터 생성 과정에서 샘플 Enrollment를 입력합니다.

### Workflow 2: 강좌와 교육 자료 관리

직원이 `POST /Courses/Create` 또는 `POST /Courses/Edit/{id}`로 강좌 정보를 제출하고 선택적으로 교육 자료 이미지를 첨부합니다. 모델 유효성 검사 후 이미지가 있으면 확장자와 최대 5MB 크기를 확인합니다. 업로드가 거부되거나 실패하면 폼에 오류를 표시하고 강좌 저장을 진행하지 않습니다. 검증된 파일은 강좌 ID와 고유 식별자를 사용한 이름으로 저장하고, 이미지 경로와 강좌 정보를 데이터베이스에 기록합니다. 저장 후 생성·수정 알림을 큐에 전송합니다. 강좌 삭제 시 연관 이미지 파일도 삭제하려고 시도하며, 파일 삭제 실패는 강좌 삭제를 막지 않습니다.

### Workflow 3: 강사 강좌 배정 관리

직원이 강사 생성 또는 편집 화면에서 담당 강좌를 선택합니다. 생성 시 선택된 강좌 ID로 CourseAssignment 관계를 구성합니다. 편집 시 선택 결과를 기존 배정과 비교하여 새 관계를 추가하고 선택 해제된 관계를 제거한 뒤 변경 내용을 저장하고 강사 변경 알림을 보냅니다. 편집 요청의 강사 정보 갱신이 성공하지 않으면 변경을 저장하지 않고 오류를 표시합니다. 강사 삭제 시 해당 강사가 관리자인 학과가 있으면 관리자 참조를 해제한 뒤 삭제를 저장합니다.

### Workflow 4: 학과 정보의 동시 편집

직원이 학과 정보를 편집하면 시스템은 모델 검증 후 저장을 시도합니다. 다른 사용자가 먼저 같은 학과를 수정한 경우 동시성 충돌을 감지하고, 삭제된 경우 또는 최신 값이 있는 경우를 구분해 안내합니다. 사용자가 최신 값을 확인한 뒤 다시 저장할 수 있도록 현재 값을 화면에 표시합니다. 정상 저장 후 학과 변경 알림을 큐에 전송합니다.

## Cross-Service Data Flows

별도로 배포된 서비스 간의 데이터 집계 흐름은 없습니다. 웹 애플리케이션은 데이터베이스 쿼리에서 관계를 통해 정보를 조합합니다. 예를 들어 학생 상세 조회는 Student와 Enrollment 및 각 Course를 연결하고, 강사 목록은 Instructor와 OfficeAssignment, CourseAssignment, Course 및 Department 정보를 결합할 수 있습니다. 학과 목록은 관리자 Instructor 정보를 포함합니다.

엔터티 생성·수정·삭제 후 알림 기능이 메시지 큐에 Notification을 전송하고, 알림 컨트롤러가 최대 10건까지 읽어 대시보드 응답으로 반환합니다. 알림 큐가 실패해도 원래 데이터 변경은 유지됩니다. 읽음 처리 메서드는 현재 상태를 저장하지 않으며, 읽음 상태를 반영하는 지속성 동작은 구현되어 있지 않습니다. 서비스 장애에 대한 circuit breaker나 대체 데이터 응답은 확인되지 않았습니다.

## Business Workflow Sequence

```mermaid
sequenceDiagram
    participant Staff as "학교 직원"
    participant Web as "학생 관리 화면"
    participant Controller as "학생 관리 기능"
    participant Rules as "학생 등록 규칙"
    participant DB as "학교 데이터베이스"
    participant Queue as "알림 큐"

    Staff->>Web: 학생 정보 제출
    Web->>Controller: POST /Students/Create
    Controller->>Rules: 이름과 등록일 검증
    alt 입력이 유효하지 않음
        Rules-->>Controller: 검증 오류
        Controller-->>Web: 오류와 입력값 반환
        Web-->>Staff: 수정 요청 표시
    else 입력이 유효함
        Rules-->>Controller: 등록 허용
        Controller->>DB: 학생 저장
        DB-->>Controller: 저장된 학생과 식별자
        Controller->>Queue: 학생 생성 알림 전송
        alt 알림 전송 성공
            Queue-->>Controller: 메시지 수락
        else 알림 전송 실패
            Queue-->>Controller: 전송 실패 기록
            Note over Controller,Queue: 알림 실패는 학생 등록을 취소하지 않음
        end
        Controller-->>Web: 학생 목록으로 이동
        Web-->>Staff: 등록 완료 표시
    end
```

## Business Rules & Decision Logic

- **Person 이름 검증:** 성과 이름은 필수이며 각각 최대 50자입니다.
- **Student 등록일 검증:** 등록일은 필수이고 1753-01-01부터 9999-12-31까지여야 하며 기본값은 오늘입니다. 생성·수정 흐름에서 기본값/최솟값과 허용 범위를 확인합니다.
- **Instructor 채용일 검증:** 채용일은 필수이며 1753-01-01부터 9999-12-31까지여야 합니다.
- **Course 검증:** 제목은 3~50자, 학점은 0~5 범위입니다. 코드에서 제목 필수 규칙은 선언되어 있지 않습니다.
- **강좌 이미지 검증:** 허용 확장자는 jpg, jpeg, png, gif, bmp이며 크기는 5MB 이하여야 합니다.
- **Department 검증 및 동시성:** 학과명은 3~50자 범위로 제한되며 예산은 통화 값입니다. 편집 시 RowVersion 기반 동시성 충돌을 표시하고 최신 데이터 확인을 유도합니다.
- **Enrollment 및 배정:** 성적은 선택 사항이며 입력 시 A, B, C, D, F 중 하나입니다. 강사-강좌 관계는 선택 항목에 따라 추가 또는 제거됩니다. 강사 삭제 시 해당 강사가 관리자인 학과의 관리자 참조를 해제합니다.
- **상태 변경 및 계산:** 학생·강사·학과·강좌 변경에 대해 생성, 수정, 삭제 알림을 생성합니다. 등록일별 학생 수는 집계 화면에서 계산됩니다. 수강 상태 전이, 정원 제한, 수강 신청 가능 기간은 코드에서 확인되지 않았습니다.
- **저장 및 오류 처리:** 각 업무 변경은 데이터베이스 `SaveChanges` 호출로 저장된 후 알림 큐 전송을 시도합니다. 데이터베이스 변경과 큐 전송을 묶는 분산 트랜잭션이나 outbox 패턴은 확인되지 않았습니다. 학생 저장 오류는 오류 로그와 화면 메시지로 처리하고, 부서 편집 충돌은 최신 값과 함께 표시합니다.
- **알림 정책:** 알림 생성 주체는 기본적으로 `System`이며, 알림 전송 실패는 주 업무 변경을 실패로 만들지 않습니다. 큐 소비는 한 번에 최대 10건이며, 읽음 처리의 저장 동작은 구현되어 있지 않습니다.
- **접근 제어:** 전역 인증 필터는 설정에서 비활성화되어 있습니다. 컨트롤러 주석의 역할별 접근 의도는 실제 권한 규칙으로 적용되지 않습니다.
