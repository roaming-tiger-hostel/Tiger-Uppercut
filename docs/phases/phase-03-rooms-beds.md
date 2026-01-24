# Phase 3: Rooms & Beds (객실 & 침대 관리)

## 1. 개요

### 1.1 목표
호스텔의 객실과 침대 구조 관리. 층별/성별 구분, 침대 점수 시스템, Channex 룸타입 매핑 준비.

### 1.2 의존성
- Phase 2 (호텔/멀티테넌트) - `hotels` 테이블 필요

### 1.3 예상 작업량
- 모델: 3개 (Room, Bed, RoomMapping)
- 컨트롤러: 2개 (Rooms, Beds)
- 뷰: 5개
- 마이그레이션: 3개

---

## 2. 데이터 모델

### 2.1 rooms 테이블

```ruby
# db/migrate/xxx_create_rooms.rb
class CreateRooms < ActiveRecord::Migration[7.1]
  def change
    create_table :rooms do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.string :name, null: false
      t.integer :gender, null: false, default: 0
      t.integer :floor, null: false

      t.timestamps
    end

    add_index :rooms, [:hotel_id, :name], unique: true
    add_index :rooms, [:hotel_id, :floor]
  end
end
```

### 2.2 beds 테이블

```ruby
# db/migrate/xxx_create_beds.rb
class CreateBeds < ActiveRecord::Migration[7.1]
  def change
    create_table :beds do |t|
      t.references :room, null: false, foreign_key: true
      t.string :name, null: false
      t.string :position
      t.integer :score, null: false, default: 50

      t.timestamps
    end

    add_index :beds, [:room_id, :name], unique: true
  end
end
```

### 2.3 room_mappings 테이블 (Phase 8 대비)

```ruby
# db/migrate/xxx_create_room_mappings.rb
class CreateRoomMappings < ActiveRecord::Migration[7.1]
  def change
    create_table :room_mappings do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :room, null: false, foreign_key: true
      t.string :channex_room_type_id

      t.timestamps
    end

    add_index :room_mappings, :channex_room_type_id
    add_index :room_mappings, [:hotel_id, :room_id], unique: true
  end
end
```

### 2.4 필드 상세

#### rooms 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK | 객실 ID |
| `hotel_id` | uuid | FK(hotels), NOT NULL | 호텔 FK |
| `name` | string(100) | NOT NULL, UNIQUE(per hotel) | 객실명 (예: "3층 여성") |
| `gender` | integer(enum) | NOT NULL, default: 0 | 0=mixed, 1=male, 2=female |
| `floor` | integer | NOT NULL | 층수 (1, 2, 3...) |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

#### beds 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK | 침대 ID |
| `room_id` | bigint | FK(rooms), NOT NULL | 객실 FK |
| `name` | string(20) | NOT NULL, UNIQUE(per room) | 침대명 (예: "301A") |
| `position` | string(10) | nullable | 위치 코드 (TL/TR/BL/BR 등) |
| `score` | integer | NOT NULL, default: 50 | 침대 선호도 점수 (0~100) |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

---

## 3. Model 구현

### 3.1 Room Model

```ruby
# app/models/room.rb
class Room < ApplicationRecord
  belongs_to :hotel
  has_many :beds, dependent: :destroy
  has_one :room_mapping, dependent: :destroy
  has_many :bookings, through: :beds

  enum gender: { mixed: 0, male: 1, female: 2 }

  validates :name, presence: true,
                   length: { maximum: 100 },
                   uniqueness: { scope: :hotel_id }
  validates :floor, presence: true,
                    numericality: { only_integer: true, greater_than: 0 }
  validates :gender, presence: true

  scope :by_floor, -> { order(:floor, :name) }
  scope :by_gender, ->(gender) { where(gender: gender) }

  def bed_count
    beds.count
  end

  def available_beds_count(check_in, check_out)
    beds.count - occupied_beds_count(check_in, check_out)
  end

  def occupied_beds_count(check_in, check_out)
    beds.joins(:bookings)
        .where("bookings.check_in_date < ? AND bookings.check_out_date > ?", check_out, check_in)
        .distinct
        .count
  end

  def has_active_bookings?
    bookings.where("check_out_date > ?", Date.current).exists?
  end
end
```

### 3.2 Bed Model

```ruby
# app/models/bed.rb
class Bed < ApplicationRecord
  belongs_to :room
  has_one :hotel, through: :room
  has_many :bookings, dependent: :restrict_with_error
  has_many :bed_states, dependent: :destroy
  has_many :cleaning_tasks, dependent: :destroy

  validates :name, presence: true,
                   length: { maximum: 20 },
                   uniqueness: { scope: :room_id }
  validates :score, presence: true,
                    numericality: { only_integer: true, in: 0..100 }
  validates :position, length: { maximum: 10 }, allow_blank: true

  # 위치 코드 설명
  # T = Top (상단 침대), B = Bottom (하단 침대)
  # L = Left, R = Right, C = Center
  # 예: TL = Top Left, BR = Bottom Right
  VALID_POSITIONS = %w[TL TR BL BR TC BC L R T B].freeze

  validate :valid_position_format

  scope :by_score, ->(direction = :desc) { order(score: direction) }
  scope :available_for_dates, ->(check_in, check_out) {
    where.not(id: Booking.where("check_in_date < ? AND check_out_date > ?", check_out, check_in).select(:bed_id))
  }

  delegate :gender, :floor, to: :room
  delegate :hotel_id, to: :room

  def available?(check_in, check_out, exclude_booking_id: nil)
    query = bookings.where("check_in_date < ? AND check_out_date > ?", check_out, check_in)
    query = query.where.not(id: exclude_booking_id) if exclude_booking_id
    !query.exists?
  end

  def is_top_bunk?
    position&.start_with?('T')
  end

  def is_bottom_bunk?
    position&.start_with?('B')
  end

  def display_name
    "#{room.name} - #{name}"
  end

  private

  def valid_position_format
    return if position.blank?
    return if VALID_POSITIONS.include?(position.upcase)

    errors.add(:position, "올바른 위치 코드가 아닙니다 (#{VALID_POSITIONS.join(', ')})")
  end
end
```

### 3.3 RoomMapping Model

```ruby
# app/models/room_mapping.rb
class RoomMapping < ApplicationRecord
  belongs_to :hotel
  belongs_to :room

  validates :room_id, uniqueness: { scope: :hotel_id }
  validate :room_belongs_to_hotel

  private

  def room_belongs_to_hotel
    return if room&.hotel_id == hotel_id

    errors.add(:room, "객실이 해당 호텔에 속하지 않습니다")
  end
end
```

---

## 4. 침대 점수 시스템

### 4.1 점수 기준 가이드라인

| 조건 | 권장 점수 | 설명 |
|------|----------|------|
| 창가 위치 | +40 | 자연광, 환기 |
| 개인 콘센트 | +30 | 충전 편의 |
| 하단 침대 | +20 | 이동 편의 |
| 화장실 근처 | +10 | 접근성 |
| 입구 근처 | -10 | 소음 |
| 환기 불량 | -20 | 불편함 |

**기본값**: 50점

**점수 범위**: 0 ~ 100

### 4.2 점수 활용

```ruby
# 자동 침대 배정 시
# 높은 guest_value → 높은 bed_score 침대
# 낮은 guest_value → 낮은 bed_score 침대

def assign_best_available_bed(beds, guest_value)
  sorted_beds = beds.sort_by(&:score).reverse
  # 가치가 높은 게스트에게 높은 점수 침대 우선 배정
end
```

---

## 5. API 엔드포인트

### 5.1 객실 CRUD

#### GET /rooms
객실 목록 조회 (층별 그룹화)

**Response**: HTML 또는 JSON
```json
{
  "rooms": [
    {
      "floor": 3,
      "rooms": [
        {
          "id": 1,
          "name": "3층 여성",
          "gender": "female",
          "floor": 3,
          "bed_count": 8,
          "beds": [
            { "id": 1, "name": "301A", "position": "TL", "score": 70 },
            { "id": 2, "name": "301B", "position": "BL", "score": 90 }
          ]
        }
      ]
    }
  ]
}
```

---

#### GET /rooms/new
객실 생성 폼

---

#### POST /rooms
객실 생성

**Request Body**:
```json
{
  "room": {
    "name": "3층 여성",
    "gender": "female",
    "floor": 3
  }
}
```

**Success Response (302 Redirect)**:
- `/rooms`로 리다이렉트

---

#### GET /rooms/:id/edit
객실 수정 폼

---

#### PATCH /rooms/:id
객실 수정

**Request Body**:
```json
{
  "room": {
    "name": "3층 여성 (수정)",
    "gender": "female",
    "floor": 3
  }
}
```

---

#### DELETE /rooms/:id
객실 삭제

**Validation**:
- 활성 예약이 있는 침대가 포함된 경우 삭제 불가

**Error Response (422)**:
```json
{
  "error": "활성 예약이 있는 객실은 삭제할 수 없습니다"
}
```

---

### 5.2 침대 CRUD

#### GET /rooms/:room_id/beds
침대 목록 (특정 객실)

---

#### POST /rooms/:room_id/beds
침대 생성

**Request Body**:
```json
{
  "bed": {
    "name": "301A",
    "position": "TL",
    "score": 70
  }
}
```

---

#### PATCH /beds/:id
침대 수정

**Request Body**:
```json
{
  "bed": {
    "name": "301A",
    "position": "BL",
    "score": 90
  }
}
```

---

#### DELETE /beds/:id
침대 삭제

**Validation**:
- 활성 예약이 있는 경우 삭제 불가

---

### 5.3 구조 조회

#### GET /rooms/structure
층별/성별 그룹화된 전체 구조

**Response**:
```json
{
  "structure": {
    "3": {
      "female": [
        { "room_id": 1, "room_name": "301", "beds": [...] },
        { "room_id": 2, "room_name": "302", "beds": [...] }
      ]
    },
    "4": {
      "male": [
        { "room_id": 3, "room_name": "401", "beds": [...] }
      ]
    }
  },
  "summary": {
    "total_rooms": 4,
    "total_beds": 32,
    "by_gender": { "male": 16, "female": 16, "mixed": 0 }
  }
}
```

---

## 6. 컨트롤러 구현

### 6.1 RoomsController

```ruby
# app/controllers/rooms_controller.rb
class RoomsController < ApplicationController
  before_action :require_admin_or_owner, except: [:index, :show, :structure]
  before_action :set_room, only: [:show, :edit, :update, :destroy]

  def index
    @rooms = current_hotel.rooms
                          .includes(:beds)
                          .order(:floor, :name)
                          .group_by(&:floor)
  end

  def structure
    @structure = build_structure
    respond_to do |format|
      format.html
      format.json { render json: @structure }
    end
  end

  def new
    @room = current_hotel.rooms.build
  end

  def create
    @room = current_hotel.rooms.build(room_params)

    if @room.save
      redirect_to rooms_path, notice: "객실이 생성되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @room.update(room_params)
      redirect_to rooms_path, notice: "객실이 수정되었습니다"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @room.has_active_bookings?
      redirect_to rooms_path, alert: "활성 예약이 있는 객실은 삭제할 수 없습니다"
    else
      @room.destroy
      redirect_to rooms_path, notice: "객실이 삭제되었습니다"
    end
  end

  private

  def set_room
    @room = current_hotel.rooms.find(params[:id])
  end

  def room_params
    params.require(:room).permit(:name, :gender, :floor)
  end

  def build_structure
    rooms = current_hotel.rooms.includes(:beds).order(:floor, :name)

    structure = rooms.group_by(&:floor).transform_values do |floor_rooms|
      floor_rooms.group_by(&:gender).transform_values do |gender_rooms|
        gender_rooms.map do |room|
          {
            room_id: room.id,
            room_name: room.name,
            beds: room.beds.order(:name).map do |bed|
              {
                id: bed.id,
                name: bed.name,
                position: bed.position,
                score: bed.score
              }
            end
          }
        end
      end
    end

    {
      structure: structure,
      summary: {
        total_rooms: rooms.count,
        total_beds: rooms.sum { |r| r.beds.size },
        by_gender: rooms.group_by(&:gender).transform_values { |r| r.sum { |room| room.beds.size } }
      }
    }
  end
end
```

### 6.2 BedsController

```ruby
# app/controllers/beds_controller.rb
class BedsController < ApplicationController
  before_action :require_admin_or_owner, except: [:index, :show]
  before_action :set_room, only: [:index, :create]
  before_action :set_bed, only: [:show, :edit, :update, :destroy]

  def index
    @beds = @room.beds.order(:name)
  end

  def create
    @bed = @room.beds.build(bed_params)

    if @bed.save
      redirect_to room_beds_path(@room), notice: "침대가 추가되었습니다"
    else
      @beds = @room.beds.order(:name)
      render :index, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @bed.update(bed_params)
      redirect_to room_beds_path(@bed.room), notice: "침대가 수정되었습니다"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @bed.bookings.where("check_out_date > ?", Date.current).exists?
      redirect_to room_beds_path(@bed.room), alert: "활성 예약이 있는 침대는 삭제할 수 없습니다"
    else
      room = @bed.room
      @bed.destroy
      redirect_to room_beds_path(room), notice: "침대가 삭제되었습니다"
    end
  end

  private

  def set_room
    @room = current_hotel.rooms.find(params[:room_id])
  end

  def set_bed
    @bed = Bed.joins(:room).where(rooms: { hotel_id: current_hotel.id }).find(params[:id])
  end

  def bed_params
    params.require(:bed).permit(:name, :position, :score)
  end
end
```

---

## 7. 라우팅

```ruby
# config/routes.rb
Rails.application.routes.draw do
  resources :rooms do
    collection do
      get :structure
    end
    resources :beds, only: [:index, :create]
  end

  resources :beds, only: [:show, :edit, :update, :destroy]
end
```

---

## 8. 뷰 컴포넌트

### 8.1 객실/침대 트리 뷰 (rooms/index.html.erb)

**레이아웃**:
```erb
<div class="rooms-tree">
  <% @rooms.each do |floor, floor_rooms| %>
    <div class="floor-section">
      <h2 class="floor-header"><%= floor %>층</h2>

      <% floor_rooms.group_by(&:gender).each do |gender, gender_rooms| %>
        <div class="gender-section">
          <h3 class="gender-badge gender-<%= gender %>">
            <%= gender_label(gender) %>
          </h3>

          <div class="rooms-grid">
            <% gender_rooms.each do |room| %>
              <div class="room-card">
                <div class="room-header">
                  <span class="room-name"><%= room.name %></span>
                  <span class="bed-count"><%= room.beds.count %>침대</span>
                  <%= link_to "수정", edit_room_path(room), class: "btn-sm" %>
                </div>

                <div class="beds-grid">
                  <% room.beds.order(:name).each do |bed| %>
                    <div class="bed-item" data-score="<%= bed.score %>">
                      <span class="bed-name"><%= bed.name %></span>
                      <span class="bed-position"><%= bed.position %></span>
                      <span class="bed-score"><%= bed.score %>점</span>
                    </div>
                  <% end %>
                </div>
              </div>
            <% end %>
          </div>
        </div>
      <% end %>
    </div>
  <% end %>
</div>
```

### 8.2 객실 생성/수정 폼

**필드**:
- 객실명 (text, required)
- 성별 구분 (select: mixed/male/female)
- 층수 (number, required, min: 1)

### 8.3 침대 생성/수정 폼

**필드**:
- 침대명 (text, required, 예: "301A")
- 위치 코드 (select: TL/TR/BL/BR/T/B 등)
- 점수 (range: 0-100, default: 50)

### 8.4 침대 점수 시각화

```erb
<!-- 점수에 따른 색상 그라데이션 -->
<style>
  .bed-item[data-score="100"] { background: #22c55e; }
  .bed-item[data-score="90"] { background: #4ade80; }
  .bed-item[data-score="80"] { background: #86efac; }
  .bed-item[data-score="70"] { background: #bbf7d0; }
  .bed-item[data-score="60"] { background: #dcfce7; }
  .bed-item[data-score="50"] { background: #f0fdf4; }
  .bed-item[data-score="40"] { background: #fef3c7; }
  .bed-item[data-score="30"] { background: #fde68a; }
  .bed-item[data-score="20"] { background: #fcd34d; }
  .bed-item[data-score="10"] { background: #fbbf24; }
</style>
```

---

## 9. 헬퍼 메서드

```ruby
# app/helpers/rooms_helper.rb
module RoomsHelper
  def gender_label(gender)
    case gender.to_s
    when 'male' then '남성 전용'
    when 'female' then '여성 전용'
    when 'mixed' then '혼성'
    else gender
    end
  end

  def gender_badge_class(gender)
    case gender.to_s
    when 'male' then 'badge-blue'
    when 'female' then 'badge-pink'
    when 'mixed' then 'badge-gray'
    end
  end

  def position_label(position)
    return '-' if position.blank?

    labels = {
      'TL' => '상단 좌측',
      'TR' => '상단 우측',
      'BL' => '하단 좌측',
      'BR' => '하단 우측',
      'T' => '상단',
      'B' => '하단'
    }
    labels[position.upcase] || position
  end
end
```

---

## 10. 테스트 시나리오

### 10.1 객실 CRUD 테스트

```ruby
# test/controllers/rooms_controller_test.rb

test "lists rooms grouped by floor" do
  sign_in_as_admin
  room1 = create_room(floor: 3, name: "301")
  room2 = create_room(floor: 3, name: "302")
  room3 = create_room(floor: 4, name: "401")

  get rooms_path

  assert_response :success
  assert_select ".floor-section", count: 2
end

test "creates room" do
  sign_in_as_admin

  assert_difference "Room.count", 1 do
    post rooms_path, params: {
      room: { name: "새 객실", gender: "female", floor: 3 }
    }
  end

  room = Room.last
  assert_equal @hotel.id, room.hotel_id
end

test "prevents duplicate room name in same hotel" do
  sign_in_as_admin
  create_room(name: "301")

  assert_no_difference "Room.count" do
    post rooms_path, params: {
      room: { name: "301", gender: "male", floor: 3 }
    }
  end
  assert_response :unprocessable_entity
end

test "prevents deletion of room with active bookings" do
  sign_in_as_admin
  room = create_room_with_bed
  create_booking(bed: room.beds.first, check_out: Date.tomorrow)

  assert_no_difference "Room.count" do
    delete room_path(room)
  end
  assert_redirected_to rooms_path
end
```

### 10.2 침대 CRUD 테스트

```ruby
# test/controllers/beds_controller_test.rb

test "creates bed" do
  sign_in_as_admin
  room = create_room

  assert_difference "Bed.count", 1 do
    post room_beds_path(room), params: {
      bed: { name: "301A", position: "TL", score: 80 }
    }
  end
end

test "validates score range" do
  sign_in_as_admin
  room = create_room

  assert_no_difference "Bed.count" do
    post room_beds_path(room), params: {
      bed: { name: "301A", score: 150 }  # Invalid: > 100
    }
  end
  assert_response :unprocessable_entity
end

test "prevents deletion of bed with active booking" do
  sign_in_as_admin
  room = create_room
  bed = room.beds.create!(name: "301A", score: 50)
  create_booking(bed: bed, check_out: Date.tomorrow)

  assert_no_difference "Bed.count" do
    delete bed_path(bed)
  end
end
```

### 10.3 구조 조회 테스트

```ruby
test "structure endpoint returns grouped data" do
  sign_in_as_admin
  room1 = create_room(floor: 3, gender: "female")
  room1.beds.create!(name: "301A", score: 50)
  room2 = create_room(floor: 4, gender: "male")
  room2.beds.create!(name: "401A", score: 50)

  get structure_rooms_path(format: :json)

  json = JSON.parse(response.body)
  assert_equal 2, json["summary"]["total_rooms"]
  assert_equal 2, json["summary"]["total_beds"]
end
```

### 10.4 권한 테스트

```ruby
test "staff cannot create room" do
  sign_in_as_staff

  assert_no_difference "Room.count" do
    post rooms_path, params: {
      room: { name: "새 객실", gender: "female", floor: 3 }
    }
  end
  assert_redirected_to root_path
end

test "staff can view rooms" do
  sign_in_as_staff
  create_room

  get rooms_path

  assert_response :success
end
```

---

## 11. 에러 처리

| 에러 상황 | HTTP Status | 메시지 |
|----------|-------------|--------|
| 객실명 중복 | 422 | "이미 존재하는 객실명입니다" |
| 층수 누락 | 422 | "층수를 입력해주세요" |
| 침대명 중복 | 422 | "이미 존재하는 침대명입니다" |
| 점수 범위 초과 | 422 | "점수는 0~100 사이여야 합니다" |
| 위치 코드 오류 | 422 | "올바른 위치 코드가 아닙니다" |
| 활성 예약 있음 | 422 | "활성 예약이 있어 삭제할 수 없습니다" |

---

## 12. 객실/침대 구조 예시

```
3층 (여성 전용) - Room gender: female
├── 객실 301 (Room ID: 1)
│   ├── 301A (TL, score: 60) - 상단 좌측
│   ├── 301B (BL, score: 80) - 하단 좌측
│   ├── 301C (TR, score: 60) - 상단 우측
│   └── 301D (BR, score: 80) - 하단 우측
├── 객실 302 (Room ID: 2)
│   ├── 302A (TL, score: 70) - 상단 좌측 (창가)
│   ├── 302B (BL, score: 90) - 하단 좌측 (창가)
│   ├── 302C (TR, score: 60) - 상단 우측
│   └── 302D (BR, score: 80) - 하단 우측
└── ...

4층 (남성 전용) - Room gender: male
├── 객실 401 (Room ID: 5)
│   ├── 401A (TL, score: 60)
│   └── ...
└── ...
```

---

## 13. 완료 조건 (Checklist)

- [ ] rooms 테이블 마이그레이션 생성 및 적용
- [ ] beds 테이블 마이그레이션 생성 및 적용
- [ ] room_mappings 테이블 마이그레이션 생성 및 적용
- [ ] Room 모델 구현 (enum, validation, scope)
- [ ] Bed 모델 구현 (validation, scope, availability 메서드)
- [ ] RoomMapping 모델 구현
- [ ] RoomsController 구현
- [ ] BedsController 구현
- [ ] 라우팅 설정
- [ ] 객실 목록 트리 뷰 구현
- [ ] 객실 생성/수정 폼 구현
- [ ] 침대 생성/수정 폼 구현
- [ ] 침대 점수 시각화 구현
- [ ] 층별/성별 그룹화 정상 동작 확인
- [ ] 예약 있는 침대/객실 삭제 차단 확인
- [ ] hotel_id로 데이터 격리 확인
- [ ] 권한별 접근 제어 확인
- [ ] 모든 테스트 케이스 통과

---

## 14. 다음 Phase 연결

Phase 3 완료 후:
- Phase 4에서 `bookings` 테이블이 `beds.id`를 FK로 참조
- `Bed#available?` 메서드가 예약 시스템에서 사용됨
- Phase 8에서 `room_mappings` 테이블이 Channex 연동에 사용됨
