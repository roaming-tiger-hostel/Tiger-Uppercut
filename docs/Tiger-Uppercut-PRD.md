# Tiger Uppercut - Hostel PMS (Property Management System)

**호스텔/게스트하우스 통합 운영 관리 시스템**

예약 관리, 침대 배정, 청소 관리, 세탁 추적, OTA 채널 연동, 그리고 AI 기반 커뮤니케이션 자동화를 통합 제공합니다.

---

## 목차

1. [시스템 개요](#1-시스템-개요)
2. [예약 관리 (Bookings)](#2-예약-관리-bookings)
3. [청소/하우스키핑 관리 (Cleaning)](#3-청소하우스키핑-관리-cleaning)
4. [세탁 관리 (Laundry)](#4-세탁-관리-laundry)
5. [객실/침대 관리 (Rooms & Beds)](#5-객실침대-관리-rooms--beds)
6. [호텔 & 사용자 관리](#6-호텔--사용자-관리)
7. [채널 매니저 연동 (Channex)](#7-채널-매니저-연동-channex)
8. [커뮤니케이션 모듈 (Tiger Purr)](#8-커뮤니케이션-모듈-tiger-purr)
9. [대시보드 & 리포트](#9-대시보드--리포트)
10. [부록](#10-부록)

---

## 1. 시스템 개요

### 1.1 시스템 목적

호스텔/게스트하우스의 일일 운영을 관리하는 PMS(Property Management System)로, 예약 관리, 침대 배정, 청소 관리, 세탁 추적, OTA 채널 연동을 통합 제공합니다.

### 1.2 핵심 도메인

| 도메인 | 설명 |
|--------|------|
| **예약 관리** | OTA/직접 예약 수신, 침대 배정, 예약 변경/취소, 병합/분할 |
| **청소 관리** | 침대별 물리 상태 추적, 청소 작업 할당, 스태프 작업 플로우 |
| **세탁 관리** | 세탁물 수거/수령 배치 관리, 월별 정산 |
| **객실 관리** | 객실/침대 구조, OTA 채널 룸타입 매핑 |
| **채널 연동** | Channex를 통한 OTA 예약 동기화, 가용성/가격 푸시 |
| **커뮤니케이션** | AI 기반 게스트/직원 소통 자동화 (Tiger Purr) |

### 1.3 기술 스택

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

### 1.4 멀티테넌트 구조

- 모든 데이터는 `hotel_id`로 격리
- 사용자는 여러 호텔에 소속 가능 (역할별 권한 상이)

---

## 2. 예약 관리 (Bookings)

### 2.1 예약 데이터 모델

#### 핵심 필드

**기본 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 예약 고유 ID (Auto Increment) |
| `hotelId` | String | 소속 호텔 ID |
| `bedId` | Integer (nullable) | 배정된 침대 ID (미배정 시 null) |
| `checkInDate` | String (YYYY-MM-DD) | 체크인 날짜 |
| `checkOutDate` | String (YYYY-MM-DD) | 체크아웃 날짜 |
| `arrivalHour` | String (nullable) | 도착 예정 시간 (HH:MM) |
| `gender` | Enum | "male" / "female" / "mixed" |
| `platform` | String | 예약 플랫폼 ("airbnb", "hostelworld", "booking", "direct") |
| `notes` | Text (nullable) | 게스트 특별 요청사항 |

**게스트 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `guestName` | String | 게스트 이름 |
| `guestSurname` | String (nullable) | 게스트 성 |
| `guestEmail` | String (nullable) | 이메일 주소 |
| `guestPhone` | String (nullable) | 연락처 |
| `guestAddress` | String (nullable) | 주소 |
| `guestCity` | String (nullable) | 도시 |
| `guestZip` | String (nullable) | 우편번호 |
| `guestCountry` | String (nullable) | 국가 코드 (ISO 3166-1 alpha-2) |
| `guestLanguage` | String (nullable) | 선호 언어 |
| `companyName` | String (nullable) | 회사명 |
| `companyNumber` | String (nullable) | 사업자번호 |

**인원 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `occupancyAdults` | Integer | 성인 인원 |
| `occupancyChildren` | Integer | 아동 인원 (기본: 0) |
| `occupancyInfants` | Integer | 유아 인원 (기본: 0) |
| `childAges` | JSON (nullable) | 아동 나이 배열 `[5, 8, 12]` |
| `guests` | JSON (nullable) | 동반 게스트 목록 `[{name, surname}]` |

**가격 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `totalPrice` | Integer | 총 가격 (원화) |
| `currency` | String | 통화 코드 (기본: "KRW") |
| `commission` | Integer (nullable) | OTA 수수료 (원화) |
| `priceDetails` | JSON | 일별 가격 상세 `[{date, amount}]` |

**결제 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `paymentCollect` | Enum (nullable) | "property" / "ota" |
| `paymentType` | Enum (nullable) | "credit_card" / "bank_transfer" / "cash" |
| `guarantee` | JSON (nullable) | 카드 정보 `{card_number, card_type, cardholder_name, expiration_date}` |

**서비스/부가상품**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `services` | JSON (nullable) | 부가 서비스 배열 `[{name, nights, persons, price_mode, total_price, type}]` |

**세금 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `taxes` | JSON (nullable) | 세금 배열 `[{name, total_price, type, is_inclusive}]` |

**OTA 참조 정보**

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `channexBookingId` | String (nullable) | Channex 예약 ID (OTA 예약 시) |
| `otaSource` | String (nullable) | 원본 OTA 이름 |
| `systemId` | String (nullable) | OTA 메시지 고유 ID |
| `otaReservationCode` | String (nullable) | OTA 원본 예약 코드 |
| `revisionId` | String (nullable) | 예약 변경 추적 ID |
| `otaUniqueId` | String (nullable) | OTA 룸 고유 ID |

### 2.2 예약 생성

#### 2.2.1 직접 예약 (Manual Booking)

**사전 조건**: 관리자/스태프가 로그인된 상태

**입력 필드**:
1. 게스트 이름 (필수)
2. 체크인 날짜 (필수)
3. 체크아웃 날짜 (필수, 체크인 이후)
4. 성별 (필수) - 침대 필터링에 사용
5. 플랫폼 (필수) - "direct" 기본값
6. 침대 선택 (필수)
7. 총 가격 (선택)
8. 인원수 (선택)

**처리 플로우**:
```
1. 유효성 검증
   - checkOutDate > checkInDate 확인
   - 성별 필수 확인
   - 플랫폼 필수 확인
   - 침대 ID 필수 확인

2. 침대 가용성 확인
   - 선택한 침대가 해당 날짜 범위에 다른 예약과 겹치는지 확인
   - 오버랩 조건: (기존예약.checkIn < 신규.checkOut) AND (기존예약.checkOut > 신규.checkIn)

3. 오버랩 발생 시
   - 기존 예약 정보 표시 (게스트명, 날짜)
   - 침대 교환(Swap) 제안 또는 다른 침대 선택 요청

4. 예약 생성
   - DB에 예약 레코드 INSERT
   - 침대 상태(bed_states)는 변경하지 않음

5. 채널 매니저 동기화 (비동기)
   - 해당 침대가 속한 룸타입의 가용성 재계산
   - Channex에 가용성 업데이트 푸시
```

#### 2.2.2 OTA 예약 (Webhook)

**트리거**: Channex 웹훅 수신 (`event: "booking"`, `status: "new"`)

**수신 데이터**:
```json
{
  "id": "booking-uuid",
  "revision_id": "revision-uuid",
  "system_id": "ota-message-uuid",
  "ota_reservation_code": "OTA123456",
  "arrival_date": "2026-01-25",
  "departure_date": "2026-01-28",
  "arrival_hour": "15:00",
  "notes": "Early check-in if possible",
  "ota_name": "Airbnb",
  "status": "new",
  "currency": "KRW",
  "payment_collect": "ota",
  "payment_type": "credit_card",
  "ota_commission": {
    "amount": "15000",
    "currency": "KRW"
  },
  "customer": {
    "name": "John",
    "surname": "Doe",
    "mail": "john.doe@email.com",
    "phone": "+821012345678",
    "address": "123 Main St",
    "city": "Seoul",
    "zip": "04515",
    "country": "KR",
    "language": "en",
    "company": {
      "name": null,
      "number": null
    }
  },
  "guests": [
    { "name": "Jane", "surname": "Doe" }
  ],
  "guarantee": {
    "card_number": "************1234",
    "card_type": "visa",
    "cardholder_name": "JOHN DOE",
    "expiration_date": "12/2028"
  },
  "rooms": [{
    "room_type_id": "room-type-uuid",
    "ota_unique_id": "ota-room-uuid",
    "occupancy": {
      "adults": 2,
      "children": 1,
      "infants": 0
    },
    "children_ages": [8],
    "days": [
      { "date": "2026-01-25", "amount": "50000" },
      { "date": "2026-01-26", "amount": "50000" },
      { "date": "2026-01-27", "amount": "55000" }
    ],
    "services": [
      {
        "name": "Breakfast",
        "nights": 3,
        "persons": 2,
        "price_mode": "per_person_per_night",
        "total_price": "30000",
        "type": "meal"
      }
    ],
    "taxes": [
      {
        "name": "VAT",
        "total_price": "15500",
        "type": "vat",
        "is_inclusive": true
      }
    ]
  }]
}
```

**처리 플로우**:
```
1. 웹훅 이벤트 로깅
   - webhook_events 테이블에 원본 데이터 저장

2. 호텔 식별
   - Channex property_id로 호텔 찾기

3. 룸타입 → 로컬 객실 매핑
   - room_mappings 테이블에서 channex_room_type_id로 조회

4. 자동 침대 배정 (allocateBed 알고리즘)
   - 성별에 따른 층 필터링 (남성층/여성층)
   - 숙박 기간 기반 침대 선택:
     * 7박 이상 장기: 하단 침대 우선 (B, D, F, H 등)
     * 7박 미만 단기: 상단 침대 우선 (A, C, E, G 등)
   - 가용한 첫 번째 침대 배정

5. 게스트 정보 매핑
   - customer → guestName, guestSurname, guestEmail, guestPhone 등
   - customer.company → companyName, companyNumber
   - guests[] → guests JSON 필드

6. 인원 정보 매핑
   - occupancy.adults → occupancyAdults
   - occupancy.children → occupancyChildren
   - occupancy.infants → occupancyInfants
   - children_ages → childAges

7. 가격 정보 추출
   - rooms[].days[] → priceDetails 배열로 변환
   - totalPrice 계산 (days 합계)
   - commission 계산 (ota_commission.amount)

8. 결제/서비스/세금 정보 매핑
   - payment_collect, payment_type, guarantee 매핑
   - services[] → services JSON 필드
   - taxes[] → taxes JSON 필드

9. OTA 참조 정보 매핑
   - id → channexBookingId
   - revision_id → revisionId
   - system_id → systemId
   - ota_reservation_code → otaReservationCode
   - rooms[].ota_unique_id → otaUniqueId

10. 예약 생성
    - 모든 매핑된 필드 포함하여 저장

11. 채널 매니저 동기화
    - 배정된 침대의 룸타입 가용성 재계산
    - Channex에 업데이트 푸시
```

### 2.3 예약 수정

**수정 가능 필드**: 게스트명, 날짜, 성별, 플랫폼, 침대, 가격, 인원수

**처리 플로우**:
```
1. 기존 예약 조회

2. 침대 변경 시
   - 새 침대의 가용성 확인
   - 오버랩 시 교환(Swap) 제안

3. 날짜 변경 시
   - 현재 침대의 새 날짜 범위 가용성 확인
   - 불가 시 새 침대 배정 필요

4. 예약 업데이트
   - 침대 상태(bed_states)는 변경하지 않음

5. 채널 동기화
   - 기존 침대와 새 침대 모두 가용성 재계산
```

### 2.4 예약 삭제

**처리 플로우**:
```
1. 예약 조회
2. 예약 삭제
   - 침대 상태는 변경하지 않음
3. 채널 동기화
   - 해당 침대의 가용성 증가 반영
```

### 2.5 침대 교환 (Bed Swap)

**시나리오**: 예약 A의 침대를 예약 B의 침대로 옮기고 싶을 때 (날짜가 겹침)

**입력**:
- sourceBookingId: 옮길 예약
- targetBookingIds: 교환 대상 예약들 (복수 가능)

**처리 플로우**:
```
1. 소스 예약과 타겟 예약들 조회
2. 침대 교환 실행
   - 소스 예약 → 타겟 예약의 침대로
   - 타겟 예약들 → 소스 예약의 침대로
3. 침대 상태는 변경하지 않음 (행정적 작업)
4. 채널 동기화
```

### 2.6 예약 병합 (Merge Bookings)

**목적**: 같은 게스트가 연속으로 예약한 경우, 중간 청소를 생략하기 위해 하나로 묶음

**병합 조건**:
- 같은 침대 (`bedId` 동일)
- 연속된 날짜 (A.checkOutDate === B.checkInDate)
- 이미 병합되지 않은 예약들

**데이터 모델**:
```
booking_merge_groups:
  - id: 병합 그룹 ID
  - hotelId: 호텔 ID
  - createdAt: 생성 시각
  - createdBy: 생성자
  - reason: "same_guest" | "extend_stay"

booking_merge_links:
  - mergeGroupId: 병합 그룹 FK
  - bookingId: 예약 FK
  - position: 순서 (체크인 날짜 순)
```

**처리 플로우**:
```
1. 병합 가능성 검증
   - 최소 2개 예약 필요
   - 같은 bedId 확인
   - 날짜 연속성 확인 (정렬 후 각각 checkOut === 다음 checkIn)
   - 이미 병합된 예약 포함 여부 확인

2. 병합 그룹 생성
   - booking_merge_groups에 INSERT

3. 병합 링크 생성
   - 체크인 날짜순 정렬
   - 각 예약에 position 부여 (0, 1, 2...)
   - booking_merge_links에 INSERT

4. 효과
   - 캘린더에서 하나의 연속 예약 바로 표시
   - 중간 경계일(split)에 청소 스킵
```

**UI 표시**:
- 캘린더에서 병합된 예약은 하나의 연속 바로 렌더링
- 내부 경계선은 보라색 구분선으로 표시
- 첫 번째 예약만 렌더링, 나머지는 숨김

### 2.7 예약 병합 해제 (Unmerge)

**처리 플로우**:
```
1. 병합 그룹 ID로 링크들 조회
2. booking_merge_links 삭제
3. booking_merge_groups 삭제
4. 원본 예약 데이터는 그대로 유지
```

**트리거 조건**:
- 병합된 예약의 날짜 변경 시 자동 확인 다이얼로그
- 수동 해제 요청

### 2.8 예약 분할 (Split Booking)

**목적**: 장기 예약을 중간에 나누어 침대 이동 가능하게 함

**분할 조건**:
- 최소 2박 이상의 예약
- 분할 날짜: checkInDate < splitDate < checkOutDate

**처리 플로우**:
```
1. 분할 가능 날짜 계산
   - checkIn 다음날 ~ checkOut 전날

2. 분할 날짜 선택 (UI에서)

3. 가격 분할
   - priceDetails 있으면: 날짜별로 정확히 분배
   - 없으면: 박수 비율로 분배

4. 커미션 분할
   - 박수 비율로 분배

5. 원본 예약 수정
   - checkOutDate = splitDate
   - totalPrice, commission, priceDetails 업데이트

6. 새 예약 생성
   - checkInDate = splitDate
   - checkOutDate = 원본 checkOutDate
   - 나머지 필드 복사
   - channexBookingId 있으면 "-split-1" suffix 추가

7. 채널 동기화
```

### 2.9 캘린더 뷰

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
- 월간 예약율 통계 카드
- 총 예약율 (%)
- 80% 목표 달성 진행률
- 남은 예약 가능 침대-박수

**미배정 예약 큐**:
- bedId가 null인 예약들
- 유효하지 않은 예약들 (날짜 오류 등)
- 클릭하여 상세 보기 및 침대 배정

### 2.10 침대 그리드 선택기

**용도**: 예약 생성/수정 시 침대 선택 UI

**표시**:
- 4x4 그리드 레이아웃 (성별별 필터링)
- 색상 코드:
  - 초록색: 선택 가능
  - 회색: 점유됨 (hover 시 "Swap?" 표시)
  - 파란색: 현재 선택

**로직**:
- 성별에 따라 남성층/여성층만 표시
- 선택한 날짜 범위와 겹치는 예약 확인
- 이미 점유된 침대 선택 시 교환 제안

### 2.11 자동 침대 최적화 (Auto Bed Optimization)

**목적**: 신규 예약 시 자동으로 침대를 최적 배치하고, 기존 예약들을 재배치하여 공간 효율성과 게스트 만족도 극대화

#### 2.11.1 최적화 원칙

**기본 매칭 원칙**:
```
높은 guest_value → 높은 bed_score 침대
낮은 guest_value → 낮은 bed_score 침대

목표: Σ(guest_value × bed_score) 최대화
```

**게스트 가치 (guest_value) 산정 기준**:

| 요소 | 가중치 | 설명 |
|------|--------|------|
| 총 결제액 | 높음 | `totalPrice` 기준 |
| 숙박 일수 | 중간 | 장기 투숙객 우대 |
| 직접 예약 | 중간 | OTA 수수료 없는 예약 우대 |
| 리피터 여부 | 낮음 | 재방문 게스트 우대 |

**guest_value 계산 예시**:
```
guest_value = (totalPrice / nights)
            + (직접예약 ? 10000 : 0)
            + (리피터 ? 5000 : 0)
```

#### 2.11.2 자동 Swap 로직 (Tetris 방식)

**시나리오**: 가용 침대는 있지만 산개되어 있을 때

```
현재 상태 (1월 20~25일):
침대A: [Guest1: 20~22][---비어있음---][Guest3: 24~25]
침대B: [---비어있음---][Guest2: 22~24][---비어있음---]
침대C: [-------비어있음-------]

→ 신규 예약 (20~25일 전체) 들어옴
→ Guest2를 침대A의 22~24 빈 자리로 이동
→ 침대B 전체 확보 가능!
```

**처리 플로우**:
```
1. 단순 배치 시도
   - 연속으로 비어있는 침대 탐색
   - 있으면 바로 배정 → 종료

2. 최적화 모드 진입 (단순 배치 실패 시)
   a. 영향 범위 내 모든 예약 수집
      - 같은 성별, 같은 룸타입
      - 신규 예약 날짜와 겹치는 예약들

   b. 이동 가능 여부 판단 (movable 체크)
      - 당일 체크인 + 14시 이후 → 이동 불가
      - notification_sent = true → 이동 불가

   c. Swap 시뮬레이션
      - 실제 DB 변경 없이 가상 배치 테스트
      - 최소 이동으로 연속 공간 확보 가능한 조합 탐색

   d. 최적 조합 발견 시
      - 트랜잭션으로 모든 Swap + 신규 예약 생성
      - 실패 시 전체 롤백

3. 채널 동기화
   - 영향받은 모든 침대의 가용성 재계산
```

#### 2.11.3 우선순위 기반 재배치 (Priority Reallocation)

**시나리오**: 신규 예약이 기존 예약보다 높은 guest_value를 가질 때

```
현재 상태 (1월 20~22일):
┌─────────┬────────┬─────────────────────┐
│ 침대    │ 점수   │ 현재 배정           │
├─────────┼────────┼─────────────────────┤
│ A (창가)│ 100    │ Guest1 (₩50,000)    │
│ B       │ 60     │ Guest2 (₩80,000)    │
│ C       │ 40     │ 비어있음            │
└─────────┴────────┴─────────────────────┘

→ 신규 예약: Guest3 (₩120,000) 들어옴

재배치 결과:
┌─────────┬────────┬─────────────────────┐
│ A (창가)│ 100    │ Guest3 (₩120,000) ← NEW │
│ B       │ 60     │ Guest2 (₩80,000)    │
│ C       │ 40     │ Guest1 (₩50,000) ← 이동 │
└─────────┴────────┴─────────────────────┘
```

**처리 플로우**:
```
1. 신규 예약의 guest_value 계산

2. 영향 범위 내 예약들 수집
   - 겹치는 날짜의 모든 예약
   - 파생 영향까지 포함 (연쇄 재배치 대상)

3. 전체 최적 배치 계산
   - 모든 예약(기존 + 신규)을 guest_value 내림차순 정렬
   - 가용 침대를 bed_score 내림차순 정렬
   - 순서대로 매칭 (Greedy Algorithm)

4. 연속성 검증
   - 한 게스트가 체류 기간 중 침대 변경 없어야 함
   - 위반 시 연속성 제약 추가하여 재계산

5. 변경 사항 적용
   - 트랜잭션으로 모든 침대 배정 업데이트
```

#### 2.11.4 연쇄 재배치 (Cascade Reallocation)

**시나리오**: 재배치가 다른 날짜의 예약에 영향을 미칠 때

```
문제: Guest1이 1/20~25 예약인데, 1/23~25에는 침대C에 Guest4가 있음

1/20~22: Guest3(A), Guest2(B), Guest1(C) ← 여기서 Guest1을 C로 이동
1/23~25: Guest3(A), ???(B), Guest4(C)   ← Guest1이 C에 못 감

해결: 전체 기간을 시간 슬롯으로 분할 후 통합 최적화

슬롯1 (1/20~22): Guest3→A, Guest2→B, Guest1→C
슬롯2 (1/23~25): Guest3→A, Guest1→B, Guest4→C ← Guest1이 B로 이동
```

**구현 방식**:
```
1. 시간 슬롯 분할
   - 모든 체크인/체크아웃 날짜를 경계로 슬롯 생성

2. 슬롯별 최적 배치 계산
   - 각 슬롯에서 독립적으로 최적화

3. 연속성 제약 검증
   - 동일 게스트가 슬롯 간 침대 변경 있는지 확인

4. 제약 위반 시 조정
   - 연속성 우선: 해당 게스트는 모든 슬롯에서 같은 침대 강제
   - 재최적화 수행
```

#### 2.11.5 당일 예약 제약

**핵심 원칙**: 안내 메시지 발송 후에는 침대 이동 금지

```ruby
CUTOFF_HOUR = 14  # 안내 메시지 발송 시간

def movable?(reservation)
  # 당일 체크인이 아니면 이동 가능
  return true unless reservation.check_in_date == Date.today

  # 당일인데 14시 이전이면 이동 가능
  return true if Time.current.hour < CUTOFF_HOUR

  # 14시 이후지만 아직 안내 안 나갔으면 이동 가능
  return !reservation.notification_sent?
end
```

**데이터 모델 추가**:
```
bookings 테이블에 추가:
| 필드명 | 타입 | 설명 |
|--------|------|------|
| `notificationSentAt` | Timestamp | 안내 메시지 발송 시각 |
```

#### 2.11.6 최적화 실행 시점

| 트리거 | 최적화 범위 | 모드 |
|--------|-------------|------|
| 신규 예약 (API/Manual) | 영향 범위만 | 실시간 |
| 예약 변경 | 영향 범위만 | 실시간 |
| 예약 취소 | 영향 범위만 | 실시간 |
| 매일 새벽 (Cron) | 향후 7일 전체 | 배치 |

**배치 최적화 (Daily Optimization)**:
```
1. 매일 새벽 3시 실행
2. 향후 7일간의 모든 예약 대상
3. 전역 최적화로 더 나은 배치 가능
4. 당일(D+0) 예약은 notification_sent 체크 후 제외
```

#### 2.11.7 알고리즘 선택

| 상황 | 권장 알고리즘 | 복잡도 |
|------|--------------|--------|
| 영향 예약 < 10개 | 브루트포스 | O(n!) |
| 영향 예약 10~50개 | Greedy + Local Search | O(n²) |
| 영향 예약 > 50개 | Hungarian Algorithm | O(n³) |

**Greedy 알고리즘 (기본)**:
```
1. 예약을 guest_value 내림차순 정렬
2. 침대를 bed_score 내림차순 정렬
3. 각 예약에 대해:
   a. 가용한 가장 높은 점수 침대 선택
   b. 연속성 제약 확인
   c. 배정 확정
```

#### 2.11.8 설정 옵션

**호텔별 설정**:
```
bed_optimization_settings:
| 필드명 | 타입 | 기본값 | 설명 |
|--------|------|--------|------|
| `enabled` | Boolean | true | 자동 최적화 활성화 |
| `allowAutoSwap` | Boolean | true | 자동 Swap 허용 |
| `allowPriorityRealloc` | Boolean | true | 우선순위 재배치 허용 |
| `maxSwapsPerBooking` | Integer | 5 | 예약당 최대 Swap 횟수 |
| `cutoffHour` | Integer | 14 | 당일 이동 금지 시작 시각 |
| `batchOptimizationDays` | Integer | 7 | 배치 최적화 대상 일수 |
```

#### 2.11.9 AI 보조 게스트 분석 (Optional)

**원칙**: 배정 알고리즘은 rule-based, AI는 게스트 분석/분류에만 사용

**AI를 배정 자체에 쓰지 않는 이유**:

| 문제 | 설명 |
|------|------|
| 비용 | 예약마다 API 호출 → 월 비용 부담 |
| 지연 | 실시간 예약에서 1~3초 지연 |
| 비결정성 | 같은 조건에 다른 결과 → 디버깅 어려움 |
| 과잉 | 침대 12개, 변수 3~4개면 rule-based로 충분 |

**AI 활용 영역**:

```
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  예약 데이터     │ →   │  AI 분석 (선택적) │ →   │  Rule-based     │
│  - 메모/요청    │     │  - 특별 요청 파싱  │     │  배정 알고리즘   │
│  - 게스트 이력  │     │  - 우선순위 조정   │     │                 │
└─────────────────┘     └──────────────────┘     └─────────────────┘
```

**1. 특별 요청 파싱 (Primary Use Case)**

예약 메모에서 침대 선호도 자동 추출:

```
입력 (notes):
"I have a bad knee, lower bed please. Also celebrating our anniversary!"

AI 출력:
{
  "extracted_preferences": {
    "bed_position": "lower",
    "reason": "mobility issue (knee)"
  },
  "special_occasion": "anniversary",
  "priority_boost": 15,
  "flags": ["mobility_consideration"]
}
```

**적용**:
- `bed_position: lower` → 하단 침대 강제 필터
- `priority_boost: 15` → guest_value에 가산
- `flags` → 스태프 알림용

**2. 게스트 이력 분석 (Secondary Use Case)**

리피터 게스트의 과거 피드백 분석:

```
입력:
- 이전 숙박 리뷰: "Bed was too close to bathroom, noisy at night"
- 과거 요청 이력: ["quiet room", "away from entrance"]

AI 출력:
{
  "avoid_beds": ["301A", "401A"],  // 화장실 근처
  "preferred_zone": "window_side",
  "noise_sensitivity": "high"
}
```

**3. 감정/긴급도 분석**

```
입력:
"This is my third booking and the last two times I got terrible beds.
I really hope this time will be better."

AI 출력:
{
  "sentiment": "frustrated",
  "churn_risk": "high",
  "priority_boost": 25,
  "staff_alert": "VIP treatment recommended - retention risk"
}
```

**호출 조건 (비용 최적화)**:

```ruby
def should_use_ai_analysis?(booking)
  # 메모가 있을 때만 호출
  return true if booking.notes.present? && booking.notes.length > 20

  # 리피터인데 과거 불만 이력이 있을 때
  return true if booking.guest.repeat_count > 1 && booking.guest.has_complaints?

  # 고가 예약 (상위 10%)
  return true if booking.total_price > hotel.high_value_threshold

  false
end
```

**데이터 모델 추가**:

```
bookings 테이블:
| 필드명 | 타입 | 설명 |
|--------|------|------|
| `aiAnalysis` | JSON | AI 분석 결과 캐시 |
| `aiAnalyzedAt` | Timestamp | 분석 시각 |

aiAnalysis 구조:
{
  "extracted_preferences": {...},
  "priority_boost": 15,
  "flags": ["mobility", "anniversary"],
  "avoid_beds": [],
  "staff_notes": "..."
}
```

**설정 옵션 추가**:

```
bed_optimization_settings 확장:
| 필드명 | 타입 | 기본값 | 설명 |
|--------|------|--------|------|
| `aiAnalysisEnabled` | Boolean | false | AI 분석 활성화 |
| `aiAnalysisMinNoteLength` | Integer | 20 | AI 호출 최소 메모 길이 |
| `aiPriorityBoostMax` | Integer | 30 | AI가 부여할 수 있는 최대 가산점 |
```

**비용 추정**:

| 시나리오 | 월 예약 | AI 호출 비율 | 호출 수 | 예상 비용 |
|----------|---------|-------------|---------|-----------|
| 소규모 | 200건 | 20% | 40건 | ~$2 |
| 중규모 | 500건 | 20% | 100건 | ~$5 |
| 대규모 | 1000건 | 20% | 200건 | ~$10 |

> Claude Haiku 기준, 입력 500토큰 + 출력 200토큰 가정

---

## 3. 청소/하우스키핑 관리 (Cleaning)

### 3.1 핵심 원칙: 물리 상태와 예약 상태 분리

**중요**: 예약 CRUD 작업은 침대 상태를 절대 변경하지 않음

| 구분 | 물리 상태 (Physical State) | 예약 상태 (Booking Status) |
|------|--------------------------|--------------------------|
| 목적 | 침대의 실제 청소 상태 | 예약 관점의 상태 표시 |
| 변경 주체 | 청소 스태프의 액션만 | 예약 데이터에서 계산 |
| 값 | DIRTY, STRIPPED, READY, OUT_OF_ORDER | check-in, check-out, split, staying, empty |

### 3.2 물리 상태 (Physical State)

| 상태 | 의미 | 스태프 액션 | 결과 상태 |
|------|------|-----------|---------|
| **DIRTY** | 청소 필요 (체크아웃 후) | 시트 수거 | STRIPPED |
| **STRIPPED** | 시트 수거 완료 | 시트 세팅 | READY |
| **READY** | 사용 가능 | - | - |
| **OUT_OF_ORDER** | 사용 불가 (고장 등) | 서비스 복구 | DIRTY |

**상태 결정 로직**:
```
function getPhysicalState(bedId, queryDate, bookings, bedStates):
  1. 해당 침대의 queryDate 이전 마지막 체크아웃 날짜 찾기
  2. 해당 침대의 queryDate 이전 마지막 스태프 액션 찾기

  3. 체크아웃 기록 없음:
     - 스태프 액션 있으면 → 그 상태 반환
     - 없으면 → READY (신규 침대 기본값)

  4. 체크아웃만 있고 스태프 액션 없음:
     → DIRTY

  5. 둘 다 있음:
     - 체크아웃 > 스태프 액션 날짜 → DIRTY (새 체크아웃 발생)
     - 스태프 액션 >= 체크아웃 → 스태프 액션의 상태 반환

  중요: DIRTY 상태는 스태프가 청소할 때까지 며칠이 지나도 유지됨
```

### 3.3 예약 상태 (Booking Status)

| 상태 | 조건 | 의미 |
|------|------|------|
| **check-in** | checkInDate == queryDate | 오늘 입실 예정 |
| **check-out** | checkOutDate == queryDate | 오늘 퇴실 |
| **split** | 같은 날 check-out + check-in | 손님 교체 (긴급 청소) |
| **staying** | checkIn < queryDate < checkOut | 투숙 중 |
| **empty** | 해당 날짜에 예약 없음 | 빈 침대 |

**병합 예약 처리**:
```
split 상황에서 두 예약이 같은 병합 그룹이면:
→ split 대신 staying 반환
→ 청소 작업 스킵
```

### 3.4 청소 작업 타입

| 타입 | 코드 | 설명 | 사용 상황 |
|------|------|------|----------|
| **교체** | replace | 시트 전체 교체 | 체크아웃, split |
| **수거** | remove | 시트 제거만 | 시트 부족 시 다운그레이드 |
| **세팅** | set | 시트 끼우기만 | 이미 수거된 침대 |
| **없음** | null | 작업 불필요 | 투숙 중, 준비 완료 |

**작업 결정 로직** (computeTask):
```
function computeTask(bookingStatus, physicalState, override):
  1. split (체크아웃 + 체크인):
     → 무조건 "replace" (오버라이드 무시)

  2. check-out (체크아웃만):
     → 기본 "replace"
     → 오버라이드로 "remove" 가능 (시트 부족 시)

  3. check-in (체크인만):
     - physicalState == DIRTY → "replace"
     - physicalState == STRIPPED → "set"
     - physicalState == READY → null (작업 불필요)

  4. empty (빈 침대):
     → 기본 null
     → 오버라이드로 유지보수 작업 할당 가능

  5. staying (투숙 중):
     → 무조건 null
```

### 3.5 데이터 모델

**bed_states 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `hotelId` | String | 호텔 ID |
| `bedId` | Integer | 침대 ID |
| `date` | String (YYYY-MM-DD) | 상태 기록 날짜 |
| `state` | Enum | DIRTY/STRIPPED/READY/OUT_OF_ORDER |
| `updatedBy` | String | 상태 변경 사용자 |
| `overrideReason` | String | 매니저 오버라이드 사유 |
| `outOfOrderReason` | String | 사용불가 사유 |
| `updatedAt` | Timestamp | 수정 시각 |

**bed_state_logs 테이블** (감사 로그):

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 로그 ID |
| `hotelId` | String | 호텔 ID |
| `bedId` | Integer | 침대 ID |
| `date` | String | 작업 대상 날짜 |
| `action` | String | 액션 코드 |
| `previousState` | String | 이전 상태 |
| `newState` | String | 새 상태 |
| `performedBy` | String | 수행자 |
| `performedAt` | Timestamp | 수행 시각 |
| `reason` | String | 사유 |

**cleaning_tasks 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 작업 ID |
| `hotelId` | String | 호텔 ID |
| `bedId` | Integer | 침대 ID |
| `date` | String | 작업 날짜 |
| `taskType` | String | replace/remove/set |
| `completed` | Boolean | 완료 여부 |
| `skipped` | Boolean | 스킵 여부 |
| `createdAt` | Timestamp | 생성 시각 |

### 3.6 스태프 뷰 (Cleaning Staff View)

**용도**: 청소 스태프가 침대 상태를 전이시키는 UI

**상태별 버튼**:
- DIRTY: [수거] 버튼 → STRIPPED
- STRIPPED: [세팅] 버튼 → READY, [수거취소] 버튼 → DIRTY
- READY: [더러움표시] 버튼 → DIRTY
- 모든 상태: [사용불가] 버튼 → OUT_OF_ORDER

**추가 표시**:
- 예약 상태 (체크인/체크아웃 게스트 이름)
- 병합 표시 (병합된 예약임을 알림)
- 미사용 침대 경고 - READY인데 예약 없는 침대

### 3.7 매니저 뷰 (Cleaning Manage View)

**용도**: 매니저가 스태프에게 청소 작업 할당

**기능**:
1. 날짜 선택
2. 모든 침대의 자동 계산된 작업 타입 표시
3. 수동 오버라이드 (예: replace → remove 다운그레이드)
4. 작업 할당 시 bed_states도 동기화

**작업 할당 플로우**:
```
1. 매니저가 침대에 작업 타입 선택
2. cleaning_tasks 테이블에 INSERT/UPDATE
3. taskType이 "replace" 또는 "remove"이면:
   → bed_states에도 DIRTY 상태 기록
   → 스태프 뷰에서 즉시 [수거] 버튼 활성화
```

### 3.8 상태 전이 API

**POST /api/bed-states**

요청:
```json
{
  "bedId": 1,
  "transition": "collect_linen",
  "updatedBy": "staff-user-id",
  "date": "2026-01-22",
  "reason": "optional reason"
}
```

전이 타입:
- `collect_linen`: DIRTY → STRIPPED
- `set_linen`: STRIPPED → READY
- `mark_dirty`: READY → DIRTY
- `undo_collect`: STRIPPED → DIRTY
- `undo_set`: READY → STRIPPED
- `mark_out_of_order`: * → OUT_OF_ORDER
- `restore_service`: OUT_OF_ORDER → DIRTY

---

## 4. 세탁 관리 (Laundry)

### 4.1 개요

호스텔 세탁물(시트, 이불 커버, 수건 등)의 외부 세탁 업체 수거/수령을 추적하고 월별 비용을 정산합니다.

### 4.2 데이터 모델

**laundry_batches 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 배치 ID |
| `hotelId` | String | 호텔 ID |
| `type` | Enum | "pickup" (수거) / "delivery" (수령) |
| `date` | String (YYYY-MM-DD) | 배치 날짜 |
| `note` | String | 메모 |
| `createdAt` | Timestamp | 생성 시각 |

**laundry_batch_items 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 아이템 ID |
| `batchId` | Integer | 배치 FK |
| `itemType` | Enum | 품목 타입 |
| `quantity` | Integer | 수량 |

**laundry_prices 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 가격 ID |
| `hotelId` | String | 호텔 ID |
| `itemType` | Enum | 품목 타입 |
| `price` | Integer | 단가 (원) |
| `updatedAt` | Timestamp | 수정 시각 |

### 4.3 품목 타입

| 코드 | 한글명 | 기본 단가 |
|------|--------|-----------|
| `sheet` | 고무줄 시트 | 1,500원 |
| `duvet_cover` | 이불 커버 | 2,500원 |
| `duvet` | 이불 | 3,000원 |
| `pillowcase` | 베개피 | 1,000원 |
| `towel` | 수건 | 1,000원 |
| `pad` | 패드 | 2,000원 |

### 4.4 배치 기록

**세탁일 검증**:
- 정기 세탁일: 화요일, 금요일, 일요일
- 비정기 날짜 선택 시 경고 표시 (저장은 허용)

**처리 플로우**:
```
1. 날짜, 유형, 품목별 수량 입력
2. 유효성 검증 (최소 1개 품목 필수)
3. laundry_batches INSERT
4. laundry_batch_items INSERT (품목별)
```

### 4.5 월별 정산

**비용 계산**:
- 비용 = 수거 수량 × 단가 (수거 기준)
- 수령 수량은 참고용 (분실/파손 확인)

### 4.6 가격 설정

**기능**:
- 품목별 단가 조회
- 단가 수정 (즉시 저장)
- 신규 호텔은 기본값으로 초기화

---

## 5. 객실/침대 관리 (Rooms & Beds)

### 5.1 데이터 모델

**rooms 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 객실 ID |
| `hotelId` | String | 호텔 ID |
| `name` | String | 객실명 (예: "3rd Floor (Women)") |
| `gender` | Enum | male/female/mixed |
| `floor` | Integer | 층수 |

**beds 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 침대 ID |
| `roomId` | Integer | 객실 FK |
| `name` | String | 침대명 (예: "301A") |
| `position` | String | 위치 코드 (TR=상단우, BR=하단우 등) |
| `score` | Integer | 침대 선호도 점수 (높을수록 좋은 침대) |

**침대 점수 (score) 기준 예시**:

| 조건 | 점수 |
|------|------|
| 창가 위치 | +40 |
| 개인 콘센트 | +30 |
| 하단 침대 | +20 |
| 화장실 근처 | +10 |
| 기본값 | 50 |

> 점수는 호텔별로 커스터마이징 가능. 높은 점수 = 더 좋은 침대.

### 5.2 객실/침대 구조

**일반적인 호스텔 구조**:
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

### 5.3 Channex 룸타입 매핑

**room_mappings 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 매핑 ID |
| `hotelId` | String | 호텔 ID |
| `localRoomId` | Integer | 로컬 객실 FK |
| `channexRoomTypeId` | String | Channex 룸타입 ID |

**가용성 계산**:
- 로컬 객실의 모든 침대 수 - 점유된 침대 수 = 가용 침대 수
- 이 값이 Channex에 푸시됨

---

## 6. 호텔 & 사용자 관리

### 6.1 멀티테넌트 구조

**hotels 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | String (UUID) | 호텔 고유 ID |
| `name` | String | 호텔명 |
| `slug` | String (unique) | URL 슬러그 |
| `timezone` | String | 타임존 (기본: Asia/Seoul) |
| `currency` | String | 통화 (기본: KRW) |
| `channexApiKey` | String | Channex API 키 |
| `channexPropertyId` | String | Channex Property ID |
| `createdAt` | Timestamp | 생성 시각 |

**hotel_members 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 멤버십 ID |
| `hotelId` | String | 호텔 FK |
| `userId` | String | 사용자 FK |
| `role` | Enum | owner/admin/staff |
| `createdAt` | Timestamp | 생성 시각 |

### 6.2 역할 및 권한

| 역할 | 예약 관리 | 청소 작업 | 세탁 관리 | 팀 관리 | 설정 변경 |
|------|-----------|-----------|-----------|---------|-----------|
| **Owner** | O | O | O | O | O |
| **Admin** | O | O | O | X | 일부 |
| **Staff** | 조회만 | O | 조회만 | X | X |

### 6.3 호텔 생성

**입력 필드**:
1. 호텔명 (필수)
2. 슬러그 (필수, 고유, URL용)
3. 타임존 (기본: Asia/Seoul)
4. 통화 (기본: KRW)

**처리 플로우**:
```
1. 슬러그 유니크 검증
2. 호텔 레코드 생성
3. 생성자를 owner로 hotel_members에 추가
4. 호텔 선택 화면으로 리다이렉트
```

### 6.4 팀 멤버 관리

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

### 6.5 슈퍼 어드민

**users.isSuperAdmin = true인 사용자**:
- 모든 호텔 접근 가능
- 호텔 삭제 권한
- 플랫폼 레벨 설정 변경

---

## 7. 채널 매니저 연동 (Channex)

### 7.1 개요

Channex는 OTA(Online Travel Agency) 채널 매니저로, Airbnb, Hostelworld 등 여러 예약 플랫폼과 연동합니다.

### 7.2 지원 채널

| 채널 | 상태 | 비고 |
|------|------|------|
| Airbnb | O 지원 | 1인 기준 가격 |
| Hostelworld | O 지원 | 최대 인원 기준 가격 (도미토리는 침대당) |
| Booking.com | X 미연동 | - |
| Naver | X 미연동 | - |

### 7.3 데이터 동기화 방향

```
PMS → Channex (Push)                Channex → PMS (Webhook)
┌──────────────────────────────┐    ┌──────────────────────────────┐
│ • 가용성 (Availability)       │    │ • 새 예약 (New Booking)       │
│ • 가격 (Rates)                │    │ • 예약 수정 (Modified)        │
│ • 판매 중지 (Stop Sell)       │    │ • 예약 취소 (Cancelled)       │
└──────────────────────────────┘    └──────────────────────────────┘
```

### 7.4 가용성 동기화

**트리거**:
- 예약 생성/수정/삭제 시 (onBookingChange)
- 수동 동기화 버튼 클릭 시

**계산 로직**:
```
function calculateAvailability(localRoomId, date):
  1. 해당 객실의 모든 침대 조회
  2. 해당 날짜에 예약된 침대 조회
     - 조건: checkInDate <= date AND checkOutDate > date
  3. 가용 침대 = 총 침대 - 예약된 침대
  4. return max(0, 가용 침대)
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

### 7.5 가격 동기화

**rate_plan_mappings 테이블**:

| 필드명 | 타입 | 설명 |
|--------|------|------|
| `id` | Integer | 매핑 ID |
| `hotelId` | String | 호텔 ID |
| `channexRatePlanId` | String | Channex Rate Plan ID |
| `defaultRate` | Integer | 기본 가격 |

**동기화 플로우**:
```
1. 모든 rate_plan_mappings 조회
2. 각 rate plan의 기본 가격으로 500일치 전송
3. Channex API: PUT /rate-plan-restrictions
```

### 7.6 웹훅 처리

**엔드포인트**: POST /api/webhooks/channex

**이벤트 타입**:
1. `booking` + `status: "new"` → 새 예약 생성
2. `booking` + `status: "modified"` → 예약 수정
3. `booking` + `status: "cancelled"` → 예약 삭제

**웹훅 로깅**:
- 모든 웹훅을 webhook_events 테이블에 원본 저장
- 처리 결과 (성공/실패, 생성된 예약 ID 등) 기록

**필드 매핑 테이블**:

| Channex 필드 | 로컬 필드 | 변환 로직 |
|-------------|----------|----------|
| `id` | `channexBookingId` | 그대로 저장 |
| `revision_id` | `revisionId` | 그대로 저장 |
| `system_id` | `systemId` | 그대로 저장 |
| `ota_reservation_code` | `otaReservationCode` | 그대로 저장 |
| `arrival_date` | `checkInDate` | YYYY-MM-DD 형식 유지 |
| `departure_date` | `checkOutDate` | YYYY-MM-DD 형식 유지 |
| `arrival_hour` | `arrivalHour` | HH:MM 형식 (nullable) |
| `notes` | `notes` | 그대로 저장 (nullable) |
| `ota_name` | `otaSource`, `platform` | otaSource에 원본, platform에 표준화 |
| `currency` | `currency` | 그대로 저장 |
| `customer.name` | `guestName` | 그대로 저장 |
| `customer.surname` | `guestSurname` | 그대로 저장 (nullable) |
| `customer.mail` | `guestEmail` | 그대로 저장 (nullable) |
| `customer.phone` | `guestPhone` | 그대로 저장 (nullable) |
| `customer.address` | `guestAddress` | 그대로 저장 (nullable) |
| `customer.city` | `guestCity` | 그대로 저장 (nullable) |
| `customer.zip` | `guestZip` | 그대로 저장 (nullable) |
| `customer.country` | `guestCountry` | ISO 3166-1 alpha-2 코드 (nullable) |
| `customer.language` | `guestLanguage` | 그대로 저장 (nullable) |
| `customer.company.name` | `companyName` | 그대로 저장 (nullable) |
| `customer.company.number` | `companyNumber` | 그대로 저장 (nullable) |
| `guests[]` | `guests` | JSON 배열로 저장 `[{name, surname}]` |
| `rooms[].occupancy.adults` | `occupancyAdults` | 정수 변환 |
| `rooms[].occupancy.children` | `occupancyChildren` | 정수 변환 (기본: 0) |
| `rooms[].occupancy.infants` | `occupancyInfants` | 정수 변환 (기본: 0) |
| `rooms[].children_ages` | `childAges` | JSON 배열로 저장 (nullable) |
| `rooms[].days[]` | `priceDetails` | `[{date, amount}]` 형식으로 변환 |
| `rooms[].days[].amount` 합계 | `totalPrice` | 모든 일별 가격 합계 |
| `rooms[].room_type_id` | - | room_mappings로 bedId 매핑 |
| `rooms[].ota_unique_id` | `otaUniqueId` | 그대로 저장 (nullable) |
| `rooms[].services[]` | `services` | JSON 배열로 저장 (nullable) |
| `rooms[].taxes[]` | `taxes` | JSON 배열로 저장 (nullable) |
| `payment_collect` | `paymentCollect` | "property" / "ota" (nullable) |
| `payment_type` | `paymentType` | "credit_card" / "bank_transfer" (nullable) |
| `guarantee` | `guarantee` | JSON 객체로 저장 (nullable, 마스킹된 카드 정보) |
| `ota_commission.amount` | `commission` | 정수 변환 (nullable) |

**주의사항**:
- `guarantee` 필드의 카드 정보는 마스킹된 상태로 수신됨 (예: `************1234`)
- PCI DSS 준수를 위해 전체 카드 번호는 저장하지 않음
- `services`, `taxes` 배열은 room별로 수신되나, 도미토리 예약에서는 일반적으로 단일 room

### 7.7 Min Stay & Restrictions

**지원하는 제한**:
- Min Stay Arrival: 도착일 기준 최소 숙박 일수
- Stop Sell: 특정 날짜 판매 중지

**지원하지 않는 제한** (사용 금지):
- CTA (Closed To Arrival): 대신 availability = 0으로 처리
- CTD (Closed To Departure): 사용 안 함

---

## 8. 커뮤니케이션 모듈 (Tiger Purr)

**호스트 커뮤니케이션 자동화 시스템**

로밍타이거 호스텔의 게스트/직원 소통을 AI와 함께 관리하는 시스템입니다.

### 8.1 프로젝트 목표

호스트가 반복적인 소통에서 벗어나되, 본인만의 응대 스타일은 유지하면서 점진적으로 자동화 비율을 높입니다.

### 8.2 핵심 차별점: 컨설팅 루프

HITL 진입 시 호스트가 직접 답변을 작성하지 않고, **AI와 함께 답변을 설계**하는 "컨설팅 루프"

- 호스트는 **문장을 쓰지 않고 의사결정만** 한다
- AI가 컨텍스트를 모두 파악하고 있으므로 호스트는 최소한의 입력으로 방향만 제시
- 이 과정에서 호스트 스타일이 자연스럽게 학습됨

### 8.3 기술 스택

PMS 전체와 동일한 기술 스택 사용 (섹션 1.3 참조)

| 항목 | 기술 |
|------|------|
| 프레임워크 | Ruby on Rails |
| 실시간 처리 | Action Cable (WebSocket) |
| 백그라운드 잡 | Sidekiq |
| LLM | Claude API / OpenAI API (ruby-openai gem) |
| 데이터 | SQLite (QA 예시, 대화 기록)

### 8.4 데이터 흐름 (Agentic)

외부 시스템에서 **제공받는** 정보:
- **예약 정보** - PMS에서 제공 (체크인/아웃, 게스트 정보, 객실 배정)
- **청소 정보** - 예약 기반으로 자동 생성된 청소 스케줄
- **메시지 API** - Channex → WhatsApp → Kakao 순차 연동

AI는 이 정보를 **조회**해서 상황 판단에 활용.

### 8.5 스타일 학습 (HITL → Few-shot)

1. **초기**: 모든 메시지에 호스트 개입 (HITL)
2. **축적**: 호스트의 QA 패턴이 쌓임
3. **학습**: Few-shot 예시로 활용
4. **자동화**: 유사 상황은 자동 응답, 새 상황만 HITL

### 8.6 AI-호스트 컨설팅 루프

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
    - "이렇게 답변하면 어떨까요?"
    ↓
호스트: 방향 지시
    - "A로 가자"
    - "이 부분은 빼고"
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
| 톤 조절 | "더 친근하게" | 존댓말 유지하되 이모지 추가 |
| 내용 수정 | "환불은 안 됨" | 해당 내용 반영해서 재작성 |
| 추가 요청 | "맛집도 알려줘" | 기존 답변 + 맛집 추천 추가 |
| 즉시 승인 | "ㅇㅋ" / "ok" | 현재 초안 그대로 발송 |

### 8.7 자동화 레벨 (L0~L3)

| 레벨 | 설명 | 조건 |
|------|------|------|
| **L0** | 모든 메시지 호스트 확인 | 초기 상태 |
| **L1** | 단순 팩트만 자동 | 체크인 시간 등 |
| **L2** | 유사 QA 자동 응답 | 3개 이상 예시 축적 |
| **L3** | 대부분 자동, 예외만 HITL | 충분한 데이터 축적 |

호스트가 레벨 조절 가능.

### 8.8 Phase별 로드맵

#### Phase 1: CLI MVP (컨설팅 루프 검증)

**목표**: CLI 채팅 시뮬레이터에서 AI-호스트 컨설팅 루프 핵심 동작 검증

**범위**:
- ConsultingSession 클래스 구현
- OpenAI GPT API 연동 (AIClient)
- CLI 채팅 시뮬레이터 (역할별 prefix)
- Mock 데이터 기반 테스트
- 파일 기반 QA 저장

**완료 조건**:
- [ ] CLI에서 `guest>` → `host_ai>` → `host>` → 발송 플로우 동작
- [ ] OpenAI GPT API 호출 성공
- [ ] QA가 JSON 파일에 저장됨
- [ ] 3개 이상의 시나리오 테스트 통과

#### Phase 2: 자동화 판단 + 직원 커뮤니케이션

**목표**: 자동 응답 vs HITL 분기 로직 + 직원 대상 확장

**범위**:
- MessageProcessor 구현 (자동/HITL 분기)
- 자동화 레벨 (L0~L3) 판단 로직
- 직원 커뮤니케이션 플로우 추가
- Few-shot 선별 로직 (카테고리 기반)

**완료 조건**:
- [ ] 동일 질문 3회 이상 시 자동 응답 동작
- [ ] 자동화 레벨 변경 시 동작 변화 확인
- [ ] 직원 메시지 → 지시문 생성 플로우 동작
- [ ] QA 카테고리별 검색 동작

#### Phase 3: 웹 UI (수동 복붙)

**목표**: 모바일 친화적 웹앱으로 실시간 승인/관리 (메시지 수동 복붙)

**범위**:
- 호스트 웹앱 (모바일 우선)
- 실시간 푸시 알림
- 컨설팅 루프 UI
- 대시보드 (대기 중, 자동 처리 현황)
- QA 관리 (수정, 삭제)
- 수동 메시지 입력/복사 인터페이스

**완료 조건**:
- [ ] 모바일에서 대기 목록 확인 가능
- [ ] 컨설팅 루프 전체 플로우 UI로 동작
- [ ] 승인된 메시지 복사 → 수동 발송 워크플로우 동작
- [ ] 푸시 알림 수신 (긴급 건)
- [ ] 1주일 실사용 테스트 완료

#### Phase 4: Channex 연동

**목표**: 실제 메시지 수신/발송 자동화 (PMS 완성 후)

**범위**:
- Channex Message API 연동
- Webhook 수신 서버
- 메시지 발송 기능
- 에스컬레이션 알림 (Slack/Telegram)

**완료 조건**:
- [ ] Channex에서 메시지 수신 → 시스템 처리 동작
- [ ] 시스템에서 승인 → Channex로 발송 동작
- [ ] 긴급 키워드 감지 시 호스트 알림 발송
- [ ] 1일 운영 테스트 완료 (실제 게스트 없이)

### 8.9 기술 설계

#### 아키텍처 (IO/로직 분리)

CLI에서 검증한 로직을 웹앱에서 그대로 사용하기 위해 **입출력(IO)과 비즈니스 로직을 분리**한다.

```
[CLI Adapter]              [Web Adapter]
     │                          │
     └──────────┬───────────────┘
                ▼
        ┌─────────────────┐
        │ Core Logic      │
        │ - ConsultingSession
        │ - MessageProcessor
        │ - AIClient (GPT)
        │ - QARepository
        └─────────────────┘
```

모놀리스로 시작, 커뮤니케이션 모듈은 분리 가능하게 경계 유지.

```
PMS (단일 앱)
├── 예약 모듈
├── 청소 모듈
└── 커뮤니케이션 모듈  ← 분리 가능
```

#### 클래스 구조 (Ruby/Rails)

```ruby
# === Models ===

# app/models/reservation.rb
class Reservation < ApplicationRecord
  belongs_to :hotel
  belongs_to :bed, optional: true
  belongs_to :guest

  enum gender: { male: 0, female: 1, mixed: 2 }
  enum platform: { direct: 0, airbnb: 1, hostelworld: 2, booking: 3 }
end

# app/models/message.rb
class Message < ApplicationRecord
  belongs_to :conversation

  enum role: { guest: 0, host: 1, staff: 2, system: 3 }
end

# app/models/qa_example.rb
class QaExample < ApplicationRecord
  belongs_to :hotel

  enum source: { approved: 0, edited: 1, auto: 2 }

  scope :similar_to, ->(question, limit: 5) {
    # 키워드 매칭 또는 벡터 검색
    where("question ILIKE ?", "%#{question}%").limit(limit)
  }

  scope :by_category, ->(category) { where(category: category) }
end

# === Services ===

# app/services/communication/consulting_session.rb
module Communication
  class ConsultingSession
    STATUSES = %i[briefing suggesting directing approved cancelled].freeze

    attr_reader :context, :state

    def initialize(context)
      @context = context
      @state = {
        status: :briefing,
        brief: nil,
        suggestions: [],
        current_draft: nil,
        directions: []
      }
    end

    def brief
      @state[:brief] = AiClient.generate_brief(@context)
      @state[:status] = :suggesting
      @state[:brief]
    end

    def suggest
      @state[:suggestions] = AiClient.generate_suggestions(@context, @state[:brief])
      @state[:current_draft] = @state[:suggestions].first
      @state[:suggestions]
    end

    def direct(input)
      @state[:directions] << input
      @state[:current_draft] = AiClient.apply_direction(@state[:current_draft], input)
      @state[:status] = :directing
      @state[:current_draft]
    end

    def approve
      qa = QaExample.create!(
        hotel: @context[:hotel],
        question: @context[:conversation_history].last.content,
        answer: @state[:current_draft],
        category: "uncategorized",
        directions: @state[:directions],
        source: :approved
      )
      @state[:status] = :approved
      { sent: true, qa: qa }
    end

    def cancel
      @state[:status] = :cancelled
    end
  end
end

# app/services/communication/message_processor.rb
module Communication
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
end

# app/services/communication/ai_client.rb
module Communication
  class AiClient
    def self.generate_brief(context)
      # OpenAI/Claude API 호출
    end

    def self.generate_suggestions(context, brief)
      # OpenAI/Claude API 호출
    end

    def self.apply_direction(current_draft, direction)
      # OpenAI/Claude API 호출
    end

    def self.generate_auto_response(context, similar_qas)
      # Few-shot 기반 자동 응답 생성
    end
  end
end
```

#### 프롬프트 조립 구조

Few-shot은 **스타일 학습용**, 컨텍스트는 **현재 대화 흐름용**으로 분리:

```
┌─────────────────────────────────────────────────────┐
│ [1] System Prompt (역할 정의)                        │
│     "너는 로밍타이거 호스텔 응대 AI야.               │
│      친근하고 따뜻한 톤으로 응대해."                 │
├─────────────────────────────────────────────────────┤
│ [2] Hostel Info (호스텔 팩트 정보)                   │
│     - 주소: 서울시 중구 을지로 123                   │
│     - 체크인: 15:00 / 체크아웃: 11:00               │
│     - 주변 맛집: 을지로골뱅이, 을지다락...          │
├─────────────────────────────────────────────────────┤
│ [3] Few-shot Examples (스타일 학습용)               │
│     Q: 체크인 몇시에요?                             │
│     A: 안녕하세요~ 체크인은 3시부터예요!            │
├─────────────────────────────────────────────────────┤
│ [4] Current Context (현재 대화 상황)                │
│     - 게스트: 401호 김철수                          │
│     - 예약: 1/19-1/21, 2박                          │
│     - 이전 대화:                                    │
│       guest: 체크인 몇시에요?                       │
│       host: 안녕하세요~ 3시부터예요!                │
│       guest: 아 그리고 짐 맡길 수 있어요? ← 현재    │
├─────────────────────────────────────────────────────┤
│ [5] Request (요청)                                  │
│     위 스타일로 답변 초안 2개 만들어줘              │
└─────────────────────────────────────────────────────┘
```

#### 모듈 경계 규칙

**1. 외부 데이터 직접 접근 금지**

```ruby
# 금지 - 커뮤니케이션 모듈에서 직접 조회
reservation = Reservation.find(id)

# 허용 - 서비스 인터페이스를 통해 조회
reservation = ReservationService.for_messaging(id)
```

**2. 접근 권한 테이블**

| 직접 접근 가능 | 인터페이스로만 |
|---------------|---------------|
| Conversation | Reservation |
| Message | Guest |
| QaExample | CleaningTask |
| MessageTemplate | Room, Staff |

**3. 역방향 의존성 금지**

```ruby
# 금지 - 예약 모듈에서 커뮤니케이션 모듈 직접 호출
class ReservationsController < ApplicationController
  def create
    @reservation = Reservation.create!(reservation_params)
    MessageService.create_welcome_message(@reservation)  # 금지!
  end
end

# 허용 - 이벤트/콜백을 통한 느슨한 결합
class Reservation < ApplicationRecord
  after_create_commit :notify_communication_module

  private

  def notify_communication_module
    CommunicationService.on_reservation_created(self)
  end
end
```

### 8.10 호스텔 데이터 스키마 (YAML)

멀티 호스텔 지원. 호스텔별 폴더로 데이터 분리. CLI 시작 시 호스텔 선택.

**데이터 파일 목록**:

| 파일 | 내용 | 예시 필드 |
|------|------|-----------|
| info.yml | 기본 정보 | 이름, 주소, 체크인/아웃, 와이파이 |
| rooms.yml | 객실 구조 | 방 ID, 타입(private/dorm/capsule), 층, 수용인원 |
| nearby.yml | 주변 정보 | 맛집, 카페, 편의점, 교통 |
| policies.yml | 정책 | 짐보관, 얼리체크인, 취소, 규칙 |
| style.yml | 응대 스타일 | 톤, 인사말, 선호 표현 |
| staff.yml | 직원 정보 | 이름, 역할, 근무일 |
| qa-examples.json | Few-shot | QA 쌍, 카테고리 |

**info.yml 예시**:
```yaml
id: roaming-tiger
name: 로밍타이거
name_en: Roaming Tiger
pms_id: null  # Tiger Uppercut 연동 시

address: 서울시 중구 을지로 123
address_en: 123 Euljiro, Jung-gu, Seoul
coordinates:
  lat: 37.5665
  lng: 126.9780

checkin_time: "15:00"
checkout_time: "11:00"
reception_hours: "08:00-22:00"

wifi_ssid: RoamingTiger_Guest
wifi_password: null
```

**style.yml 예시**:
```yaml
tone:
  formality: casual  # formal, casual, friendly
  language: ko  # ko, en, mixed
  emoji_usage: moderate  # none, minimal, moderate, heavy

greetings:
  opening: "안녕하세요~"
  closing: "좋은 여행 되세요!"

honorifics:
  guest: "고객님"
  staff: null

preferences:
  time_format: "3시"  # "3시", "15:00", "오후 3시"
  avoid_words: []
  preferred_words: []

principles:
  - "항상 대안 제시"
  - "친근하지만 정중하게"
```

### 8.11 CLI 사용 예시

#### 게스트 응대 플로우

```
$ npx ts-node bin/chat.ts

=== Tiger Purr CLI ===
사용 가능한 호스텔:
  1. roaming-tiger (로밍타이거)
  2. [새 호스텔 추가]

호스텔 선택: 1

[로밍타이거] 로드 완료
명령어: /guest, /staff, /info, /status, /quit

> /guest
[게스트 응대 모드]
현재 예약: 401호 김철수 (1/19-1/21)

guest> 몇시에 체크인해요?

system> [HITL 진입] 401호 게스트 메시지 수신

host_ai> 📋 상황 브리핑
         - 401호 게스트가 체크인 시간 문의
         - 예약: 오늘 15:00 체크인, 2박
         - 이전 대화: 없음

         📝 답변 초안
         A: 체크인은 15시부터 가능합니다!
         B: 안녕하세요~ 체크인은 오후 3시부터예요.
            일찍 도착하시면 짐 맡겨드릴게요!

host> 2번으로

host_ai> 📝 수정안
         안녕하세요~ 체크인은 오후 3시부터예요.
         일찍 도착하시면 짐 맡겨드릴게요!

host> 맛집도 추가해줘

host_ai> 📝 수정안
         안녕하세요~ 체크인은 오후 3시부터예요.
         일찍 도착하시면 짐 맡겨드릴게요!
         참고로 근처 '을지로골뱅이' 추천드려요~

host> ㅇㅋ

host_ai> ✅ 발송 완료 (QA 저장됨)

system> [게스트에게 발송]
        "안녕하세요~ 체크인은 오후 3시부터예요..."

guest> 고마워요!

system> [자동 응답 가능] 감사 인사 패턴 매칭
host_ai> 자동 응답: "네, 좋은 여행 되세요!"
system> [게스트에게 발송]
```

#### 직원 커뮤니케이션 예시

```
> /staff
[직원 관리 모드]
오늘 청소 대기: 402, 403, 401B

staff> 401B 손님 있어요

system> [HITL 진입] 직원 보고 수신

host_ai> 📋 상황 브리핑
         - 청소 담당자가 401B 게스트 체류 중 보고
         - 예약 확인: 401B 체크아웃 내일 11:00
         - 오늘 청소 대기: 402, 403, 401B

         📝 지시 옵션
         A: "402, 403 먼저 하고 401B는 내일 해주세요"
         B: "402, 403 하고 401B는 나중에 다시 확인해주세요"

host> 1번

host_ai> ✅ 지시 발송

system> [직원에게 발송]
        "402, 403 먼저 하고 401B는 내일 해주세요"
```

### 8.12 추가 기능 (Phase 3+)

#### 선제적 메시지 (Proactive)

| 트리거 | 메시지 |
|--------|--------|
| 예약 확정 | 웰컴 메시지 + 기본 안내 |
| 체크인 전날 | 위치, 체크인 방법, 연락처 |
| 체크인 당일 아침 | 도착 예정 시간 확인 |
| 체크아웃 당일 | 리마인더 + 짐 보관 안내 |
| 체크아웃 후 | 감사 인사 + 리뷰 요청 |

#### 에스컬레이션

| 레벨 | 상황 | 액션 |
|------|------|------|
| 주의 | 불만 표현 | 호스트 알림 (대기) |
| 긴급 | 긴급 키워드 | 즉시 알림 + 자동 응답 중단 |
| 위기 | 안전 관련 | 호스트 전화 + 비상 연락처 안내 |

#### 다국어 지원

번역 고지문 (자동 첨부):
> This message was translated from Korean. There may be slight inaccuracies. If anything is unclear, please feel free to ask again.

### 8.13 사용자 계층

```
Super Admin (운영자)
    ↓
Host (호스트) - 호스텔당 1명
    ↓
Manager (매니저)
    ↓
Cleaner (청소)
```

| 역할 | 권한 |
|------|------|
| Super Admin | 전체 시스템 관리, 장애 알림 수신 |
| Host | 자기 호스텔 설정, 승인, 스타일 관리 |
| Manager | 운영 관련 승인, 직원 지시 확인 |
| Cleaner | 청소 현황 보고, 지시 수신 |

### 8.14 채널 연동 계획

| 단계 | 채널 | 방식 |
|------|------|------|
| 1단계 | Channex (CMS) | White label API, Message API |
| 2단계 | WhatsApp | Business API |
| 3단계 | Kakao | 카카오톡 채널 |

### 8.15 LLM 비용 전략

24베드 호스텔 기준 (점유율 70%, 일 ~50건 메시지):

| 모델 | 월 예상 비용 | 비고 |
|------|-------------|------|
| Claude Haiku | ~$7.5 (1만원) | SDK 활용 가능, 멀티턴 자연스러움 |
| Claude Sonnet | ~$30 (4만원) | 품질 최상 |
| GPT-4o mini | ~$1.5 (2천원) | 최저가, 품질 충분 |

**전략**:
1. MVP는 Claude SDK로 빠르게 개발
2. `AIClient` 클래스로 추상화하여 LLM 교체 용이하게
3. 비용 부담되면 GPT-4o mini로 전환

---

## 9. 대시보드 & 리포트

### 9.1 대시보드 구성

**4개 탭**:
1. **Calendar** - 예약 캘린더 (30일 그리드)
2. **Bed Assignment** - 청소 상태 + 침대 배정 현황
3. **List View** - 예약 목록 (테이블)
4. **Events** - Channex 웹훅 실시간 피드

### 9.2 캘린더 탭

**표시 정보**:
- 층별/침대별 예약 현황
- 예약 바 (플랫폼별 색상)
- 가용성 행 (층별 남은 침대 수)
- 병합된 예약 시각화

**통계 카드**:
- 월간 예약율 (%)
- 80% 목표 달성 진행률
- 남은 예약 가능 침대-박수

### 9.3 침대 배정 탭

**표시 정보**:
- 각 침대의 물리 상태 (색상 코드)
- 예약 상태 (체크인/아웃 게스트)
- 청소 작업 타입
- 스태프 액션 버튼 (상태에 따라)

### 9.4 목록 뷰 탭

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

### 9.5 이벤트 피드 탭

**표시 정보**:
- 최근 Channex 웹훅 이벤트
- 이벤트 타입 (새 예약/수정/취소)
- 처리 결과 (성공/실패)
- 타임스탬프

---

## 10. 부록

### A. 날짜/시간 처리 규칙

#### A.1 핵심 원칙

| 구분 | 형식 | 타임존 | 예시 |
|------|------|--------|------|
| 비즈니스 날짜 | YYYY-MM-DD | KST (Asia/Seoul) | "2026-01-22" |
| 시스템 타임스탬프 | Unix Timestamp | UTC | 1737507600 |

#### A.2 비즈니스 날짜 (Business Dates)

**사용처**: checkInDate, checkOutDate, 청소 날짜, 세탁 날짜 등

**규칙**:
- DB에 TEXT(문자열)로 저장 (SQLite는 네이티브 DATE 타입 없음)
- ISO 8601 형식이라 문자열 비교로 정렬/범위 쿼리 가능
- API 송수신 시 "YYYY-MM-DD" 문자열 형식 유지
- Rails에서는 Date 객체로 자동 변환됨

**Rails 사용 예시**:
```ruby
# 문자열 → Date 변환
date = Date.parse("2026-01-22")

# Date → 문자열 변환
date.to_s  # => "2026-01-22"

# 범위 쿼리
Booking.where(check_in_date: Date.today..Date.today + 30.days)
```

#### A.3 시스템 타임스탬프 (System Timestamps)

**사용처**: created_at, updated_at, performed_at 등

**규칙**:
- DB에 TIMESTAMP 컬럼으로 저장 (Rails 기본)
- UTC 기준으로 저장
- 표시 시 KST로 변환

```ruby
# config/application.rb
config.time_zone = 'Seoul'
config.active_record.default_timezone = :utc
```

### B. 권한 체크 (Rails)

#### B.1 ApplicationController

**용도**: 컨트롤러에서 호텔 접근 권한 검증

```ruby
# app/controllers/application_controller.rb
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
    unless membership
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

#### B.2 역할 정의

```ruby
# app/models/hotel_member.rb
class HotelMember < ApplicationRecord
  belongs_to :user
  belongs_to :hotel

  enum role: {
    owner: 0,  # 모든 권한
    admin: 1,  # 팀 관리 제외
    staff: 2   # 조회 + 청소 작업만
  }
end
```

### C. 에러 처리 및 예외 케이스

#### C.1 예약 관리 에러 케이스

| 에러 코드 | 상황 | 사용자 메시지 | 처리 방법 |
|----------|------|-------------|----------|
| `INVALID_DATE_RANGE` | checkOutDate <= checkInDate | "체크아웃 날짜는 체크인 날짜 이후여야 합니다" | 날짜 재입력 요청 |
| `MISSING_REQUIRED_FIELD` | 필수 필드 누락 | "{필드명}을(를) 입력해주세요" | 필드별 인라인 에러 표시 |
| `BED_NOT_AVAILABLE` | 선택한 침대가 이미 점유됨 | "해당 침대는 선택한 기간에 이미 예약되어 있습니다" | 교환 제안 또는 다른 침대 선택 |
| `NO_BEDS_AVAILABLE` | 해당 성별 층에 가용 침대 없음 | "선택한 기간에 가용한 침대가 없습니다" | 날짜 변경 또는 다른 층 제안 |
| `BOOKING_NOT_FOUND` | 존재하지 않는 예약 ID | "예약을 찾을 수 없습니다" | 예약 목록으로 리다이렉트 |

#### C.2 청소 관리 에러 케이스

| 에러 코드 | 상황 | 사용자 메시지 | 처리 방법 |
|----------|------|-------------|----------|
| `INVALID_TRANSITION` | 잘못된 상태 전이 | "현재 상태에서 해당 작업을 수행할 수 없습니다" | 현재 상태 새로고침 |
| `BED_NOT_FOUND` | 존재하지 않는 침대 | "침대를 찾을 수 없습니다" | 페이지 새로고침 |
| `CONCURRENT_UPDATE` | 동시 수정 충돌 | "다른 스태프가 이미 상태를 변경했습니다" | 자동 새로고침 + 토스트 알림 |

#### C.3 Channex 연동 에러 케이스

| 에러 코드 | 상황 | 처리 방법 |
|----------|------|----------|
| `INVALID_PAYLOAD` | 웹훅 데이터 파싱 실패 | 원본 저장 + 수동 처리 대기열에 추가 |
| `HOTEL_NOT_FOUND` | property_id 매핑 실패 | 에러 로그 + 관리자 알림 |
| `ROOM_TYPE_NOT_MAPPED` | 룸타입 매핑 없음 | 예약 생성 (bedId=null) + 미배정 큐에 추가 |
| `API_TIMEOUT` | Channex API 타임아웃 | 재시도 (최대 3회) → 실패 시 대기열에 추가 |
| `RATE_LIMIT` | API 호출 한도 초과 | 지수 백오프 대기 후 재시도 |

#### C.4 인증/권한 에러 케이스

| 에러 코드 | HTTP 상태 | 상황 | 처리 방법 |
|----------|----------|------|----------|
| `UNAUTHENTICATED` | 401 | 로그인 안 됨 | 로그인 페이지로 리다이렉트 |
| `SESSION_EXPIRED` | 401 | 세션 만료 | 토스트 알림 + 로그인 페이지 |
| `FORBIDDEN` | 403 | 호텔 접근 권한 없음 | "접근 권한이 없습니다" + 호텔 선택 페이지 |
| `INSUFFICIENT_ROLE` | 403 | 역할 권한 부족 | "이 작업을 수행할 권한이 없습니다" |

### D. 성공 지표

#### PMS 지표
- 예약 처리 정확도 > 99%
- 채널 동기화 지연 < 5분
- 시스템 가용성 > 99.5%

#### 커뮤니케이션 모듈 지표

**Phase 1-2 (검증)**
- 컨설팅 루프 완료까지 평균 3회 이하 왕복

**Phase 3 (웹 UI)**
- 메시지 응답 시간 < 30분 (운영 시간 내)
- 에스컬레이션 건 누락 0건
- 자동 응답률 > 60% (L3 도달 시)
- 호스트 일평균 개입 시간 < 30분

**Phase 4 (Channex 연동)**
- 수동 복붙 제거, 완전 자동화
- End-to-end 응답 시간 < 5분 (자동 응답 건)

### E. 리스크 및 대응

| 리스크 | 영향 | 대응 |
|--------|------|------|
| GPT API 응답 지연 | 게스트 대기 시간 증가 | 타임아웃 설정 + 호스트 직접 입력 폴백 |
| Channex API 변경 | 연동 장애 | 어댑터 패턴으로 분리 |
| 자동 응답 품질 저하 | 게스트 불만 | L0부터 시작, 점진적 레벨 상승 |
| 호스트 앱 미사용 | HITL 지연 | 푸시 알림 강화 + 에스컬레이션 자동화 |

---

*위임(delegation)과 조율(orchestration)의 원칙: 직접 실행보다 AI에게 디지털 업무를, 사람에게 물리적 업무를 위임하되, 학습을 통해 위임 비율을 점진적으로 높인다.*
