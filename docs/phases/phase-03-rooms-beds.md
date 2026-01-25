# Phase 3: Rooms & Beds - 5 Steps

> 호스텔의 객실과 침대 구조 관리: 층별/성별 구분, 침대 점수 시스템

## 개요

### 목표
- 객실 CRUD (층별/성별 구분)
- 침대 관리 (점수 시스템)
- Channex 룸타입 매핑 준비

### 침대 점수 시스템

| 조건 | 권장 점수 | 설명 |
|------|----------|------|
| 창가 위치 | +40 | 자연광, 환기 |
| 개인 콘센트 | +30 | 충전 편의 |
| 하단 침대 | +20 | 이동 편의 |
| 화장실 근처 | +10 | 접근성 |
| 입구 근처 | -10 | 소음 |
| 환기 불량 | -20 | 불편함 |

**기본값**: 50점, **범위**: 0~100

### 의존성
- Phase 2 (호텔/멀티테넌트) - `hotels` 테이블 필요

### 예상 작업량
- 모델: 3개 (Room, Bed, RoomMapping)
- 컨트롤러: 2개 (Rooms, Beds)
- 뷰: 5개
- 마이그레이션: 3개

---

## Step 3.1: Database Schema
**Branch**: `feat/phase-3-step-1-db`

### 작업 내용
- [ ] rooms 테이블 마이그레이션 생성
- [ ] beds 테이블 마이그레이션 생성
- [ ] room_mappings 테이블 마이그레이션 생성 (Phase 8 대비)
- [ ] 데이터베이스 마이그레이션 실행

### rooms 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_rooms.rb
class CreateRooms < ActiveRecord::Migration[8.0]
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

### beds 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_beds.rb
class CreateBeds < ActiveRecord::Migration[8.0]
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

### room_mappings 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_room_mappings.rb
class CreateRoomMappings < ActiveRecord::Migration[8.0]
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

### Commit Message
```
feat: add rooms, beds, and room_mappings tables
```

---

## Step 3.2: Models
**Branch**: `feat/phase-3-step-2-models`

### 작업 내용
- [ ] Room 모델 구현 (enum, validation, scope)
- [ ] Bed 모델 구현 (validation, availability 메서드)
- [ ] RoomMapping 모델 구현
- [ ] 모델 테스트 작성

### Room 모델

```ruby
# app/models/room.rb
class Room < ApplicationRecord
  belongs_to :hotel
  has_many :beds, dependent: :destroy
  has_one :room_mapping, dependent: :destroy
  has_many :bookings, through: :beds

  enum :gender, { mixed: 0, male: 1, female: 2 }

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

### Bed 모델

```ruby
# app/models/bed.rb
class Bed < ApplicationRecord
  belongs_to :room
  has_one :hotel, through: :room
  has_many :bookings, dependent: :restrict_with_error

  validates :name, presence: true,
                   length: { maximum: 20 },
                   uniqueness: { scope: :room_id }
  validates :score, presence: true,
                    numericality: { only_integer: true, in: 0..100 }
  validates :position, length: { maximum: 10 }, allow_blank: true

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

### RoomMapping 모델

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

### Commit Message
```
feat: add Room, Bed, and RoomMapping models
```

---

## Step 3.3: Controllers
**Branch**: `feat/phase-3-step-3-controllers`

### 작업 내용
- [ ] RoomsController 구현
- [ ] BedsController 구현
- [ ] 라우팅 설정

### RoomsController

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
            beds: room.beds.order(:name).map { |bed| { id: bed.id, name: bed.name, position: bed.position, score: bed.score } }
          }
        end
      end
    end

    { structure: structure, summary: { total_rooms: rooms.count, total_beds: rooms.sum { |r| r.beds.size } } }
  end
end
```

### BedsController

```ruby
# app/controllers/beds_controller.rb
class BedsController < ApplicationController
  before_action :require_admin_or_owner, except: [:index, :show]
  before_action :set_room, only: [:index, :create]
  before_action :set_bed, only: [:show, :edit, :update, :destroy]

  def index
    @beds = @room.beds.order(:name)
    @new_bed = @room.beds.build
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

### 라우팅

```ruby
# config/routes.rb (추가)
resources :rooms do
  collection do
    get :structure
  end
  resources :beds, only: [:index, :create]
end

resources :beds, only: [:show, :edit, :update, :destroy]
```

### Commit Message
```
feat: add rooms and beds controllers
```

---

## Step 3.4: Views
**Branch**: `feat/phase-3-step-4-views`

### 작업 내용
- [ ] 객실 목록 트리 뷰
- [ ] 객실 생성/수정 폼
- [ ] 침대 목록/생성 폼
- [ ] 침대 수정 폼
- [ ] 구조 뷰 (structure)

### 객실 목록 (rooms/index.html.erb)

```erb
<div class="max-w-6xl mx-auto py-8 px-4">
  <div class="flex justify-between items-center mb-8">
    <h1 class="text-3xl font-bold">객실 관리</h1>
    <%= link_to "객실 추가", new_room_path, class: "btn-primary" %>
  </div>

  <% @rooms.each do |floor, floor_rooms| %>
    <div class="mb-8">
      <h2 class="text-xl font-semibold mb-4"><%= floor %>층</h2>

      <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
        <% floor_rooms.each do |room| %>
          <div class="bg-white rounded-lg shadow p-4">
            <div class="flex justify-between items-start mb-3">
              <div>
                <h3 class="font-medium"><%= room.name %></h3>
                <span class="text-sm px-2 py-1 rounded-full
                  <%= case room.gender
                      when 'male' then 'bg-blue-100 text-blue-800'
                      when 'female' then 'bg-pink-100 text-pink-800'
                      else 'bg-gray-100 text-gray-800'
                      end %>">
                  <%= gender_label(room.gender) %>
                </span>
              </div>
              <div class="flex space-x-2">
                <%= link_to "수정", edit_room_path(room), class: "text-sm text-gray-500" %>
                <%= link_to "침대", room_beds_path(room), class: "text-sm text-indigo-600" %>
              </div>
            </div>

            <div class="flex flex-wrap gap-1">
              <% room.beds.order(:name).each do |bed| %>
                <div class="text-xs px-2 py-1 rounded bg-gray-100" title="점수: <%= bed.score %>">
                  <%= bed.name %>
                </div>
              <% end %>
            </div>
            <p class="text-sm text-gray-500 mt-2"><%= room.beds.count %>개 침대</p>
          </div>
        <% end %>
      </div>
    </div>
  <% end %>
</div>
```

### 헬퍼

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

  def position_label(position)
    return '-' if position.blank?
    labels = { 'TL' => '상단 좌측', 'TR' => '상단 우측', 'BL' => '하단 좌측', 'BR' => '하단 우측', 'T' => '상단', 'B' => '하단' }
    labels[position.upcase] || position
  end
end
```

### Commit Message
```
feat: add room and bed management views
```

---

## Step 3.5: Seed & Tests
**Branch**: `feat/phase-3-step-5-tests`

### 작업 내용
- [ ] 시드 데이터 작성
- [ ] 모델 테스트 작성
- [ ] 컨트롤러 테스트 작성
- [ ] 전체 테스트 실행

### 시드 데이터

```ruby
# db/seeds.rb (추가)
# 개발용 샘플 데이터
if Rails.env.development?
  hotel = Hotel.first

  if hotel
    # 3층 여성 전용
    room_3f = hotel.rooms.create!(name: "3층 여성", gender: :female, floor: 3)
    %w[301A 301B 301C 301D].each_with_index do |name, i|
      room_3f.beds.create!(name: name, position: i < 2 ? 'TL' : 'BL', score: 50 + (i * 10))
    end

    # 4층 남성 전용
    room_4m = hotel.rooms.create!(name: "4층 남성", gender: :male, floor: 4)
    %w[401A 401B 401C 401D].each_with_index do |name, i|
      room_4m.beds.create!(name: name, position: i < 2 ? 'TR' : 'BR', score: 60 + (i * 5))
    end

    # 5층 혼성
    room_5x = hotel.rooms.create!(name: "5층 혼성", gender: :mixed, floor: 5)
    %w[501A 501B].each_with_index do |name, i|
      room_5x.beds.create!(name: name, position: i.even? ? 'T' : 'B', score: 70)
    end
  end
end
```

### 테스트

```ruby
# test/models/room_test.rb
require "test_helper"

class RoomTest < ActiveSupport::TestCase
  setup do
    @hotel = Hotel.create!(name: "Test", slug: "test-#{SecureRandom.hex(4)}", timezone: "Asia/Seoul", currency: "KRW")
  end

  test "valid room" do
    room = @hotel.rooms.build(name: "301", gender: :female, floor: 3)
    assert room.valid?
  end

  test "requires unique name per hotel" do
    @hotel.rooms.create!(name: "301", gender: :female, floor: 3)
    duplicate = @hotel.rooms.build(name: "301", gender: :male, floor: 4)
    assert_not duplicate.valid?
  end

  test "floor must be positive" do
    room = @hotel.rooms.build(name: "B1", gender: :mixed, floor: -1)
    assert_not room.valid?
  end
end
```

```ruby
# test/models/bed_test.rb
require "test_helper"

class BedTest < ActiveSupport::TestCase
  setup do
    hotel = Hotel.create!(name: "Test", slug: "test-#{SecureRandom.hex(4)}", timezone: "Asia/Seoul", currency: "KRW")
    @room = hotel.rooms.create!(name: "301", gender: :female, floor: 3)
  end

  test "valid bed" do
    bed = @room.beds.build(name: "301A", score: 50)
    assert bed.valid?
  end

  test "score must be 0-100" do
    bed = @room.beds.build(name: "301A", score: 150)
    assert_not bed.valid?
  end

  test "validates position format" do
    bed = @room.beds.build(name: "301A", score: 50, position: "INVALID")
    assert_not bed.valid?
  end
end
```

### Commit Message
```
feat: complete Phase 3 with seeds and tests
```

---

## Phase 3 완료 체크리스트

- [ ] rooms 테이블 마이그레이션
- [ ] beds 테이블 마이그레이션
- [ ] room_mappings 테이블 마이그레이션
- [ ] Room 모델 구현
- [ ] Bed 모델 구현
- [ ] RoomMapping 모델 구현
- [ ] RoomsController 구현
- [ ] BedsController 구현
- [ ] 객실 목록 트리 뷰
- [ ] 침대 점수 시각화
- [ ] 활성 예약 있는 객실/침대 삭제 차단
- [ ] 모든 테스트 통과

---

## 다음 Phase 연결

Phase 3 완료 후:
- Phase 4에서 `bookings` 테이블이 `beds.id`를 FK로 참조
- `Bed#available?` 메서드가 예약 시스템에서 사용됨
- Phase 8에서 `room_mappings` 테이블이 Channex 연동에 사용됨
