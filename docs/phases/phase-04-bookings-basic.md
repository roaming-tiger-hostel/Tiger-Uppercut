# Phase 4: Bookings Basic (예약 기본)

## 1. 개요

### 1.1 목표
예약 CRUD, 직접 예약 생성, 캘린더 뷰, 침대 그리드 선택기, 미배정 예약 큐 구현.

### 1.2 의존성
- Phase 3 (객실/침대) - `beds` 테이블 필요

### 1.3 예상 작업량
- 모델: 1개 (Booking)
- 컨트롤러: 1개 (Bookings)
- 뷰: 7개
- 마이그레이션: 1개
- Stimulus 컨트롤러: 3개

---

## 2. 데이터 모델

### 2.1 bookings 테이블

```ruby
# db/migrate/xxx_create_bookings.rb
class CreateBookings < ActiveRecord::Migration[7.1]
  def change
    create_table :bookings do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :bed, foreign_key: true  # nullable (미배정 가능)

      # 날짜
      t.date :check_in_date, null: false
      t.date :check_out_date, null: false
      t.string :arrival_hour  # "HH:MM" 형식

      # 게스트 정보
      t.integer :gender, null: false
      t.string :guest_name, null: false
      t.string :guest_surname
      t.string :guest_email
      t.string :guest_phone
      t.string :guest_country

      # 예약 정보
      t.string :platform, null: false, default: 'direct'
      t.integer :occupancy_adults, null: false, default: 1
      t.integer :occupancy_children, null: false, default: 0

      # 가격
      t.integer :total_price  # 원화 (센트 단위 아님)
      t.string :currency, null: false, default: 'KRW'

      # 기타
      t.text :notes

      t.timestamps
    end

    add_index :bookings, :check_in_date
    add_index :bookings, :check_out_date
    add_index :bookings, [:hotel_id, :check_in_date]
    add_index :bookings, [:bed_id, :check_in_date, :check_out_date]
    add_index :bookings, :platform
  end
end
```

### 2.2 필드 상세

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK | 예약 ID |
| `hotel_id` | uuid | FK, NOT NULL | 호텔 FK |
| `bed_id` | bigint | FK, nullable | 침대 FK (미배정 시 null) |
| `check_in_date` | date | NOT NULL | 체크인 날짜 |
| `check_out_date` | date | NOT NULL | 체크아웃 날짜 |
| `arrival_hour` | string(5) | nullable | 도착 예정 시간 ("HH:MM") |
| `gender` | integer(enum) | NOT NULL | 0=mixed, 1=male, 2=female |
| `guest_name` | string(100) | NOT NULL | 게스트 이름 |
| `guest_surname` | string(100) | nullable | 게스트 성 |
| `guest_email` | string(255) | nullable | 이메일 |
| `guest_phone` | string(20) | nullable | 연락처 |
| `guest_country` | string(2) | nullable | 국가 코드 (ISO 3166-1 alpha-2) |
| `platform` | string(50) | NOT NULL, default: 'direct' | 예약 플랫폼 |
| `occupancy_adults` | integer | NOT NULL, default: 1 | 성인 인원 |
| `occupancy_children` | integer | NOT NULL, default: 0 | 아동 인원 |
| `total_price` | integer | nullable | 총 가격 (원화) |
| `currency` | string(3) | NOT NULL, default: 'KRW' | 통화 |
| `notes` | text | nullable | 특별 요청사항 |

---

## 3. Model 구현

### 3.1 Booking Model

```ruby
# app/models/booking.rb
class Booking < ApplicationRecord
  belongs_to :hotel
  belongs_to :bed, optional: true
  has_one :room, through: :bed

  enum gender: { mixed: 0, male: 1, female: 2 }

  # 지원 플랫폼
  PLATFORMS = %w[direct airbnb hostelworld booking agoda expedia other].freeze

  validates :check_in_date, presence: true
  validates :check_out_date, presence: true
  validates :guest_name, presence: true, length: { maximum: 100 }
  validates :gender, presence: true
  validates :platform, presence: true, inclusion: { in: PLATFORMS }
  validates :occupancy_adults, numericality: { only_integer: true, greater_than: 0 }
  validates :occupancy_children, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :total_price, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :arrival_hour, format: { with: /\A([01]?[0-9]|2[0-3]):[0-5][0-9]\z/ }, allow_blank: true

  validate :check_out_after_check_in
  validate :bed_availability, if: :bed_id_changed?
  validate :bed_gender_match, if: :bed_id

  # Scopes
  scope :active, -> { where("check_out_date > ?", Date.current) }
  scope :assigned, -> { where.not(bed_id: nil) }
  scope :unassigned, -> { where(bed_id: nil) }
  scope :for_date_range, ->(start_date, end_date) {
    where("check_in_date < ? AND check_out_date > ?", end_date, start_date)
  }
  scope :by_platform, ->(platform) { where(platform: platform) }
  scope :checking_in_on, ->(date) { where(check_in_date: date) }
  scope :checking_out_on, ->(date) { where(check_out_date: date) }

  # 숙박 일수
  def nights
    (check_out_date - check_in_date).to_i
  end

  # 1박 평균 가격
  def average_nightly_rate
    return nil unless total_price && nights > 0
    total_price / nights
  end

  # 게스트 풀네임
  def guest_full_name
    [guest_name, guest_surname].compact.join(' ')
  end

  # 미배정 여부
  def unassigned?
    bed_id.nil?
  end

  # 오늘 체크인 여부
  def checking_in_today?
    check_in_date == Date.current
  end

  # 오늘 체크아웃 여부
  def checking_out_today?
    check_out_date == Date.current
  end

  # 현재 투숙 중 여부
  def currently_staying?
    check_in_date <= Date.current && check_out_date > Date.current
  end

  private

  def check_out_after_check_in
    return unless check_in_date && check_out_date

    if check_out_date <= check_in_date
      errors.add(:check_out_date, "체크아웃 날짜는 체크인 날짜 이후여야 합니다")
    end
  end

  def bed_availability
    return unless bed_id && check_in_date && check_out_date

    overlapping = Booking.where(bed_id: bed_id)
                         .where("check_in_date < ? AND check_out_date > ?", check_out_date, check_in_date)
                         .where.not(id: id)

    if overlapping.exists?
      errors.add(:bed_id, "해당 침대는 선택한 기간에 이미 예약되어 있습니다")
    end
  end

  def bed_gender_match
    return unless bed && gender

    room_gender = bed.room.gender
    return if room_gender == 'mixed'

    unless room_gender == gender
      errors.add(:bed_id, "게스트 성별과 객실 성별이 일치하지 않습니다")
    end
  end
end
```

---

## 4. 플랫폼별 색상 코드

```ruby
# app/helpers/bookings_helper.rb
module BookingsHelper
  PLATFORM_COLORS = {
    'direct' => '#22c55e',      # 녹색
    'airbnb' => '#ff5a5f',      # 분홍색
    'hostelworld' => '#f97316', # 주황색
    'booking' => '#003580',     # 파란색
    'agoda' => '#5c2d91',       # 보라색
    'expedia' => '#ffc72c',     # 노란색
    'other' => '#6b7280'        # 회색
  }.freeze

  def platform_color(platform)
    PLATFORM_COLORS[platform] || PLATFORM_COLORS['other']
  end

  def platform_label(platform)
    labels = {
      'direct' => '직접 예약',
      'airbnb' => 'Airbnb',
      'hostelworld' => 'Hostelworld',
      'booking' => 'Booking.com',
      'agoda' => 'Agoda',
      'expedia' => 'Expedia',
      'other' => '기타'
    }
    labels[platform] || platform
  end
end
```

---

## 5. API 엔드포인트

### 5.1 예약 CRUD

#### GET /bookings
예약 목록 (필터 적용)

**Query Parameters**:
- `start_date`: 시작 날짜 (default: today)
- `end_date`: 종료 날짜 (default: today + 30)
- `platform`: 플랫폼 필터
- `status`: assigned/unassigned

**Response**: HTML 또는 JSON
```json
{
  "bookings": [
    {
      "id": 1,
      "guest_name": "홍길동",
      "check_in_date": "2026-01-20",
      "check_out_date": "2026-01-23",
      "nights": 3,
      "bed": { "id": 1, "name": "301A", "room_name": "3층 여성" },
      "platform": "direct",
      "total_price": 90000,
      "gender": "male"
    }
  ],
  "meta": {
    "total": 50,
    "assigned": 45,
    "unassigned": 5
  }
}
```

---

#### GET /bookings/calendar
캘린더 뷰 데이터

**Query Parameters**:
- `start_date`: 시작 날짜 (default: today)
- `days`: 표시 일수 (default: 30, max: 60)

**Response**:
```json
{
  "start_date": "2026-01-20",
  "end_date": "2026-02-19",
  "floors": [
    {
      "floor": 3,
      "rooms": [
        {
          "room_id": 1,
          "room_name": "3층 여성",
          "gender": "female",
          "beds": [
            {
              "bed_id": 1,
              "bed_name": "301A",
              "bookings": [
                {
                  "id": 1,
                  "guest_name": "홍길동",
                  "check_in_date": "2026-01-20",
                  "check_out_date": "2026-01-23",
                  "platform": "direct",
                  "color": "#22c55e"
                }
              ]
            }
          ]
        }
      ],
      "availability": {
        "2026-01-20": 12,
        "2026-01-21": 10,
        "2026-01-22": 8
      }
    }
  ]
}
```

---

#### GET /bookings/unassigned
미배정 예약 목록

**Response**:
```json
{
  "bookings": [
    {
      "id": 10,
      "guest_name": "Jane Doe",
      "check_in_date": "2026-01-25",
      "check_out_date": "2026-01-28",
      "gender": "female",
      "platform": "hostelworld",
      "suggested_beds": [
        { "id": 5, "name": "302A", "score": 80 },
        { "id": 6, "name": "302B", "score": 70 }
      ]
    }
  ],
  "count": 5
}
```

---

#### GET /bookings/new
예약 생성 폼

---

#### POST /bookings
예약 생성

**Request Body**:
```json
{
  "booking": {
    "guest_name": "홍길동",
    "guest_email": "hong@example.com",
    "guest_phone": "010-1234-5678",
    "guest_country": "KR",
    "check_in_date": "2026-01-25",
    "check_out_date": "2026-01-28",
    "arrival_hour": "15:00",
    "gender": "male",
    "platform": "direct",
    "bed_id": 1,
    "total_price": 90000,
    "occupancy_adults": 1,
    "occupancy_children": 0,
    "notes": "늦은 체크인 예정"
  }
}
```

**Success Response (302 or 201)**:
- HTML: `/bookings/:id`로 리다이렉트
- JSON: 생성된 예약 데이터

**Error Response (422)**:
```json
{
  "errors": {
    "bed_id": ["해당 침대는 선택한 기간에 이미 예약되어 있습니다"],
    "check_out_date": ["체크아웃 날짜는 체크인 날짜 이후여야 합니다"]
  }
}
```

---

#### GET /bookings/:id
예약 상세

---

#### GET /bookings/:id/edit
예약 수정 폼

---

#### PATCH /bookings/:id
예약 수정

**Request Body**: (변경할 필드만)
```json
{
  "booking": {
    "bed_id": 2,
    "check_out_date": "2026-01-30"
  }
}
```

---

#### DELETE /bookings/:id
예약 삭제

---

### 5.2 침대 가용성

#### GET /beds/availability
날짜 범위에 대한 침대 가용성 조회

**Query Parameters**:
- `check_in`: 체크인 날짜 (required)
- `check_out`: 체크아웃 날짜 (required)
- `gender`: 성별 필터 (optional)
- `exclude_booking_id`: 제외할 예약 ID (수정 시 사용)

**Response**:
```json
{
  "available_beds": [
    {
      "id": 1,
      "name": "301A",
      "room_name": "3층 여성",
      "floor": 3,
      "gender": "female",
      "score": 80,
      "position": "TL"
    }
  ],
  "unavailable_beds": [
    {
      "id": 2,
      "name": "301B",
      "room_name": "3층 여성",
      "conflicting_booking": {
        "id": 5,
        "guest_name": "기존 게스트",
        "check_in_date": "2026-01-24",
        "check_out_date": "2026-01-27"
      }
    }
  ]
}
```

---

## 6. 컨트롤러 구현

### 6.1 BookingsController

```ruby
# app/controllers/bookings_controller.rb
class BookingsController < ApplicationController
  before_action :require_admin_or_owner, except: [:index, :show, :calendar, :unassigned]
  before_action :set_booking, only: [:show, :edit, :update, :destroy]

  def index
    @bookings = current_hotel.bookings
                             .includes(:bed, bed: :room)
                             .for_date_range(start_date, end_date)
                             .order(:check_in_date)

    @bookings = @bookings.by_platform(params[:platform]) if params[:platform].present?
    @bookings = filter_by_assignment(@bookings)

    respond_to do |format|
      format.html
      format.json { render json: booking_list_json(@bookings) }
    end
  end

  def calendar
    @start_date = parse_date(params[:start_date]) || Date.current
    @days = [params[:days].to_i, 60].min.then { |d| d > 0 ? d : 30 }
    @end_date = @start_date + @days.days

    @calendar_data = build_calendar_data(@start_date, @end_date)

    respond_to do |format|
      format.html
      format.json { render json: @calendar_data }
    end
  end

  def unassigned
    @bookings = current_hotel.bookings
                             .unassigned
                             .where("check_out_date > ?", Date.current)
                             .order(:check_in_date)
                             .includes(:hotel)

    @bookings = @bookings.map do |booking|
      booking.as_json.merge(
        suggested_beds: suggest_beds_for(booking)
      )
    end
  end

  def new
    @booking = current_hotel.bookings.build(
      check_in_date: params[:check_in_date] || Date.current,
      check_out_date: params[:check_out_date] || Date.current + 1,
      platform: 'direct'
    )
  end

  def create
    @booking = current_hotel.bookings.build(booking_params)

    if @booking.save
      respond_to do |format|
        format.html { redirect_to @booking, notice: "예약이 생성되었습니다" }
        format.json { render json: @booking, status: :created }
      end
    else
      respond_to do |format|
        format.html { render :new, status: :unprocessable_entity }
        format.json { render json: { errors: @booking.errors }, status: :unprocessable_entity }
      end
    end
  end

  def show
  end

  def edit
  end

  def update
    if @booking.update(booking_params)
      respond_to do |format|
        format.html { redirect_to @booking, notice: "예약이 수정되었습니다" }
        format.json { render json: @booking }
      end
    else
      respond_to do |format|
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: { errors: @booking.errors }, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @booking.destroy
    respond_to do |format|
      format.html { redirect_to bookings_path, notice: "예약이 삭제되었습니다" }
      format.json { head :no_content }
    end
  end

  private

  def set_booking
    @booking = current_hotel.bookings.find(params[:id])
  end

  def booking_params
    params.require(:booking).permit(
      :bed_id, :check_in_date, :check_out_date, :arrival_hour,
      :gender, :guest_name, :guest_surname, :guest_email,
      :guest_phone, :guest_country, :platform,
      :occupancy_adults, :occupancy_children, :total_price, :currency, :notes
    )
  end

  def start_date
    parse_date(params[:start_date]) || Date.current
  end

  def end_date
    parse_date(params[:end_date]) || Date.current + 30.days
  end

  def parse_date(date_str)
    Date.parse(date_str) rescue nil
  end

  def filter_by_assignment(bookings)
    case params[:status]
    when 'assigned' then bookings.assigned
    when 'unassigned' then bookings.unassigned
    else bookings
    end
  end

  def build_calendar_data(start_date, end_date)
    rooms = current_hotel.rooms.includes(beds: :bookings).order(:floor, :name)

    floors = rooms.group_by(&:floor).map do |floor, floor_rooms|
      {
        floor: floor,
        rooms: floor_rooms.map { |room| room_calendar_data(room, start_date, end_date) },
        availability: calculate_floor_availability(floor_rooms, start_date, end_date)
      }
    end

    {
      start_date: start_date,
      end_date: end_date,
      floors: floors
    }
  end

  def room_calendar_data(room, start_date, end_date)
    {
      room_id: room.id,
      room_name: room.name,
      gender: room.gender,
      beds: room.beds.map { |bed| bed_calendar_data(bed, start_date, end_date) }
    }
  end

  def bed_calendar_data(bed, start_date, end_date)
    bookings = bed.bookings.for_date_range(start_date, end_date)

    {
      bed_id: bed.id,
      bed_name: bed.name,
      bookings: bookings.map do |booking|
        {
          id: booking.id,
          guest_name: booking.guest_name,
          check_in_date: booking.check_in_date,
          check_out_date: booking.check_out_date,
          platform: booking.platform,
          color: platform_color(booking.platform)
        }
      end
    }
  end

  def calculate_floor_availability(rooms, start_date, end_date)
    dates = (start_date...end_date).to_a
    total_beds = rooms.sum { |r| r.beds.count }

    dates.each_with_object({}) do |date, hash|
      occupied = rooms.sum do |room|
        room.beds.count { |bed| bed.bookings.any? { |b| b.check_in_date <= date && b.check_out_date > date } }
      end
      hash[date.to_s] = total_beds - occupied
    end
  end

  def suggest_beds_for(booking)
    available_beds = current_hotel.rooms
                                  .where(gender: [booking.gender, 'mixed'])
                                  .joins(:beds)
                                  .merge(Bed.available_for_dates(booking.check_in_date, booking.check_out_date))
                                  .select('beds.*')
                                  .distinct
                                  .order('beds.score DESC')
                                  .limit(5)

    available_beds.map do |bed|
      { id: bed.id, name: bed.display_name, score: bed.score }
    end
  end
end
```

### 6.2 Beds::AvailabilityController

```ruby
# app/controllers/beds/availability_controller.rb
module Beds
  class AvailabilityController < ApplicationController
    def index
      check_in = Date.parse(params[:check_in])
      check_out = Date.parse(params[:check_out])
      exclude_booking_id = params[:exclude_booking_id]

      beds = current_hotel.rooms.joins(:beds).includes(:beds).flat_map(&:beds)

      available = []
      unavailable = []

      beds.each do |bed|
        # 성별 필터
        next if params[:gender].present? && bed.room.gender != params[:gender] && bed.room.gender != 'mixed'

        if bed.available?(check_in, check_out, exclude_booking_id: exclude_booking_id)
          available << bed_json(bed)
        else
          conflicting = bed.bookings.for_date_range(check_in, check_out)
                           .where.not(id: exclude_booking_id).first
          unavailable << bed_json(bed).merge(conflicting_booking: conflicting_json(conflicting))
        end
      end

      render json: {
        available_beds: available.sort_by { |b| -b[:score] },
        unavailable_beds: unavailable
      }
    rescue ArgumentError
      render json: { error: "날짜 형식이 올바르지 않습니다" }, status: :bad_request
    end

    private

    def bed_json(bed)
      {
        id: bed.id,
        name: bed.name,
        room_name: bed.room.name,
        floor: bed.floor,
        gender: bed.gender,
        score: bed.score,
        position: bed.position
      }
    end

    def conflicting_json(booking)
      return nil unless booking

      {
        id: booking.id,
        guest_name: booking.guest_name,
        check_in_date: booking.check_in_date,
        check_out_date: booking.check_out_date
      }
    end
  end
end
```

---

## 7. 라우팅

```ruby
# config/routes.rb
Rails.application.routes.draw do
  resources :bookings do
    collection do
      get :calendar
      get :unassigned
    end
  end

  namespace :beds do
    get :availability, to: 'availability#index'
  end
end
```

---

## 8. 뷰 컴포넌트

### 8.1 30일 캘린더 그리드 (bookings/calendar.html.erb)

**구조**:
```erb
<div class="calendar-container" data-controller="calendar">
  <!-- 네비게이션 -->
  <div class="calendar-nav">
    <%= link_to "← 이전", calendar_bookings_path(start_date: @start_date - 30), data: { turbo_frame: "calendar" } %>
    <button data-action="calendar#goToday">오늘</button>
    <%= link_to "다음 →", calendar_bookings_path(start_date: @start_date + 30), data: { turbo_frame: "calendar" } %>
  </div>

  <!-- 날짜 헤더 -->
  <div class="calendar-header">
    <div class="calendar-corner">침대</div>
    <% (@start_date...@end_date).each do |date| %>
      <div class="calendar-date <%= 'today' if date == Date.current %>">
        <span class="day"><%= date.day %></span>
        <span class="weekday"><%= I18n.l(date, format: '%a') %></span>
      </div>
    <% end %>
  </div>

  <!-- 층별 그리드 -->
  <% @calendar_data[:floors].each do |floor_data| %>
    <div class="floor-section">
      <h3><%= floor_data[:floor] %>층</h3>

      <!-- 가용성 행 -->
      <div class="availability-row">
        <div class="row-label">가용 침대</div>
        <% floor_data[:availability].each do |date, count| %>
          <div class="availability-cell">
            <span class="<%= count == 0 ? 'full' : '' %>"><%= count %></span>
          </div>
        <% end %>
      </div>

      <!-- 침대별 행 -->
      <% floor_data[:rooms].each do |room| %>
        <% room[:beds].each do |bed| %>
          <div class="bed-row">
            <div class="bed-label">
              <%= bed[:bed_name] %>
              <span class="room-name"><%= room[:room_name] %></span>
            </div>

            <!-- 예약 바 렌더링 영역 -->
            <div class="bookings-track" data-bed-id="<%= bed[:bed_id] %>">
              <% bed[:bookings].each do |booking| %>
                <%= render partial: 'booking_bar', locals: { booking: booking, start_date: @start_date } %>
              <% end %>
            </div>
          </div>
        <% end %>
      <% end %>
    </div>
  <% end %>
</div>
```

### 8.2 예약 바 파셜 (_booking_bar.html.erb)

```erb
<%
  # 위치 계산
  bar_start = [(booking[:check_in_date].to_date - start_date).to_i, 0].max
  bar_end = [(booking[:check_out_date].to_date - start_date).to_i, 30].min
  bar_width = bar_end - bar_start
%>

<div class="booking-bar"
     style="left: calc(<%= bar_start %> * var(--cell-width));
            width: calc(<%= bar_width %> * var(--cell-width));
            background-color: <%= booking[:color] %>;"
     data-booking-id="<%= booking[:id] %>"
     data-action="click->calendar#showBookingDetail">
  <span class="guest-name"><%= booking[:guest_name] %></span>
</div>
```

### 8.3 침대 그리드 선택기 (Stimulus Controller)

```javascript
// app/javascript/controllers/bed_selector_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["grid", "hiddenInput", "selectedDisplay"]
  static values = {
    checkIn: String,
    checkOut: String,
    gender: String,
    excludeBookingId: Number
  }

  connect() {
    this.loadAvailability()
  }

  async loadAvailability() {
    const params = new URLSearchParams({
      check_in: this.checkInValue,
      check_out: this.checkOutValue,
      gender: this.genderValue,
      exclude_booking_id: this.excludeBookingIdValue || ''
    })

    const response = await fetch(`/beds/availability?${params}`)
    const data = await response.json()

    this.renderGrid(data)
  }

  renderGrid(data) {
    const { available_beds, unavailable_beds } = data

    let html = '<div class="bed-grid">'

    // 층별 그룹화
    const byFloor = this.groupByFloor([...available_beds, ...unavailable_beds])

    for (const [floor, beds] of Object.entries(byFloor)) {
      html += `<div class="floor-group"><h4>${floor}층</h4><div class="beds">`

      for (const bed of beds) {
        const isAvailable = available_beds.some(b => b.id === bed.id)
        const isSelected = this.hiddenInputTarget.value == bed.id

        html += `
          <button type="button"
                  class="bed-cell ${isAvailable ? 'available' : 'occupied'} ${isSelected ? 'selected' : ''}"
                  ${isAvailable ? `data-action="click->bed-selector#selectBed"` : 'disabled'}
                  data-bed-id="${bed.id}"
                  data-bed-name="${bed.name}">
            <span class="bed-name">${bed.name}</span>
            <span class="bed-score">${bed.score}점</span>
            ${!isAvailable && bed.conflicting_booking ?
              `<span class="conflict">${bed.conflicting_booking.guest_name}</span>` : ''}
          </button>
        `
      }

      html += '</div></div>'
    }

    html += '</div>'
    this.gridTarget.innerHTML = html
  }

  selectBed(event) {
    const button = event.currentTarget
    const bedId = button.dataset.bedId
    const bedName = button.dataset.bedName

    // 이전 선택 해제
    this.gridTarget.querySelectorAll('.bed-cell.selected').forEach(el => {
      el.classList.remove('selected')
    })

    // 새 선택
    button.classList.add('selected')
    this.hiddenInputTarget.value = bedId
    this.selectedDisplayTarget.textContent = bedName
  }

  groupByFloor(beds) {
    return beds.reduce((acc, bed) => {
      const floor = bed.floor
      if (!acc[floor]) acc[floor] = []
      acc[floor].push(bed)
      return acc
    }, {})
  }

  // 날짜 변경 시 재로드
  dateChanged() {
    this.checkInValue = document.querySelector('[name="booking[check_in_date]"]').value
    this.checkOutValue = document.querySelector('[name="booking[check_out_date]"]').value
    this.loadAvailability()
  }

  // 성별 변경 시 재로드
  genderChanged() {
    this.genderValue = document.querySelector('[name="booking[gender]"]:checked').value
    this.loadAvailability()
  }
}
```

### 8.4 예약 생성/수정 폼

```erb
<!-- app/views/bookings/_form.html.erb -->
<%= form_with model: @booking,
              data: { controller: "booking-form" } do |f| %>

  <div class="form-section">
    <h3>게스트 정보</h3>

    <div class="form-row">
      <%= f.label :guest_name, "이름 *" %>
      <%= f.text_field :guest_name, required: true %>
    </div>

    <div class="form-row">
      <%= f.label :guest_surname, "성" %>
      <%= f.text_field :guest_surname %>
    </div>

    <div class="form-row">
      <%= f.label :guest_email, "이메일" %>
      <%= f.email_field :guest_email %>
    </div>

    <div class="form-row">
      <%= f.label :guest_phone, "연락처" %>
      <%= f.tel_field :guest_phone %>
    </div>

    <div class="form-row">
      <%= f.label :guest_country, "국가" %>
      <%= f.select :guest_country, country_options, include_blank: "선택" %>
    </div>

    <div class="form-row">
      <%= f.label :gender, "성별 *" %>
      <div class="radio-group" data-action="change->bed-selector#genderChanged">
        <%= f.radio_button :gender, "male" %> 남성
        <%= f.radio_button :gender, "female" %> 여성
      </div>
    </div>
  </div>

  <div class="form-section">
    <h3>예약 정보</h3>

    <div class="form-row">
      <%= f.label :check_in_date, "체크인 *" %>
      <%= f.date_field :check_in_date, required: true,
                       data: { action: "change->bed-selector#dateChanged" } %>
    </div>

    <div class="form-row">
      <%= f.label :check_out_date, "체크아웃 *" %>
      <%= f.date_field :check_out_date, required: true,
                       data: { action: "change->bed-selector#dateChanged" } %>
    </div>

    <div class="form-row">
      <%= f.label :arrival_hour, "도착 예정 시간" %>
      <%= f.time_field :arrival_hour %>
    </div>

    <div class="form-row">
      <%= f.label :platform, "예약 플랫폼 *" %>
      <%= f.select :platform, Booking::PLATFORMS.map { |p| [platform_label(p), p] } %>
    </div>
  </div>

  <div class="form-section">
    <h3>침대 선택 *</h3>

    <div data-controller="bed-selector"
         data-bed-selector-check-in-value="<%= @booking.check_in_date %>"
         data-bed-selector-check-out-value="<%= @booking.check_out_date %>"
         data-bed-selector-gender-value="<%= @booking.gender %>"
         data-bed-selector-exclude-booking-id-value="<%= @booking.id %>">

      <%= f.hidden_field :bed_id, data: { bed_selector_target: "hiddenInput" } %>

      <div class="selected-bed">
        선택된 침대: <span data-bed-selector-target="selectedDisplay">
          <%= @booking.bed&.display_name || '없음' %>
        </span>
      </div>

      <div data-bed-selector-target="grid">
        <!-- 동적으로 로드됨 -->
      </div>
    </div>
  </div>

  <div class="form-section">
    <h3>가격 및 인원</h3>

    <div class="form-row">
      <%= f.label :total_price, "총 가격 (원)" %>
      <%= f.number_field :total_price, min: 0, step: 1000 %>
    </div>

    <div class="form-row">
      <%= f.label :occupancy_adults, "성인" %>
      <%= f.number_field :occupancy_adults, min: 1, max: 10 %>
    </div>

    <div class="form-row">
      <%= f.label :occupancy_children, "아동" %>
      <%= f.number_field :occupancy_children, min: 0, max: 10 %>
    </div>
  </div>

  <div class="form-section">
    <h3>메모</h3>
    <%= f.text_area :notes, rows: 4 %>
  </div>

  <div class="form-actions">
    <%= f.submit @booking.new_record? ? "예약 생성" : "예약 수정" %>
    <%= link_to "취소", bookings_path, class: "btn-secondary" %>
  </div>
<% end %>
```

---

## 9. 테스트 시나리오

### 9.1 예약 CRUD 테스트

```ruby
# test/models/booking_test.rb

test "valid booking" do
  booking = build_booking(
    check_in_date: Date.tomorrow,
    check_out_date: Date.tomorrow + 3,
    bed: @bed
  )
  assert booking.valid?
end

test "check_out must be after check_in" do
  booking = build_booking(
    check_in_date: Date.tomorrow,
    check_out_date: Date.tomorrow  # 같은 날
  )
  assert_not booking.valid?
  assert_includes booking.errors[:check_out_date], "체크아웃 날짜는 체크인 날짜 이후여야 합니다"
end

test "prevents overlapping bookings on same bed" do
  create_booking(
    bed: @bed,
    check_in_date: "2026-01-20",
    check_out_date: "2026-01-25"
  )

  # 겹치는 예약 시도
  overlapping = build_booking(
    bed: @bed,
    check_in_date: "2026-01-23",  # 기존 예약 기간 내
    check_out_date: "2026-01-28"
  )

  assert_not overlapping.valid?
  assert_includes overlapping.errors[:bed_id], "해당 침대는 선택한 기간에 이미 예약되어 있습니다"
end

test "allows adjacent bookings" do
  create_booking(
    bed: @bed,
    check_in_date: "2026-01-20",
    check_out_date: "2026-01-25"
  )

  # 연속 예약 (check_out 날짜에 check_in)
  adjacent = build_booking(
    bed: @bed,
    check_in_date: "2026-01-25",  # 기존 예약 check_out과 같은 날
    check_out_date: "2026-01-28"
  )

  assert adjacent.valid?
end

test "gender must match room gender" do
  female_room = create_room(gender: "female")
  female_bed = female_room.beds.create!(name: "F1", score: 50)

  booking = build_booking(
    bed: female_bed,
    gender: "male"  # 여성 객실에 남성 예약
  )

  assert_not booking.valid?
  assert_includes booking.errors[:bed_id], "게스트 성별과 객실 성별이 일치하지 않습니다"
end

test "mixed room accepts any gender" do
  mixed_room = create_room(gender: "mixed")
  mixed_bed = mixed_room.beds.create!(name: "M1", score: 50)

  male_booking = build_booking(bed: mixed_bed, gender: "male")
  female_booking = build_booking(bed: mixed_bed, gender: "female")

  assert male_booking.valid?
  assert female_booking.valid?
end
```

### 9.2 캘린더 테스트

```ruby
# test/controllers/bookings_controller_test.rb

test "calendar returns correct structure" do
  sign_in_as_admin
  create_booking(check_in_date: Date.current, check_out_date: Date.current + 3)

  get calendar_bookings_path(format: :json)

  assert_response :success
  json = JSON.parse(response.body)
  assert_includes json.keys, "floors"
  assert_includes json.keys, "start_date"
end

test "calendar shows bookings in date range" do
  sign_in_as_admin
  in_range = create_booking(check_in_date: Date.current + 5, check_out_date: Date.current + 8)
  out_of_range = create_booking(check_in_date: Date.current + 100, check_out_date: Date.current + 103)

  get calendar_bookings_path(start_date: Date.current, days: 30, format: :json)

  json = JSON.parse(response.body)
  booking_ids = extract_booking_ids(json)

  assert_includes booking_ids, in_range.id
  assert_not_includes booking_ids, out_of_range.id
end
```

### 9.3 가용성 테스트

```ruby
test "availability endpoint returns correct beds" do
  sign_in_as_admin
  bed1 = create_bed(name: "A1")
  bed2 = create_bed(name: "A2")

  create_booking(bed: bed1, check_in_date: "2026-01-20", check_out_date: "2026-01-25")

  get beds_availability_path(check_in: "2026-01-22", check_out: "2026-01-24")

  json = JSON.parse(response.body)
  available_ids = json["available_beds"].map { |b| b["id"] }
  unavailable_ids = json["unavailable_beds"].map { |b| b["id"] }

  assert_includes unavailable_ids, bed1.id
  assert_includes available_ids, bed2.id
end
```

---

## 10. 에러 처리

| 에러 코드 | 상황 | HTTP Status | 메시지 |
|----------|------|-------------|--------|
| `INVALID_DATE_RANGE` | checkOut <= checkIn | 422 | "체크아웃 날짜는 체크인 날짜 이후여야 합니다" |
| `MISSING_REQUIRED_FIELD` | 필수 필드 누락 | 422 | "{필드명}을(를) 입력해주세요" |
| `BED_NOT_AVAILABLE` | 침대 점유됨 | 422 | "해당 침대는 선택한 기간에 이미 예약되어 있습니다" |
| `GENDER_MISMATCH` | 성별 불일치 | 422 | "게스트 성별과 객실 성별이 일치하지 않습니다" |
| `INVALID_PLATFORM` | 미지원 플랫폼 | 422 | "지원하지 않는 예약 플랫폼입니다" |

---

## 11. 완료 조건 (Checklist)

- [ ] bookings 테이블 마이그레이션 생성 및 적용
- [ ] Booking 모델 구현 (validation, scope, 메서드)
- [ ] BookingsController 구현
- [ ] Beds::AvailabilityController 구현
- [ ] 라우팅 설정
- [ ] 예약 목록 뷰 구현
- [ ] 30일 캘린더 그리드 구현
- [ ] 예약 바 렌더링 (플랫폼별 색상)
- [ ] 침대 그리드 선택기 구현 (Stimulus)
- [ ] 예약 생성/수정 폼 구현
- [ ] 미배정 예약 큐 구현
- [ ] 예약 상세 뷰 구현
- [ ] 직접 예약 CRUD 정상 동작 확인
- [ ] 침대 가용성 검증 동작 확인
- [ ] 성별 매칭 검증 동작 확인
- [ ] 캘린더 네비게이션 동작 확인
- [ ] 모든 테스트 케이스 통과

---

## 12. 다음 Phase 연결

Phase 4 완료 후:
- Phase 5에서 침대 교환, 예약 병합/분할, 자동 최적화 기능 추가
- Phase 6에서 예약 상태(check-in/check-out)를 청소 시스템에서 참조
- Phase 8에서 OTA 예약 수신 시 이 시스템에 저장
