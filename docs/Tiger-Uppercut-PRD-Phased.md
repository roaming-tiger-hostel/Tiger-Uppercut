# Tiger Uppercut - Phased PRD

**호스텔/게스트하우스 PMS 10단계 개발 계획**

---

## Phase 의존성 다이어그램

```
Phase 1 (인증)
  ↓
Phase 2 (호텔/멀티테넌트)
  ↓
Phase 3 (객실/침대) ←──────────────────┐
  ↓                                   │
Phase 4 (예약 기본) ──→ Phase 5 (예약 고급)
  ↓                         ↓
Phase 6 (청소) ←──────────────┘
  ↓
Phase 7 (세탁)
  ↓
Phase 8 (Channex) ←── Phase 4, 5 필요
  ↓
Phase 9 (커뮤니케이션) ←── Phase 4, 5 필요
  ↓
Phase 10 (대시보드/통합)
```

---

## 기술 스택

| 항목 | 기술 |
|------|------|
| 언어 | Ruby |
| 프레임워크 | Ruby on Rails |
| 데이터베이스 | SQLite |
| 프론트엔드 | Hotwire (Turbo + Stimulus) |
| 스타일링 | Tailwind CSS |
| 백그라운드 잡 | Sidekiq |
| LLM | Claude API / OpenAI API |
| 배포 | Docker / Kamal |

---

# Phase 1: 인증 (Authentication)

## 1.1 목표

사용자 인증 시스템 구축. 회원가입, 로그인, 세션 관리.

## 1.2 의존성

- 없음 (기반 Phase)

## 1.3 데이터 모델

### users 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 사용자 ID |
| `email` | String (unique) | 이메일 (로그인 ID) |
| `encrypted_password` | String | 암호화된 비밀번호 |
| `name` | String | 사용자 이름 |
| `is_super_admin` | Boolean | 슈퍼 어드민 여부 (기본: false) |
| `created_at` | Timestamp | 생성 시각 |
| `updated_at` | Timestamp | 수정 시각 |

## 1.4 핵심 기능

### 1.4.1 회원가입

**입력 필드**:
- 이메일 (필수, 유니크)
- 비밀번호 (필수, 8자 이상)
- 비밀번호 확인 (필수)
- 이름 (필수)

**처리 플로우**:
```
1. 이메일 중복 검사
2. 비밀번호 유효성 검증
3. 비밀번호 암호화 (bcrypt)
4. 사용자 레코드 생성
5. 자동 로그인 처리
6. 호텔 선택 페이지로 리다이렉트
```

### 1.4.2 로그인

**입력 필드**:
- 이메일
- 비밀번호

**처리 플로우**:
```
1. 이메일로 사용자 조회
2. 비밀번호 검증
3. 세션 생성
4. 호텔 선택 페이지로 리다이렉트
```

### 1.4.3 로그아웃

```
1. 세션 삭제
2. 로그인 페이지로 리다이렉트
```

### 1.4.4 비밀번호 변경

**입력 필드**:
- 현재 비밀번호
- 새 비밀번호
- 새 비밀번호 확인

## 1.5 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /users/sign_up | 회원가입 폼 |
| POST | /users | 회원가입 처리 |
| GET | /users/sign_in | 로그인 폼 |
| POST | /users/sign_in | 로그인 처리 |
| DELETE | /users/sign_out | 로그아웃 |
| GET | /users/edit | 비밀번호 변경 폼 |
| PATCH | /users | 비밀번호 변경 처리 |

## 1.6 UI 컴포넌트

- 회원가입 폼
- 로그인 폼
- 비밀번호 변경 폼

## 1.7 완료 조건

- [ ] 회원가입 → 자동 로그인 → 호텔 선택 페이지 도달
- [ ] 로그인/로그아웃 정상 동작
- [ ] 비밀번호 암호화 저장 확인
- [ ] 미인증 사용자 접근 시 로그인 페이지로 리다이렉트

---

# Phase 2: 호텔 & 멀티테넌트 (Hotel & Multi-tenancy)

## 2.1 목표

멀티테넌트 구조 구축. 호텔 생성, 팀 멤버 관리, 역할 기반 권한.

## 2.2 의존성

- Phase 1 (인증)

## 2.3 데이터 모델

### hotels 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | String (UUID, PK) | 호텔 고유 ID |
| `name` | String | 호텔명 |
| `slug` | String (unique) | URL 슬러그 |
| `timezone` | String | 타임존 (기본: Asia/Seoul) |
| `currency` | String | 통화 (기본: KRW) |
| `created_at` | Timestamp | 생성 시각 |
| `updated_at` | Timestamp | 수정 시각 |

### hotel_members 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 멤버십 ID |
| `hotel_id` | String (FK) | 호텔 FK |
| `user_id` | Integer (FK) | 사용자 FK |
| `role` | Enum | owner/admin/staff |
| `created_at` | Timestamp | 생성 시각 |

## 2.4 역할 및 권한

| 역할 | 예약 관리 | 청소 작업 | 세탁 관리 | 팀 관리 | 설정 변경 |
|------|-----------|-----------|-----------|---------|-----------|
| **Owner** | O | O | O | O | O |
| **Admin** | O | O | O | X | 일부 |
| **Staff** | 조회만 | O | 조회만 | X | X |

## 2.5 핵심 기능

### 2.5.1 호텔 생성

**입력 필드**:
- 호텔명 (필수)
- 슬러그 (필수, 고유, URL용)
- 타임존 (기본: Asia/Seoul)
- 통화 (기본: KRW)

**처리 플로우**:
```
1. 슬러그 유니크 검증
2. 호텔 레코드 생성
3. 생성자를 owner로 hotel_members에 추가
4. 호텔 선택 화면으로 리다이렉트
```

### 2.5.2 호텔 선택

**처리 플로우**:
```
1. 사용자가 소속된 호텔 목록 조회
2. 호텔 선택 시 세션에 current_hotel_id 저장
3. 대시보드로 리다이렉트
```

### 2.5.3 팀 멤버 관리

**멤버 추가**:
```
1. Owner가 이메일 주소 입력
2. 해당 이메일로 등록된 사용자 검색
3. 존재하면 → 역할 선택 후 추가
4. 존재하지 않으면 → 에러 (먼저 가입 필요)
```

**역할 변경**:
```
1. Owner만 역할 변경 가능
2. 마지막 Owner는 역할 변경 불가 (최소 1명 유지)
```

**멤버 제거**:
```
1. Owner가 다른 멤버 제거 가능
2. 자신도 제거 가능 (탈퇴)
3. 마지막 Owner는 제거 불가
```

### 2.5.4 슈퍼 어드민

`users.is_super_admin = true`인 사용자:
- 모든 호텔 접근 가능
- 호텔 삭제 권한
- 플랫폼 레벨 설정 변경

## 2.6 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /hotels | 호텔 목록 (선택 화면) |
| GET | /hotels/new | 호텔 생성 폼 |
| POST | /hotels | 호텔 생성 |
| GET | /hotels/:id/edit | 호텔 설정 |
| PATCH | /hotels/:id | 호텔 수정 |
| POST | /hotels/:id/select | 호텔 선택 |
| GET | /hotels/:id/members | 팀 멤버 목록 |
| POST | /hotels/:id/members | 멤버 추가 |
| PATCH | /hotels/:id/members/:member_id | 역할 변경 |
| DELETE | /hotels/:id/members/:member_id | 멤버 제거 |

## 2.7 UI 컴포넌트

- 호텔 선택 화면
- 호텔 생성 폼
- 호텔 설정 페이지
- 팀 멤버 관리 UI

## 2.8 권한 체크 (ApplicationController)

```ruby
class ApplicationController < ActionController::Base
  before_action :authenticate_user!
  before_action :set_current_hotel
  before_action :authorize_hotel_access!

  private

  def set_current_hotel
    @current_hotel = Hotel.find(session[:current_hotel_id])
  rescue ActiveRecord::RecordNotFound
    redirect_to select_hotel_path
  end

  def authorize_hotel_access!
    membership = current_user.hotel_members.find_by(hotel: @current_hotel)
    unless membership || current_user.is_super_admin?
      redirect_to root_path, alert: "접근 권한이 없습니다"
    end
  end

  def require_role(*roles)
    membership = current_user.hotel_members.find_by(hotel: @current_hotel)
    unless roles.include?(membership&.role&.to_sym)
      redirect_to root_path, alert: "이 작업을 수행할 권한이 없습니다"
    end
  end
end
```

## 2.9 완료 조건

- [ ] 호텔 생성 → 생성자가 Owner로 자동 등록
- [ ] 호텔 선택 시 세션에 current_hotel_id 저장
- [ ] 미소속 호텔 접근 시 권한 에러
- [ ] Owner만 멤버 추가/제거/역할 변경 가능
- [ ] Staff 역할로 예약 수정 시도 시 권한 에러

---

# Phase 3: 객실 & 침대 관리 (Rooms & Beds)

## 3.1 목표

호스텔의 객실과 침대 구조 관리. Channex 룸타입 매핑 준비.

## 3.2 의존성

- Phase 2 (호텔/멀티테넌트)

## 3.3 데이터 모델

### rooms 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 객실 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `name` | String | 객실명 (예: "3rd Floor (Women)") |
| `gender` | Enum | male/female/mixed |
| `floor` | Integer | 층수 |
| `created_at` | Timestamp | 생성 시각 |
| `updated_at` | Timestamp | 수정 시각 |

### beds 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 침대 ID |
| `room_id` | Integer (FK) | 객실 FK |
| `name` | String | 침대명 (예: "301A") |
| `position` | String | 위치 코드 (TR/BR/TL/BL 등) |
| `score` | Integer | 침대 선호도 점수 (기본: 50) |
| `created_at` | Timestamp | 생성 시각 |
| `updated_at` | Timestamp | 수정 시각 |

### room_mappings 테이블 (Phase 8 대비)

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 매핑 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `room_id` | Integer (FK) | 로컬 객실 FK |
| `channex_room_type_id` | String (nullable) | Channex 룸타입 ID |
| `created_at` | Timestamp | 생성 시각 |

## 3.4 침대 점수 (score) 기준 예시

| 조건 | 점수 |
|------|------|
| 창가 위치 | +40 |
| 개인 콘센트 | +30 |
| 하단 침대 | +20 |
| 화장실 근처 | +10 |
| 기본값 | 50 |

> 점수는 호텔별로 커스터마이징 가능. 높은 점수 = 더 좋은 침대.

## 3.5 객실/침대 구조 예시

```
3층 (여성 전용)
├── 객실 301: 301A, 301B, 301C, 301D
├── 객실 302: 302A, 302B, 302C, 302D
├── 객실 303: 303A, 303B, 303C, 303D
└── 객실 304: 304A, 304B, 304C, 304D

4층 (남성 전용)
├── 객실 401: 401A, 401B, 401C, 401D
├── 객실 402: 402A, 402B, 402C, 402D
├── 객실 403: 403A, 403B, 403C, 403D
└── 객실 404: 404A, 404B, 404C, 404D
```

**침대 위치 코드**:
- A, C, E, G: 상단 침대 (이층침대 위)
- B, D, F, H: 하단 침대 (이층침대 아래)

## 3.6 핵심 기능

### 3.6.1 객실 CRUD

**객실 생성**:
- 객실명 (필수)
- 성별 구분 (필수: male/female/mixed)
- 층수 (필수)

**객실 수정/삭제**:
- 삭제 시 하위 침대도 함께 삭제 (cascade)
- 예약이 있는 침대가 포함된 객실은 삭제 불가

### 3.6.2 침대 CRUD

**침대 생성**:
- 침대명 (필수)
- 위치 코드 (선택)
- 점수 (기본: 50)

**침대 수정/삭제**:
- 활성 예약이 있는 침대는 삭제 불가

### 3.6.3 객실/침대 구조 조회

층별, 성별로 그룹화된 트리 구조 반환.

## 3.7 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /rooms | 객실 목록 |
| GET | /rooms/new | 객실 생성 폼 |
| POST | /rooms | 객실 생성 |
| GET | /rooms/:id/edit | 객실 수정 폼 |
| PATCH | /rooms/:id | 객실 수정 |
| DELETE | /rooms/:id | 객실 삭제 |
| GET | /rooms/:room_id/beds | 침대 목록 |
| POST | /rooms/:room_id/beds | 침대 생성 |
| PATCH | /beds/:id | 침대 수정 |
| DELETE | /beds/:id | 침대 삭제 |

## 3.8 UI 컴포넌트

- 객실/침대 트리 뷰 (층별 구조)
- 객실 생성/수정 폼
- 침대 생성/수정 폼
- 침대 점수 설정 UI

## 3.9 완료 조건

- [ ] 객실 CRUD 정상 동작
- [ ] 침대 CRUD 정상 동작
- [ ] 층별/성별 그룹화된 구조 조회
- [ ] 예약 있는 침대/객실 삭제 시 에러 처리
- [ ] hotel_id로 데이터 격리 확인

---

# Phase 4: 예약 기본 (Bookings - Basic)

## 4.1 목표

예약 CRUD, 직접 예약 생성, 캘린더 뷰 구현.

## 4.2 의존성

- Phase 3 (객실/침대)

## 4.3 데이터 모델

### bookings 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 예약 고유 ID |
| `hotel_id` | String (FK) | 소속 호텔 ID |
| `bed_id` | Integer (FK, nullable) | 배정된 침대 ID |
| `check_in_date` | String (YYYY-MM-DD) | 체크인 날짜 |
| `check_out_date` | String (YYYY-MM-DD) | 체크아웃 날짜 |
| `arrival_hour` | String (nullable) | 도착 예정 시간 (HH:MM) |
| `gender` | Enum | male/female/mixed |
| `platform` | String | 예약 플랫폼 (direct/airbnb/hostelworld/booking) |
| `guest_name` | String | 게스트 이름 |
| `guest_surname` | String (nullable) | 게스트 성 |
| `guest_email` | String (nullable) | 이메일 |
| `guest_phone` | String (nullable) | 연락처 |
| `guest_country` | String (nullable) | 국가 코드 |
| `occupancy_adults` | Integer | 성인 인원 (기본: 1) |
| `occupancy_children` | Integer | 아동 인원 (기본: 0) |
| `total_price` | Integer (nullable) | 총 가격 (원화) |
| `currency` | String | 통화 코드 (기본: KRW) |
| `notes` | Text (nullable) | 게스트 특별 요청사항 |
| `created_at` | Timestamp | 생성 시각 |
| `updated_at` | Timestamp | 수정 시각 |

## 4.4 핵심 기능

### 4.4.1 직접 예약 생성 (Manual Booking)

**입력 필드**:
- 게스트 이름 (필수)
- 체크인 날짜 (필수)
- 체크아웃 날짜 (필수, 체크인 이후)
- 성별 (필수) - 침대 필터링에 사용
- 플랫폼 (필수) - "direct" 기본값
- 침대 선택 (필수)
- 총 가격 (선택)
- 인원수 (선택)

**처리 플로우**:
```
1. 유효성 검증
   - check_out_date > check_in_date 확인
   - 성별 필수 확인
   - 플랫폼 필수 확인
   - 침대 ID 필수 확인

2. 침대 가용성 확인
   - 선택한 침대가 해당 날짜 범위에 다른 예약과 겹치는지 확인
   - 오버랩 조건: (기존예약.check_in < 신규.check_out) AND (기존예약.check_out > 신규.check_in)

3. 오버랩 발생 시
   - 기존 예약 정보 표시 (게스트명, 날짜)
   - 에러 반환

4. 예약 생성
   - DB에 예약 레코드 INSERT
```

### 4.4.2 예약 수정

**수정 가능 필드**: 게스트명, 날짜, 성별, 플랫폼, 침대, 가격, 인원수

**처리 플로우**:
```
1. 기존 예약 조회

2. 침대 변경 시
   - 새 침대의 가용성 확인
   - 겹치면 에러 반환

3. 날짜 변경 시
   - 현재 침대의 새 날짜 범위 가용성 확인
   - 겹치면 에러 반환

4. 예약 업데이트
```

### 4.4.3 예약 삭제

```
1. 예약 조회
2. 예약 삭제
```

### 4.4.4 캘린더 뷰

**표시 정보**:
- 30일 기준 그리드 (이전/다음/오늘 네비게이션)
- Y축: 층별 → 침대별
- X축: 날짜
- 각 셀: 해당 날짜에 침대가 점유되면 예약 바 표시

**예약 바 색상** (플랫폼별):
- Airbnb: 분홍색
- Hostelworld: 주황색
- Booking.com: 파란색
- Direct: 녹색

**추가 정보**:
- 층별 가용성 행 (남은 침대 수)

### 4.4.5 침대 그리드 선택기

**용도**: 예약 생성/수정 시 침대 선택 UI

**표시**:
- 층별/객실별 그리드 레이아웃 (성별 필터링)
- 색상 코드:
  - 초록색: 선택 가능
  - 회색: 점유됨
  - 파란색: 현재 선택

**로직**:
- 성별에 따라 남성층/여성층만 표시
- 선택한 날짜 범위와 겹치는 예약 확인

### 4.4.6 미배정 예약 큐

- bed_id가 null인 예약들 목록
- 클릭하여 상세 보기 및 침대 배정

## 4.5 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /bookings | 예약 목록 |
| GET | /bookings/calendar | 캘린더 뷰 |
| GET | /bookings/unassigned | 미배정 예약 큐 |
| GET | /bookings/new | 예약 생성 폼 |
| POST | /bookings | 예약 생성 |
| GET | /bookings/:id | 예약 상세 |
| GET | /bookings/:id/edit | 예약 수정 폼 |
| PATCH | /bookings/:id | 예약 수정 |
| DELETE | /bookings/:id | 예약 삭제 |
| GET | /beds/availability | 침대 가용성 조회 (날짜 범위) |

## 4.6 UI 컴포넌트

- 30일 캘린더 그리드
- 예약 생성/수정 폼
- 침대 그리드 선택기
- 예약 상세 모달
- 미배정 예약 큐

## 4.7 에러 케이스

| 에러 코드 | 상황 | 사용자 메시지 |
|----------|------|-------------|
| `INVALID_DATE_RANGE` | checkOut <= checkIn | "체크아웃 날짜는 체크인 날짜 이후여야 합니다" |
| `MISSING_REQUIRED_FIELD` | 필수 필드 누락 | "{필드명}을(를) 입력해주세요" |
| `BED_NOT_AVAILABLE` | 침대 이미 점유됨 | "해당 침대는 선택한 기간에 이미 예약되어 있습니다" |
| `NO_BEDS_AVAILABLE` | 가용 침대 없음 | "선택한 기간에 가용한 침대가 없습니다" |

## 4.8 완료 조건

- [ ] 직접 예약 CRUD 정상 동작
- [ ] 침대 가용성 검증 동작
- [ ] 캘린더 뷰에서 예약 바 표시
- [ ] 미배정 예약 큐 동작
- [ ] 침대 그리드 선택기에서 가용/점유 상태 표시

---

# Phase 5: 예약 고급 (Bookings - Advanced)

## 5.1 목표

침대 교환, 예약 병합/분할, 자동 침대 최적화.

## 5.2 의존성

- Phase 4 (예약 기본)

## 5.3 추가 데이터 모델

### booking_merge_groups 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 병합 그룹 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `reason` | Enum | same_guest / extend_stay |
| `created_by` | Integer (FK) | 생성자 |
| `created_at` | Timestamp | 생성 시각 |

### booking_merge_links 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 링크 ID |
| `merge_group_id` | Integer (FK) | 병합 그룹 FK |
| `booking_id` | Integer (FK) | 예약 FK |
| `position` | Integer | 순서 (체크인 날짜 순) |

### bookings 테이블 추가 필드 (Phase 4 확장)

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `notification_sent_at` | Timestamp (nullable) | 안내 메시지 발송 시각 |
| `ai_analysis` | JSON (nullable) | AI 분석 결과 캐시 |
| `ai_analyzed_at` | Timestamp (nullable) | 분석 시각 |

### bed_optimization_settings 테이블

| 필드명 | 타입 | 기본값 | 설명 |
|--------|------|--------|------|
| `hotel_id` | String (PK, FK) | - | 호텔 ID |
| `enabled` | Boolean | true | 자동 최적화 활성화 |
| `allow_auto_swap` | Boolean | true | 자동 Swap 허용 |
| `allow_priority_realloc` | Boolean | true | 우선순위 재배치 허용 |
| `max_swaps_per_booking` | Integer | 5 | 예약당 최대 Swap 횟수 |
| `cutoff_hour` | Integer | 14 | 당일 이동 금지 시작 시각 |

## 5.4 핵심 기능

### 5.4.1 침대 교환 (Bed Swap)

**시나리오**: 예약 A의 침대를 예약 B의 침대로 옮기고 싶을 때 (날짜가 겹침)

**입력**:
- source_booking_id: 옮길 예약
- target_booking_ids: 교환 대상 예약들 (복수 가능)

**처리 플로우**:
```
1. 소스 예약과 타겟 예약들 조회
2. 침대 교환 실행
   - 소스 예약 → 타겟 예약의 침대로
   - 타겟 예약들 → 소스 예약의 침대로
3. 트랜잭션으로 모든 변경 저장
```

### 5.4.2 예약 병합 (Merge Bookings)

**목적**: 같은 게스트가 연속으로 예약한 경우, 중간 청소를 생략하기 위해 하나로 묶음

**병합 조건**:
- 같은 침대 (bed_id 동일)
- 연속된 날짜 (A.check_out_date === B.check_in_date)
- 이미 병합되지 않은 예약들

**처리 플로우**:
```
1. 병합 가능성 검증
   - 최소 2개 예약 필요
   - 같은 bed_id 확인
   - 날짜 연속성 확인

2. 병합 그룹 생성
   - booking_merge_groups에 INSERT

3. 병합 링크 생성
   - 체크인 날짜순 정렬
   - 각 예약에 position 부여 (0, 1, 2...)
   - booking_merge_links에 INSERT

4. 효과
   - 캘린더에서 하나의 연속 예약 바로 표시
   - 중간 경계일에 청소 스킵 (Phase 6)
```

**UI 표시**:
- 캘린더에서 병합된 예약은 하나의 연속 바로 렌더링
- 내부 경계선은 보라색 구분선으로 표시

### 5.4.3 예약 병합 해제 (Unmerge)

```
1. 병합 그룹 ID로 링크들 조회
2. booking_merge_links 삭제
3. booking_merge_groups 삭제
4. 원본 예약 데이터는 그대로 유지
```

### 5.4.4 예약 분할 (Split Booking)

**목적**: 장기 예약을 중간에 나누어 침대 이동 가능하게 함

**분할 조건**:
- 최소 2박 이상의 예약
- 분할 날짜: check_in_date < split_date < check_out_date

**처리 플로우**:
```
1. 분할 가능 날짜 계산
   - check_in 다음날 ~ check_out 전날

2. 분할 날짜 선택 (UI에서)

3. 가격 분할
   - price_details 있으면: 날짜별로 정확히 분배
   - 없으면: 박수 비율로 분배

4. 원본 예약 수정
   - check_out_date = split_date
   - total_price 업데이트

5. 새 예약 생성
   - check_in_date = split_date
   - check_out_date = 원본 check_out_date
   - 나머지 필드 복사
```

### 5.4.5 자동 침대 최적화

**최적화 원칙**:
```
높은 guest_value → 높은 bed_score 침대
낮은 guest_value → 낮은 bed_score 침대

목표: Σ(guest_value × bed_score) 최대화
```

**guest_value 계산**:
```ruby
guest_value = (total_price / nights)
            + (direct_booking? ? 10000 : 0)
            + (repeater? ? 5000 : 0)
```

**당일 예약 제약**:
```ruby
CUTOFF_HOUR = 14  # 안내 메시지 발송 시간

def movable?(reservation)
  return true unless reservation.check_in_date == Date.today
  return true if Time.current.hour < CUTOFF_HOUR
  return !reservation.notification_sent?
end
```

**Greedy 알고리즘 (기본)**:
```
1. 예약을 guest_value 내림차순 정렬
2. 침대를 bed_score 내림차순 정렬
3. 각 예약에 대해:
   a. 가용한 가장 높은 점수 침대 선택
   b. 연속성 제약 확인
   c. 배정 확정
```

## 5.5 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| POST | /bookings/swap | 침대 교환 |
| POST | /bookings/merge | 예약 병합 |
| DELETE | /bookings/merge/:group_id | 병합 해제 |
| POST | /bookings/:id/split | 예약 분할 |
| POST | /bookings/:id/optimize | 자동 침대 최적화 |
| GET | /settings/bed_optimization | 최적화 설정 조회 |
| PATCH | /settings/bed_optimization | 최적화 설정 수정 |

## 5.6 UI 컴포넌트

- 침대 교환 다이얼로그
- 예약 병합 다이얼로그
- 예약 분할 날짜 선택기
- 최적화 설정 페이지
- 병합된 예약 연속 바 (캘린더)

## 5.7 완료 조건

- [ ] 침대 교환 정상 동작
- [ ] 예약 병합/해제 정상 동작
- [ ] 캘린더에서 병합된 예약 연속 바로 표시
- [ ] 예약 분할 시 가격 올바르게 분배
- [ ] 당일 체크인 + 14시 이후 자동 이동 불가

---

# Phase 6: 청소/하우스키핑 관리 (Cleaning)

## 6.1 목표

침대별 물리 상태 추적, 청소 작업 할당, 스태프 작업 플로우.

## 6.2 의존성

- Phase 4 (예약 기본)
- Phase 5 (예약 고급) - 병합 예약 처리

## 6.3 핵심 원칙

**중요**: 예약 CRUD 작업은 침대 상태를 절대 변경하지 않음

| 구분 | 물리 상태 (Physical State) | 예약 상태 (Booking Status) |
|------|--------------------------|--------------------------|
| 목적 | 침대의 실제 청소 상태 | 예약 관점의 상태 표시 |
| 변경 주체 | 청소 스태프의 액션만 | 예약 데이터에서 계산 |
| 값 | DIRTY/STRIPPED/READY/OUT_OF_ORDER | check-in/check-out/split/staying/empty |

## 6.4 데이터 모델

### bed_states 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 상태 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `bed_id` | Integer (FK) | 침대 ID |
| `date` | String (YYYY-MM-DD) | 상태 기록 날짜 |
| `state` | Enum | DIRTY/STRIPPED/READY/OUT_OF_ORDER |
| `updated_by` | Integer (FK) | 상태 변경 사용자 |
| `override_reason` | String (nullable) | 매니저 오버라이드 사유 |
| `out_of_order_reason` | String (nullable) | 사용불가 사유 |
| `updated_at` | Timestamp | 수정 시각 |

### bed_state_logs 테이블 (감사 로그)

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 로그 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `bed_id` | Integer (FK) | 침대 ID |
| `date` | String | 작업 대상 날짜 |
| `action` | String | 액션 코드 |
| `previous_state` | String | 이전 상태 |
| `new_state` | String | 새 상태 |
| `performed_by` | Integer (FK) | 수행자 |
| `performed_at` | Timestamp | 수행 시각 |
| `reason` | String (nullable) | 사유 |

### cleaning_tasks 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 작업 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `bed_id` | Integer (FK) | 침대 ID |
| `date` | String | 작업 날짜 |
| `task_type` | Enum | replace/remove/set |
| `completed` | Boolean | 완료 여부 |
| `skipped` | Boolean | 스킵 여부 |
| `assigned_to` | Integer (FK, nullable) | 담당 스태프 |
| `created_at` | Timestamp | 생성 시각 |

## 6.5 물리 상태 (Physical State)

| 상태 | 의미 | 스태프 액션 | 결과 상태 |
|------|------|-----------|---------|
| **DIRTY** | 청소 필요 (체크아웃 후) | 시트 수거 | STRIPPED |
| **STRIPPED** | 시트 수거 완료 | 시트 세팅 | READY |
| **READY** | 사용 가능 | - | - |
| **OUT_OF_ORDER** | 사용 불가 (고장 등) | 서비스 복구 | DIRTY |

**상태 결정 로직**:
```ruby
def get_physical_state(bed_id, query_date, bookings, bed_states)
  # 1. 해당 침대의 query_date 이전 마지막 체크아웃 날짜 찾기
  last_checkout = find_last_checkout(bed_id, query_date, bookings)

  # 2. 해당 침대의 query_date 이전 마지막 스태프 액션 찾기
  last_action = find_last_action(bed_id, query_date, bed_states)

  # 3. 체크아웃 기록 없음
  return last_action&.state || :READY if last_checkout.nil?

  # 4. 체크아웃만 있고 스태프 액션 없음
  return :DIRTY if last_action.nil?

  # 5. 둘 다 있음
  if last_checkout > last_action.date
    :DIRTY  # 새 체크아웃 발생
  else
    last_action.state
  end
end
```

## 6.6 예약 상태 (Booking Status)

| 상태 | 조건 | 의미 |
|------|------|------|
| **check-in** | check_in_date == query_date | 오늘 입실 예정 |
| **check-out** | check_out_date == query_date | 오늘 퇴실 |
| **split** | 같은 날 check-out + check-in | 손님 교체 (긴급 청소) |
| **staying** | check_in < query_date < check_out | 투숙 중 |
| **empty** | 해당 날짜에 예약 없음 | 빈 침대 |

**병합 예약 처리**:
```
split 상황에서 두 예약이 같은 병합 그룹이면:
→ split 대신 staying 반환
→ 청소 작업 스킵
```

## 6.7 청소 작업 타입

| 타입 | 코드 | 설명 | 사용 상황 |
|------|------|------|----------|
| **교체** | replace | 시트 전체 교체 | 체크아웃, split |
| **수거** | remove | 시트 제거만 | 시트 부족 시 다운그레이드 |
| **세팅** | set | 시트 끼우기만 | 이미 수거된 침대 |
| **없음** | null | 작업 불필요 | 투숙 중, 준비 완료 |

**작업 결정 로직** (computeTask):
```ruby
def compute_task(booking_status, physical_state, override = nil)
  case booking_status
  when :split
    :replace  # 무조건 (오버라이드 무시)
  when :check_out
    override || :replace
  when :check_in
    case physical_state
    when :DIRTY then :replace
    when :STRIPPED then :set
    when :READY then nil
    end
  when :empty
    override  # 유지보수용
  when :staying
    nil  # 무조건
  end
end
```

## 6.8 스태프 뷰 (Cleaning Staff View)

**용도**: 청소 스태프가 침대 상태를 전이시키는 UI

**상태별 버튼**:
- DIRTY: [수거] 버튼 → STRIPPED
- STRIPPED: [세팅] 버튼 → READY, [수거취소] 버튼 → DIRTY
- READY: [더러움표시] 버튼 → DIRTY
- 모든 상태: [사용불가] 버튼 → OUT_OF_ORDER

**추가 표시**:
- 예약 상태 (체크인/체크아웃 게스트 이름)
- 병합 표시 (병합된 예약임을 알림)

## 6.9 매니저 뷰 (Cleaning Manage View)

**용도**: 매니저가 스태프에게 청소 작업 할당

**기능**:
1. 날짜 선택
2. 모든 침대의 자동 계산된 작업 타입 표시
3. 수동 오버라이드 (예: replace → remove 다운그레이드)
4. 담당자 할당

## 6.10 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /cleaning | 청소 대시보드 (날짜별) |
| GET | /cleaning/staff | 스태프 뷰 |
| GET | /cleaning/manage | 매니저 뷰 |
| POST | /bed_states | 상태 전이 |
| PATCH | /cleaning_tasks/:id | 작업 오버라이드/할당 |
| GET | /bed_state_logs | 감사 로그 조회 |

**상태 전이 요청**:
```json
{
  "bed_id": 1,
  "transition": "collect_linen",
  "date": "2026-01-22",
  "reason": "optional reason"
}
```

**전이 타입**:
- `collect_linen`: DIRTY → STRIPPED
- `set_linen`: STRIPPED → READY
- `mark_dirty`: READY → DIRTY
- `undo_collect`: STRIPPED → DIRTY
- `undo_set`: READY → STRIPPED
- `mark_out_of_order`: * → OUT_OF_ORDER
- `restore_service`: OUT_OF_ORDER → DIRTY

## 6.11 UI 컴포넌트

- 스태프 뷰 (층별 침대 카드)
- 매니저 뷰 (작업 할당 테이블)
- 상태 전이 버튼
- 감사 로그 뷰

## 6.12 완료 조건

- [ ] 스태프가 상태 전이 버튼으로 침대 상태 변경
- [ ] 물리 상태와 예약 상태 올바르게 계산
- [ ] 병합된 예약의 중간 경계일에 청소 스킵
- [ ] 매니저가 작업 오버라이드 가능
- [ ] 감사 로그 기록

---

# Phase 7: 세탁 관리 (Laundry)

## 7.1 목표

세탁물 수거/수령 배치 관리, 월별 정산.

## 7.2 의존성

- Phase 6 (청소 관리) - 시트 수거와 연계

## 7.3 데이터 모델

### laundry_batches 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 배치 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `type` | Enum | pickup (수거) / delivery (수령) |
| `date` | String (YYYY-MM-DD) | 배치 날짜 |
| `note` | String (nullable) | 메모 |
| `created_at` | Timestamp | 생성 시각 |

### laundry_batch_items 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 아이템 ID |
| `batch_id` | Integer (FK) | 배치 FK |
| `item_type` | Enum | 품목 타입 |
| `quantity` | Integer | 수량 |

### laundry_prices 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 가격 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `item_type` | Enum | 품목 타입 |
| `price` | Integer | 단가 (원) |
| `updated_at` | Timestamp | 수정 시각 |

## 7.4 품목 타입

| 코드 | 한글명 | 기본 단가 |
|------|--------|-----------|
| `sheet` | 고무줄 시트 | 1,500원 |
| `duvet_cover` | 이불 커버 | 2,500원 |
| `duvet` | 이불 | 3,000원 |
| `pillowcase` | 베개피 | 1,000원 |
| `towel` | 수건 | 1,000원 |
| `pad` | 패드 | 2,000원 |

## 7.5 핵심 기능

### 7.5.1 배치 기록

**세탁일 검증**:
- 정기 세탁일: 화요일, 금요일, 일요일
- 비정기 날짜 선택 시 경고 표시 (저장은 허용)

**입력 필드**:
- 날짜 (필수)
- 유형 (필수: pickup/delivery)
- 품목별 수량 (최소 1개 필수)
- 메모 (선택)

**처리 플로우**:
```
1. 날짜, 유형, 품목별 수량 입력
2. 유효성 검증 (최소 1개 품목 필수)
3. laundry_batches INSERT
4. laundry_batch_items INSERT (품목별)
```

### 7.5.2 배치 목록 조회

- 날짜 범위 필터
- 유형 필터 (수거/수령)
- 품목별 수량 합계

### 7.5.3 월별 정산

**비용 계산**:
- 비용 = 수거 수량 × 단가 (수거 기준)
- 수령 수량은 참고용 (분실/파손 확인)

**정산 리포트**:
- 월별 품목별 수거량
- 품목별 단가
- 품목별 소계
- 총 비용

### 7.5.4 가격 설정

- 품목별 단가 조회
- 단가 수정 (즉시 저장)
- 신규 호텔은 기본값으로 초기화

## 7.6 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /laundry | 배치 목록 |
| GET | /laundry/new | 배치 생성 폼 |
| POST | /laundry | 배치 생성 |
| GET | /laundry/:id | 배치 상세 |
| DELETE | /laundry/:id | 배치 삭제 |
| GET | /laundry/settlement | 월별 정산 |
| GET | /laundry/prices | 가격 설정 |
| PATCH | /laundry/prices | 가격 수정 |

## 7.7 UI 컴포넌트

- 배치 목록 (날짜/유형 필터)
- 배치 생성 폼 (품목별 수량 입력)
- 월별 정산 테이블
- 가격 설정 폼

## 7.8 완료 조건

- [ ] 수거/수령 배치 CRUD 정상 동작
- [ ] 품목별 수량 입력 및 저장
- [ ] 월별 정산 비용 계산 정확
- [ ] 비정기 세탁일 경고 표시
- [ ] 가격 설정 수정 동작

---

# Phase 8: 채널 매니저 연동 (Channex)

## 8.1 목표

Channex를 통한 OTA 예약 동기화, 가용성/가격 푸시.

## 8.2 의존성

- Phase 4 (예약 기본)
- Phase 5 (예약 고급)

## 8.3 데이터 모델

### hotels 테이블 추가 필드

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `channex_api_key` | String (nullable) | Channex API 키 |
| `channex_property_id` | String (nullable) | Channex Property ID |

### room_mappings 테이블 (Phase 3에서 정의, 확장)

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `channex_room_type_id` | String | Channex 룸타입 ID |

### rate_plan_mappings 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 매핑 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `channex_rate_plan_id` | String | Channex Rate Plan ID |
| `default_rate` | Integer | 기본 가격 |
| `created_at` | Timestamp | 생성 시각 |

### webhook_events 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 이벤트 ID |
| `hotel_id` | String (FK, nullable) | 호텔 ID |
| `event_type` | String | 이벤트 타입 |
| `payload` | JSON | 원본 데이터 |
| `status` | Enum | pending/processed/failed |
| `error_message` | Text (nullable) | 에러 메시지 |
| `booking_id` | Integer (FK, nullable) | 생성된 예약 ID |
| `created_at` | Timestamp | 수신 시각 |
| `processed_at` | Timestamp (nullable) | 처리 시각 |

### bookings 테이블 OTA 관련 필드 (Phase 4 확장)

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `channex_booking_id` | String (nullable) | Channex 예약 ID |
| `ota_source` | String (nullable) | 원본 OTA 이름 |
| `system_id` | String (nullable) | OTA 메시지 고유 ID |
| `ota_reservation_code` | String (nullable) | OTA 원본 예약 코드 |
| `revision_id` | String (nullable) | 예약 변경 추적 ID |
| `ota_unique_id` | String (nullable) | OTA 룸 고유 ID |
| `payment_collect` | Enum (nullable) | property / ota |
| `payment_type` | Enum (nullable) | credit_card / bank_transfer / cash |
| `commission` | Integer (nullable) | OTA 수수료 (원화) |
| `price_details` | JSON (nullable) | 일별 가격 상세 |
| `services` | JSON (nullable) | 부가 서비스 배열 |
| `taxes` | JSON (nullable) | 세금 배열 |
| `guarantee` | JSON (nullable) | 카드 정보 (마스킹) |

## 8.4 지원 채널

| 채널 | 상태 | 비고 |
|------|------|------|
| Airbnb | O 지원 | 1인 기준 가격 |
| Hostelworld | O 지원 | 도미토리는 침대당 가격 |
| Booking.com | X 미연동 | - |

## 8.5 핵심 기능

### 8.5.1 가용성 동기화 (PMS → Channex)

**트리거**:
- 예약 생성/수정/삭제 시 (onBookingChange)
- 수동 동기화 버튼 클릭 시

**계산 로직**:
```ruby
def calculate_availability(room_id, date)
  room = Room.find(room_id)
  total_beds = room.beds.count
  booked_beds = Booking.where(bed_id: room.beds.pluck(:id))
                       .where("check_in_date <= ? AND check_out_date > ?", date, date)
                       .count
  [total_beds - booked_beds, 0].max
end
```

**Full Sync (500일)**:
```
1. 모든 room_mappings 조회
2. 500일 날짜 범위 생성
3. 50일씩 청크로 분할 (타임아웃 방지)
4. 각 청크:
   - 모든 룸타입 × 날짜의 가용성 계산
   - Channex API로 일괄 전송
   - 100ms 대기 후 다음 청크
```

### 8.5.2 가격 동기화 (PMS → Channex)

```
1. 모든 rate_plan_mappings 조회
2. 각 rate plan의 기본 가격으로 500일치 전송
3. Channex API: PUT /rate-plan-restrictions
```

### 8.5.3 웹훅 수신 (Channex → PMS)

**엔드포인트**: POST /webhooks/channex

**이벤트 타입**:
- `booking` + `status: "new"` → 새 예약 생성
- `booking` + `status: "modified"` → 예약 수정
- `booking` + `status: "cancelled"` → 예약 삭제

**처리 플로우 (새 예약)**:
```
1. 웹훅 이벤트 로깅
   - webhook_events 테이블에 원본 데이터 저장

2. 호텔 식별
   - Channex property_id로 호텔 찾기

3. 룸타입 → 로컬 객실 매핑
   - room_mappings 테이블에서 channex_room_type_id로 조회

4. 자동 침대 배정 (allocateBed 알고리즘)
   - 성별에 따른 층 필터링
   - 숙박 기간 기반 침대 선택:
     * 7박 이상 장기: 하단 침대 우선
     * 7박 미만 단기: 상단 침대 우선
   - 가용한 첫 번째 침대 배정 (없으면 null)

5. 필드 매핑 및 예약 생성
   - Channex 필드 → 로컬 필드 변환
   - bookings 테이블 INSERT

6. webhook_events 상태 업데이트
   - status: processed
   - booking_id: 생성된 예약 ID

7. 채널 매니저 동기화
   - 배정된 침대의 룸타입 가용성 재계산
   - Channex에 업데이트 푸시
```

### 8.5.4 자동 침대 배정 알고리즘

```ruby
def allocate_bed(room_mapping, check_in, check_out, gender)
  room = room_mapping.room
  nights = (check_out - check_in).to_i

  # 성별 필터링
  available_beds = room.beds.select do |bed|
    bed.room.gender == gender || bed.room.gender == 'mixed'
  end

  # 날짜 범위에 가용한 침대 필터링
  available_beds = available_beds.select do |bed|
    !Booking.exists?(
      bed_id: bed.id,
      check_in_date: ...check_out,
      check_out_date: check_in...
    )
  end

  return nil if available_beds.empty?

  # 장기/단기 기준 정렬
  if nights >= 7
    # 장기: 하단 침대 우선 (score 높은 순)
    available_beds.sort_by { |b| [-b.score, b.name] }.first
  else
    # 단기: 상단 침대 우선 (score 낮은 순)
    available_beds.sort_by { |b| [b.score, b.name] }.first
  end
end
```

## 8.6 필드 매핑 테이블

| Channex 필드 | 로컬 필드 |
|-------------|----------|
| `id` | `channex_booking_id` |
| `revision_id` | `revision_id` |
| `system_id` | `system_id` |
| `ota_reservation_code` | `ota_reservation_code` |
| `arrival_date` | `check_in_date` |
| `departure_date` | `check_out_date` |
| `arrival_hour` | `arrival_hour` |
| `notes` | `notes` |
| `ota_name` | `ota_source`, `platform` |
| `currency` | `currency` |
| `customer.name` | `guest_name` |
| `customer.surname` | `guest_surname` |
| `customer.mail` | `guest_email` |
| `customer.phone` | `guest_phone` |
| `customer.country` | `guest_country` |
| `rooms[].occupancy.adults` | `occupancy_adults` |
| `rooms[].occupancy.children` | `occupancy_children` |
| `rooms[].days[]` | `price_details` |
| `rooms[].days[].amount` 합계 | `total_price` |
| `ota_commission.amount` | `commission` |

## 8.7 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| POST | /webhooks/channex | 웹훅 수신 |
| GET | /channex/status | 연동 상태 조회 |
| POST | /channex/sync/availability | 가용성 수동 동기화 |
| POST | /channex/sync/rates | 가격 수동 동기화 |
| GET | /channex/mappings | 룸타입 매핑 목록 |
| POST | /channex/mappings | 룸타입 매핑 생성 |
| DELETE | /channex/mappings/:id | 룸타입 매핑 삭제 |
| GET | /webhook_events | 웹훅 이벤트 로그 |

## 8.8 에러 케이스

| 에러 코드 | 상황 | 처리 방법 |
|----------|------|----------|
| `INVALID_PAYLOAD` | 웹훅 데이터 파싱 실패 | 원본 저장 + 수동 처리 대기열 |
| `HOTEL_NOT_FOUND` | property_id 매핑 실패 | 에러 로그 + 관리자 알림 |
| `ROOM_TYPE_NOT_MAPPED` | 룸타입 매핑 없음 | 예약 생성 (bed_id=null) |
| `API_TIMEOUT` | Channex API 타임아웃 | 재시도 (최대 3회) |
| `RATE_LIMIT` | API 호출 한도 초과 | 지수 백오프 대기 |

## 8.9 UI 컴포넌트

- Channex 연동 설정 페이지
- 룸타입 매핑 관리
- Rate Plan 매핑 관리
- 수동 동기화 버튼
- 웹훅 이벤트 로그 뷰

## 8.10 완료 조건

- [ ] Channex 웹훅 수신 및 예약 자동 생성
- [ ] 자동 침대 배정 알고리즘 동작
- [ ] 예약 변경 시 가용성 자동 동기화
- [ ] Full Sync (500일) 동작
- [ ] 웹훅 이벤트 로깅 및 에러 처리

---

# Phase 9: 커뮤니케이션 모듈 (Tiger Purr)

## 9.1 목표

AI 기반 게스트/직원 커뮤니케이션 자동화.

## 9.2 의존성

- Phase 4 (예약 기본)
- Phase 5 (예약 고급)

## 9.3 핵심 차별점: 컨설팅 루프

HITL 진입 시 호스트가 직접 답변을 작성하지 않고, **AI와 함께 답변을 설계**

- 호스트는 **문장을 쓰지 않고 의사결정만** 한다
- AI가 컨텍스트를 모두 파악하고 있으므로 최소한의 입력으로 방향만 제시
- 이 과정에서 호스트 스타일이 자연스럽게 학습됨

## 9.4 데이터 모델

### conversations 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 대화 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `booking_id` | Integer (FK, nullable) | 연결된 예약 |
| `guest_identifier` | String | 게스트 식별자 (이메일/전화) |
| `channel` | Enum | channex/whatsapp/kakao |
| `status` | Enum | active/archived |
| `created_at` | Timestamp | 생성 시각 |

### messages 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 메시지 ID |
| `conversation_id` | Integer (FK) | 대화 FK |
| `role` | Enum | guest/host/system |
| `content` | Text | 메시지 내용 |
| `sent_at` | Timestamp | 발송 시각 |
| `is_auto_reply` | Boolean | 자동 응답 여부 |

### qa_examples 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | QA ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `category` | String | 카테고리 (checkin/facility/nearby 등) |
| `question` | Text | 질문 |
| `answer` | Text | 답변 |
| `directions` | JSON (nullable) | 호스트 지시 이력 |
| `source` | Enum | approved/edited/auto |
| `created_at` | Timestamp | 생성 시각 |

### hostel_info 테이블

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer (PK) | 정보 ID |
| `hotel_id` | String (FK) | 호텔 ID |
| `info_type` | String | 정보 타입 (basic/nearby/policy/style) |
| `content` | JSON | 정보 내용 |
| `updated_at` | Timestamp | 수정 시각 |

## 9.5 자동화 레벨 (L0~L3)

| 레벨 | 설명 | 조건 |
|------|------|------|
| **L0** | 모든 메시지 호스트 확인 | 초기 상태 |
| **L1** | 단순 팩트만 자동 | 체크인 시간 등 |
| **L2** | 유사 QA 자동 응답 | 3개 이상 예시 축적 |
| **L3** | 대부분 자동, 예외만 HITL | 충분한 데이터 축적 |

## 9.6 AI-호스트 컨설팅 루프

```
[HITL 진입]
    ↓
AI: 상황 브리핑
    - 게스트/직원 메시지 요약
    - 관련 예약/청소 정보
    - 이전 대화 컨텍스트
    - 고려해야 할 포인트
    ↓
AI: 답변 초안 또는 옵션 제시
    - "A안: ~~ / B안: ~~"
    ↓
호스트: 방향 지시
    - "A로 가자"
    - "톤 더 부드럽게"
    - "이것도 추가해"
    ↓
AI: 수정안 제시
    ↓
[반복 가능]
    ↓
호스트: 승인
    ↓
게스트/직원에게 발송 + QA 저장
```

**호스트 입력 예시**:

| 상황 | 호스트 입력 | AI 해석 |
|------|------------|---------|
| 답변 선택 | "1번" | A안 채택 |
| 톤 조절 | "더 친근하게" | 이모지 추가 |
| 내용 수정 | "환불은 안 됨" | 해당 내용 반영 |
| 추가 요청 | "맛집도 알려줘" | 맛집 추천 추가 |
| 즉시 승인 | "ㅇㅋ" / "ok" | 현재 초안 발송 |

## 9.7 핵심 기능

### 9.7.1 메시지 수신 처리

```ruby
class MessageProcessor
  def self.handle(message, context)
    similar_qas = QaExample.similar_to(message.content)

    if similar_qas.count >= 3
      # 자동 응답
      response = AiClient.generate_auto_response(context, similar_qas)
      { type: :auto, response: response }
    else
      # HITL 진입
      session = ConsultingSession.new(context)
      { type: :hitl, session: session }
    end
  end
end
```

### 9.7.2 컨설팅 세션

```ruby
class ConsultingSession
  STATUSES = %i[briefing suggesting directing approved cancelled]

  def brief
    # AI가 상황 브리핑 생성
  end

  def suggest
    # AI가 답변 초안 2개 생성
  end

  def direct(input)
    # 호스트 지시 반영하여 수정안 생성
  end

  def approve
    # 발송 + QA 저장
  end
end
```

### 9.7.3 선제적 메시지 (Proactive)

| 트리거 | 메시지 |
|--------|--------|
| 예약 확정 | 웰컴 메시지 + 기본 안내 |
| 체크인 전날 | 위치, 체크인 방법, 연락처 |
| 체크인 당일 아침 | 도착 예정 시간 확인 |
| 체크아웃 당일 | 리마인더 + 짐 보관 안내 |
| 체크아웃 후 | 감사 인사 + 리뷰 요청 |

### 9.7.4 에스컬레이션

| 레벨 | 상황 | 액션 |
|------|------|------|
| 주의 | 불만 표현 | 호스트 알림 (대기) |
| 긴급 | 긴급 키워드 | 즉시 알림 + 자동 응답 중단 |
| 위기 | 안전 관련 | 호스트 전화 + 비상 연락처 안내 |

## 9.8 프롬프트 조립 구조

```
┌─────────────────────────────────────────────────────┐
│ [1] System Prompt (역할 정의)                        │
│     "너는 호스텔 응대 AI야. 친근한 톤으로 응대해."   │
├─────────────────────────────────────────────────────┤
│ [2] Hostel Info (호스텔 팩트 정보)                   │
│     - 주소, 체크인/아웃 시간, 와이파이 등           │
├─────────────────────────────────────────────────────┤
│ [3] Few-shot Examples (스타일 학습용)               │
│     Q: 체크인 몇시에요?                             │
│     A: 안녕하세요~ 체크인은 3시부터예요!            │
├─────────────────────────────────────────────────────┤
│ [4] Current Context (현재 대화 상황)                │
│     - 게스트 정보, 예약 정보, 이전 대화             │
├─────────────────────────────────────────────────────┤
│ [5] Request (요청)                                  │
│     위 스타일로 답변 초안 2개 만들어줘              │
└─────────────────────────────────────────────────────┘
```

## 9.9 Phase별 로드맵 (Tiger Purr)

### Phase 9-1: CLI MVP
- ConsultingSession 클래스 구현
- OpenAI/Claude API 연동
- CLI 채팅 시뮬레이터
- 파일 기반 QA 저장

### Phase 9-2: 자동화 판단
- MessageProcessor 구현
- 자동화 레벨 (L0~L3) 판단 로직
- Few-shot 선별 로직

### Phase 9-3: 웹 UI
- 모바일 친화적 웹앱
- 실시간 푸시 알림
- 컨설팅 루프 UI
- QA 관리

### Phase 9-4: Channex 연동
- Channex Message API 연동
- 메시지 발송 기능

## 9.10 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /conversations | 대화 목록 |
| GET | /conversations/:id | 대화 상세 |
| POST | /conversations/:id/messages | 메시지 발송 |
| GET | /conversations/:id/consulting | 컨설팅 세션 조회 |
| POST | /conversations/:id/consulting/direct | 호스트 지시 |
| POST | /conversations/:id/consulting/approve | 승인 |
| GET | /qa_examples | QA 목록 |
| POST | /qa_examples | QA 추가 |
| PATCH | /qa_examples/:id | QA 수정 |
| DELETE | /qa_examples/:id | QA 삭제 |
| GET | /hostel_info | 호스텔 정보 조회 |
| PATCH | /hostel_info | 호스텔 정보 수정 |

## 9.11 UI 컴포넌트

- 대화 목록 (대기중/자동처리 구분)
- 컨설팅 루프 UI (브리핑/초안/지시/승인)
- QA 관리 페이지
- 호스텔 정보 설정
- 자동화 레벨 설정

## 9.12 LLM 비용 전략

| 모델 | 월 예상 비용 | 비고 |
|------|-------------|------|
| Claude Haiku | ~$7.5 (1만원) | 멀티턴 자연스러움 |
| Claude Sonnet | ~$30 (4만원) | 품질 최상 |
| GPT-4o mini | ~$1.5 (2천원) | 최저가, 품질 충분 |

## 9.13 완료 조건

- [ ] 컨설팅 루프 전체 플로우 동작
- [ ] 유사 QA 3개 이상 시 자동 응답 동작
- [ ] Few-shot 기반 스타일 학습
- [ ] 선제적 메시지 스케줄링
- [ ] 에스컬레이션 알림 동작

---

# Phase 10: 대시보드 & 통합 (Dashboard & Integration)

## 10.1 목표

전체 기능 통합, 대시보드 완성, 리포트 기능.

## 10.2 의존성

- Phase 1~9 전체

## 10.3 대시보드 구성

**4개 탭**:
1. **Calendar** - 예약 캘린더 (30일 그리드)
2. **Bed Assignment** - 청소 상태 + 침대 배정 현황
3. **List View** - 예약 목록 (테이블)
4. **Events** - Channex 웹훅 실시간 피드

## 10.4 캘린더 탭

**표시 정보**:
- 층별/침대별 예약 현황
- 예약 바 (플랫폼별 색상)
- 가용성 행 (층별 남은 침대 수)
- 병합된 예약 시각화

**통계 카드**:
- 월간 예약율 (%)
- 80% 목표 달성 진행률
- 남은 예약 가능 침대-박수

## 10.5 침대 배정 탭

**표시 정보**:
- 각 침대의 물리 상태 (색상 코드)
- 예약 상태 (체크인/아웃 게스트)
- 청소 작업 타입
- 스태프 액션 버튼

## 10.6 목록 뷰 탭

**테이블 컬럼**:
- 게스트명
- 체크인/아웃 날짜
- 침대번호
- 플랫폼
- 총 가격
- 상태 (체크인 예정/투숙중/체크아웃 완료)

**필터/정렬**:
- 날짜 범위 필터
- 플랫폼 필터
- 상태 필터

## 10.7 이벤트 피드 탭

**표시 정보**:
- 최근 Channex 웹훅 이벤트
- 이벤트 타입 (새 예약/수정/취소)
- 처리 결과 (성공/실패)
- 타임스탬프

## 10.8 리포트 기능

### 10.8.1 예약 리포트

- 기간별 예약 통계
- 플랫폼별 예약 비율
- 평균 숙박 일수
- 평균 단가

### 10.8.2 수익 리포트

- 월별 매출 추이
- 플랫폼별 매출
- OTA 수수료 합계
- 순매출

### 10.8.3 점유율 리포트

- 일별/월별 점유율
- 층별 점유율
- 목표 대비 달성률

### 10.8.4 청소 리포트

- 일별 청소 작업 수
- 스태프별 작업량
- 평균 청소 완료 시간

### 10.8.5 세탁 리포트

- 월별 세탁 비용
- 품목별 사용량
- 전월 대비 증감

## 10.9 API 엔드포인트

| Method | Path | 설명 |
|--------|------|------|
| GET | /dashboard | 대시보드 메인 |
| GET | /dashboard/calendar | 캘린더 데이터 |
| GET | /dashboard/bed_assignment | 침대 배정 데이터 |
| GET | /dashboard/list | 예약 목록 데이터 |
| GET | /dashboard/events | 이벤트 피드 |
| GET | /reports/bookings | 예약 리포트 |
| GET | /reports/revenue | 수익 리포트 |
| GET | /reports/occupancy | 점유율 리포트 |
| GET | /reports/cleaning | 청소 리포트 |
| GET | /reports/laundry | 세탁 리포트 |

## 10.10 UI 컴포넌트

- 대시보드 탭 네비게이션
- 통계 카드 컴포넌트
- 캘린더 그리드 (with 예약 바)
- 침대 배정 그리드
- 예약 목록 테이블
- 이벤트 피드 리스트
- 리포트 차트 (차트 라이브러리 사용)
- 기간 선택기

## 10.11 성공 지표

### PMS 지표
- 예약 처리 정확도 > 99%
- 채널 동기화 지연 < 5분
- 시스템 가용성 > 99.5%

### 커뮤니케이션 모듈 지표
- 컨설팅 루프 완료까지 평균 3회 이하 왕복
- 메시지 응답 시간 < 30분 (운영 시간 내)
- 자동 응답률 > 60% (L3 도달 시)

## 10.12 완료 조건

- [ ] 대시보드 4개 탭 모두 동작
- [ ] 통계 카드 실시간 업데이트
- [ ] 리포트 5종 생성 가능
- [ ] 모든 Phase 기능 통합 테스트 통과
- [ ] 모바일 반응형 UI

---

# 부록

## A. 날짜/시간 처리 규칙

| 구분 | 형식 | 타임존 | 예시 |
|------|------|--------|------|
| 비즈니스 날짜 | YYYY-MM-DD | KST (Asia/Seoul) | "2026-01-22" |
| 시스템 타임스탬프 | Unix Timestamp | UTC | 1737507600 |

```ruby
# config/application.rb
config.time_zone = 'Seoul'
config.active_record.default_timezone = :utc
```

## B. 전체 ERD 요약

```
users (Phase 1)
  └── hotel_members (Phase 2)
        └── hotels (Phase 2)
              ├── rooms (Phase 3)
              │     └── beds (Phase 3)
              │           ├── bookings (Phase 4, 5, 8)
              │           ├── bed_states (Phase 6)
              │           └── cleaning_tasks (Phase 6)
              ├── room_mappings (Phase 3, 8)
              ├── rate_plan_mappings (Phase 8)
              ├── webhook_events (Phase 8)
              ├── booking_merge_groups (Phase 5)
              ├── laundry_batches (Phase 7)
              │     └── laundry_batch_items (Phase 7)
              ├── laundry_prices (Phase 7)
              ├── conversations (Phase 9)
              │     └── messages (Phase 9)
              ├── qa_examples (Phase 9)
              └── hostel_info (Phase 9)
```

## C. 리스크 및 대응

| 리스크 | 영향 | 대응 |
|--------|------|------|
| GPT API 응답 지연 | 게스트 대기 시간 증가 | 타임아웃 설정 + 폴백 |
| Channex API 변경 | 연동 장애 | 어댑터 패턴으로 분리 |
| 자동 응답 품질 저하 | 게스트 불만 | L0부터 시작, 점진적 상승 |

---

*끝*
