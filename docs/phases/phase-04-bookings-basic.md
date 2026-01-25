# Phase 4: Bookings Basic (예약 기본) - 5 Steps

> 예약 CRUD, 직접 예약 생성, 캘린더 뷰, 침대 선택기 구현

## Step 4.1: Database Schema
**Branch**: `feat/phase-4-step-1-db`

### 작업 내용
- [ ] bookings 테이블 마이그레이션 생성
- [ ] 인덱스 설정

### 마이그레이션

```ruby
# db/migrate/xxx_create_bookings.rb
class CreateBookings < ActiveRecord::Migration[8.0]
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

### 필드 상세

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

### 완료 기준
```bash
bin/rails db:migrate
bin/rails db:migrate:status  # bookings 확인
```

### Commit Message
```
feat: create bookings table with guest and pricing fields
```

---

## Step 4.2: Models
**Branch**: `feat/phase-4-step-2-models`

### 작업 내용
- [ ] Booking 모델 구현
- [ ] Validations 및 Scopes
- [ ] BookingsHelper 구현

### Booking Model

```ruby
# app/models/booking.rb
class Booking < ApplicationRecord
  belongs_to :hotel
  belongs_to :bed, optional: true
  has_one :room, through: :bed

  enum :gender, { mixed: 0, male: 1, female: 2 }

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

### Hotel 연관관계 추가

```ruby
# app/models/hotel.rb 에 추가
has_many :bookings, dependent: :destroy
```

### Bed 연관관계 및 메서드 추가

```ruby
# app/models/bed.rb 에 추가
has_many :bookings, dependent: :nullify

# 날짜 범위에 대한 가용성 확인
def available?(check_in, check_out, exclude_booking_id: nil)
  query = bookings.where("check_in_date < ? AND check_out_date > ?", check_out, check_in)
  query = query.where.not(id: exclude_booking_id) if exclude_booking_id
  !query.exists?
end

scope :available_for_dates, ->(check_in, check_out) {
  left_joins(:bookings)
    .where("bookings.id IS NULL OR NOT (bookings.check_in_date < ? AND bookings.check_out_date > ?)", check_out, check_in)
    .distinct
}
```

### BookingsHelper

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

### 완료 기준
```bash
bin/rails test test/models/booking_test.rb
```

### Commit Message
```
feat: implement Booking model with validations and scopes
```

---

## Step 4.3: Controllers
**Branch**: `feat/phase-4-step-3-controllers`

### 작업 내용
- [ ] BookingsController CRUD 구현
- [ ] Beds::AvailabilityController 구현
- [ ] 라우팅 설정

### BookingsController

```ruby
# app/controllers/bookings_controller.rb
class BookingsController < ApplicationController
  include HotelAuthorization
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

    @bookings_data = @bookings.map do |booking|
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
          color: helpers.platform_color(booking.platform)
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

  def booking_list_json(bookings)
    {
      bookings: bookings.map { |b| booking_json(b) },
      meta: {
        total: bookings.count,
        assigned: bookings.assigned.count,
        unassigned: bookings.unassigned.count
      }
    }
  end

  def booking_json(booking)
    {
      id: booking.id,
      guest_name: booking.guest_name,
      check_in_date: booking.check_in_date,
      check_out_date: booking.check_out_date,
      nights: booking.nights,
      bed: booking.bed ? { id: booking.bed.id, name: booking.bed.name, room_name: booking.bed.room.name } : nil,
      platform: booking.platform,
      total_price: booking.total_price,
      gender: booking.gender
    }
  end
end
```

### Beds::AvailabilityController

```ruby
# app/controllers/beds/availability_controller.rb
module Beds
  class AvailabilityController < ApplicationController
    include HotelAuthorization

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

### 라우팅

```ruby
# config/routes.rb 에 추가
resources :bookings do
  collection do
    get :calendar
    get :unassigned
  end
end

namespace :beds do
  get :availability, to: 'availability#index'
end
```

### 완료 기준
```bash
bin/rails routes | grep booking
bin/rails test test/controllers/bookings_controller_test.rb
```

### Commit Message
```
feat: implement BookingsController and Beds::AvailabilityController
```

---

## Step 4.4: Views & Calendar
**Branch**: `feat/phase-4-step-4-views`

### 작업 내용
- [ ] 30일 캘린더 그리드 뷰
- [ ] 예약 바 파셜
- [ ] 예약 폼 (생성/수정)
- [ ] Stimulus 컨트롤러

### 캘린더 뷰

```erb
<!-- app/views/bookings/calendar.html.erb -->
<div class="calendar-container" data-controller="calendar">
  <!-- 네비게이션 -->
  <div class="calendar-nav flex justify-between items-center mb-4">
    <%= link_to "← 이전", calendar_bookings_path(start_date: @start_date - 30), data: { turbo_frame: "calendar" }, class: "btn btn-secondary" %>
    <button data-action="calendar#goToday" class="btn btn-primary">오늘</button>
    <%= link_to "다음 →", calendar_bookings_path(start_date: @start_date + 30), data: { turbo_frame: "calendar" }, class: "btn btn-secondary" %>
  </div>

  <!-- 날짜 헤더 -->
  <div class="calendar-header flex">
    <div class="calendar-corner w-32 flex-shrink-0 font-bold p-2 bg-gray-100">침대</div>
    <% (@start_date...@end_date).each do |date| %>
      <div class="calendar-date w-12 text-center p-1 <%= 'bg-blue-100' if date == Date.current %>">
        <span class="day block text-sm font-bold"><%= date.day %></span>
        <span class="weekday block text-xs text-gray-500"><%= I18n.l(date, format: '%a') %></span>
      </div>
    <% end %>
  </div>

  <!-- 층별 그리드 -->
  <% @calendar_data[:floors].each do |floor_data| %>
    <div class="floor-section mb-6">
      <h3 class="text-lg font-bold my-2"><%= floor_data[:floor] %>층</h3>

      <!-- 가용성 행 -->
      <div class="availability-row flex border-b">
        <div class="row-label w-32 flex-shrink-0 p-2 bg-gray-50">가용 침대</div>
        <% floor_data[:availability].each do |date, count| %>
          <div class="availability-cell w-12 text-center p-1 <%= count == 0 ? 'bg-red-100' : 'bg-green-50' %>">
            <span class="text-sm"><%= count %></span>
          </div>
        <% end %>
      </div>

      <!-- 침대별 행 -->
      <% floor_data[:rooms].each do |room| %>
        <% room[:beds].each do |bed| %>
          <div class="bed-row flex border-b relative" style="height: 40px;">
            <div class="bed-label w-32 flex-shrink-0 p-2 text-sm">
              <span class="font-medium"><%= bed[:bed_name] %></span>
              <span class="text-gray-500 text-xs block"><%= room[:room_name] %></span>
            </div>

            <!-- 예약 바 렌더링 영역 -->
            <div class="bookings-track relative flex-1" data-bed-id="<%= bed[:bed_id] %>">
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

### 예약 바 파셜

```erb
<!-- app/views/bookings/_booking_bar.html.erb -->
<%
  # 위치 계산
  bar_start = [(booking[:check_in_date].to_date - start_date).to_i, 0].max
  bar_end = [(booking[:check_out_date].to_date - start_date).to_i, 30].min
  bar_width = bar_end - bar_start
%>

<div class="booking-bar absolute top-1 h-8 rounded text-white text-xs flex items-center px-2 cursor-pointer truncate"
     style="left: calc(<%= bar_start %> * 3rem);
            width: calc(<%= bar_width %> * 3rem);
            background-color: <%= booking[:color] %>;"
     data-booking-id="<%= booking[:id] %>"
     data-action="click->calendar#showBookingDetail">
  <span class="guest-name truncate"><%= booking[:guest_name] %></span>
</div>
```

### 예약 폼

```erb
<!-- app/views/bookings/_form.html.erb -->
<%= form_with model: @booking, url: @booking.new_record? ? bookings_path : booking_path(@booking),
              data: { controller: "booking-form" } do |f| %>

  <% if @booking.errors.any? %>
    <div class="bg-red-100 border border-red-400 text-red-700 px-4 py-3 rounded mb-4">
      <ul>
        <% @booking.errors.full_messages.each do |message| %>
          <li><%= message %></li>
        <% end %>
      </ul>
    </div>
  <% end %>

  <div class="form-section mb-6">
    <h3 class="text-lg font-bold mb-4">게스트 정보</h3>

    <div class="grid grid-cols-2 gap-4">
      <div>
        <%= f.label :guest_name, "이름 *", class: "block text-sm font-medium" %>
        <%= f.text_field :guest_name, required: true, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :guest_surname, "성", class: "block text-sm font-medium" %>
        <%= f.text_field :guest_surname, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :guest_email, "이메일", class: "block text-sm font-medium" %>
        <%= f.email_field :guest_email, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :guest_phone, "연락처", class: "block text-sm font-medium" %>
        <%= f.tel_field :guest_phone, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :guest_country, "국가", class: "block text-sm font-medium" %>
        <%= f.text_field :guest_country, maxlength: 2, placeholder: "KR", class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :gender, "성별 *", class: "block text-sm font-medium" %>
        <div class="mt-2 space-x-4" data-action="change->bed-selector#genderChanged">
          <%= f.radio_button :gender, "male", class: "mr-1" %> 남성
          <%= f.radio_button :gender, "female", class: "mr-1 ml-4" %> 여성
        </div>
      </div>
    </div>
  </div>

  <div class="form-section mb-6">
    <h3 class="text-lg font-bold mb-4">예약 정보</h3>

    <div class="grid grid-cols-2 gap-4">
      <div>
        <%= f.label :check_in_date, "체크인 *", class: "block text-sm font-medium" %>
        <%= f.date_field :check_in_date, required: true, class: "mt-1 block w-full rounded border-gray-300",
                         data: { action: "change->bed-selector#dateChanged" } %>
      </div>

      <div>
        <%= f.label :check_out_date, "체크아웃 *", class: "block text-sm font-medium" %>
        <%= f.date_field :check_out_date, required: true, class: "mt-1 block w-full rounded border-gray-300",
                         data: { action: "change->bed-selector#dateChanged" } %>
      </div>

      <div>
        <%= f.label :arrival_hour, "도착 예정 시간", class: "block text-sm font-medium" %>
        <%= f.time_field :arrival_hour, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :platform, "예약 플랫폼 *", class: "block text-sm font-medium" %>
        <%= f.select :platform, Booking::PLATFORMS.map { |p| [helpers.platform_label(p), p] },
                     {}, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>
    </div>
  </div>

  <div class="form-section mb-6">
    <h3 class="text-lg font-bold mb-4">침대 선택</h3>

    <div data-controller="bed-selector"
         data-bed-selector-check-in-value="<%= @booking.check_in_date %>"
         data-bed-selector-check-out-value="<%= @booking.check_out_date %>"
         data-bed-selector-gender-value="<%= @booking.gender %>"
         data-bed-selector-exclude-booking-id-value="<%= @booking.id %>">

      <%= f.hidden_field :bed_id, data: { bed_selector_target: "hiddenInput" } %>

      <div class="mb-4">
        선택된 침대: <strong data-bed-selector-target="selectedDisplay">
          <%= @booking.bed&.display_name || '없음' %>
        </strong>
      </div>

      <div data-bed-selector-target="grid" class="border rounded p-4 min-h-32">
        <!-- 동적으로 로드됨 -->
        <p class="text-gray-500">날짜와 성별을 선택하면 가용 침대가 표시됩니다.</p>
      </div>
    </div>
  </div>

  <div class="form-section mb-6">
    <h3 class="text-lg font-bold mb-4">가격 및 인원</h3>

    <div class="grid grid-cols-3 gap-4">
      <div>
        <%= f.label :total_price, "총 가격 (원)", class: "block text-sm font-medium" %>
        <%= f.number_field :total_price, min: 0, step: 1000, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :occupancy_adults, "성인", class: "block text-sm font-medium" %>
        <%= f.number_field :occupancy_adults, min: 1, max: 10, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>

      <div>
        <%= f.label :occupancy_children, "아동", class: "block text-sm font-medium" %>
        <%= f.number_field :occupancy_children, min: 0, max: 10, class: "mt-1 block w-full rounded border-gray-300" %>
      </div>
    </div>
  </div>

  <div class="form-section mb-6">
    <h3 class="text-lg font-bold mb-4">메모</h3>
    <%= f.text_area :notes, rows: 4, class: "mt-1 block w-full rounded border-gray-300" %>
  </div>

  <div class="form-actions flex gap-4">
    <%= f.submit @booking.new_record? ? "예약 생성" : "예약 수정", class: "btn btn-primary" %>
    <%= link_to "취소", bookings_path, class: "btn btn-secondary" %>
  </div>
<% end %>
```

### Bed Selector Stimulus Controller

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
    if (this.checkInValue && this.checkOutValue) {
      this.loadAvailability()
    }
  }

  async loadAvailability() {
    if (!this.checkInValue || !this.checkOutValue) return

    const params = new URLSearchParams({
      check_in: this.checkInValue,
      check_out: this.checkOutValue,
      gender: this.genderValue || '',
      exclude_booking_id: this.excludeBookingIdValue || ''
    })

    const response = await fetch(`/beds/availability?${params}`)
    const data = await response.json()

    this.renderGrid(data)
  }

  renderGrid(data) {
    const { available_beds, unavailable_beds } = data

    let html = '<div class="grid grid-cols-4 gap-2">'

    // 층별 그룹화
    const byFloor = this.groupByFloor([...available_beds, ...unavailable_beds])

    for (const [floor, beds] of Object.entries(byFloor).sort()) {
      html += `<div class="col-span-4 font-bold mt-4">${floor}층</div>`

      for (const bed of beds) {
        const isAvailable = available_beds.some(b => b.id === bed.id)
        const isSelected = this.hiddenInputTarget.value == bed.id

        const bgClass = isSelected ? 'bg-blue-500 text-white' :
                        isAvailable ? 'bg-green-100 hover:bg-green-200 cursor-pointer' :
                        'bg-gray-200 cursor-not-allowed'

        html += `
          <button type="button"
                  class="p-2 rounded text-sm ${bgClass}"
                  ${isAvailable ? `data-action="click->bed-selector#selectBed"` : 'disabled'}
                  data-bed-id="${bed.id}"
                  data-bed-name="${bed.name}">
            <span class="block font-medium">${bed.name}</span>
            <span class="block text-xs">${bed.score}점</span>
            ${!isAvailable && bed.conflicting_booking ?
              `<span class="block text-xs text-red-600">${bed.conflicting_booking.guest_name}</span>` : ''}
          </button>
        `
      }
    }

    html += '</div>'
    this.gridTarget.innerHTML = html
  }

  selectBed(event) {
    const button = event.currentTarget
    const bedId = button.dataset.bedId
    const bedName = button.dataset.bedName

    // 이전 선택 해제
    this.gridTarget.querySelectorAll('button').forEach(el => {
      el.classList.remove('bg-blue-500', 'text-white')
      if (!el.disabled) {
        el.classList.add('bg-green-100')
      }
    })

    // 새 선택
    button.classList.remove('bg-green-100')
    button.classList.add('bg-blue-500', 'text-white')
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

  dateChanged(event) {
    const field = event.target.name
    if (field.includes('check_in')) {
      this.checkInValue = event.target.value
    } else {
      this.checkOutValue = event.target.value
    }
    this.loadAvailability()
  }

  genderChanged(event) {
    this.genderValue = event.target.value
    this.loadAvailability()
  }
}
```

### 완료 기준
```bash
bin/rails server
# /bookings/calendar 접속 확인
# /bookings/new 폼 동작 확인
```

### Commit Message
```
feat: implement calendar view and booking form with bed selector
```

---

## Step 4.5: Tests
**Branch**: `feat/phase-4-step-5-tests`

### 작업 내용
- [ ] Booking 모델 테스트
- [ ] BookingsController 테스트
- [ ] 시스템 테스트

### Booking 모델 테스트

```ruby
# test/models/booking_test.rb
require "test_helper"

class BookingTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:roaming_tiger)
    @room = rooms(:mixed_dorm)
    @bed = beds(:bed_one)
  end

  test "valid booking" do
    booking = Booking.new(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.tomorrow,
      check_out_date: Date.tomorrow + 3,
      guest_name: "홍길동",
      gender: :male,
      platform: 'direct'
    )
    assert booking.valid?
  end

  test "check_out must be after check_in" do
    booking = Booking.new(
      hotel: @hotel,
      check_in_date: Date.tomorrow,
      check_out_date: Date.tomorrow,
      guest_name: "홍길동",
      gender: :male,
      platform: 'direct'
    )
    assert_not booking.valid?
    assert_includes booking.errors[:check_out_date], "체크아웃 날짜는 체크인 날짜 이후여야 합니다"
  end

  test "prevents overlapping bookings on same bed" do
    Booking.create!(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.parse("2026-01-20"),
      check_out_date: Date.parse("2026-01-25"),
      guest_name: "기존 게스트",
      gender: :male,
      platform: 'direct'
    )

    overlapping = Booking.new(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.parse("2026-01-23"),
      check_out_date: Date.parse("2026-01-28"),
      guest_name: "새 게스트",
      gender: :male,
      platform: 'direct'
    )

    assert_not overlapping.valid?
    assert_includes overlapping.errors[:bed_id], "해당 침대는 선택한 기간에 이미 예약되어 있습니다"
  end

  test "allows adjacent bookings" do
    Booking.create!(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.parse("2026-01-20"),
      check_out_date: Date.parse("2026-01-25"),
      guest_name: "기존 게스트",
      gender: :male,
      platform: 'direct'
    )

    adjacent = Booking.new(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.parse("2026-01-25"),
      check_out_date: Date.parse("2026-01-28"),
      guest_name: "다음 게스트",
      gender: :male,
      platform: 'direct'
    )

    assert adjacent.valid?
  end

  test "gender must match room gender for non-mixed rooms" do
    female_room = Room.create!(hotel: @hotel, name: "Female Room", floor: 1, gender: :female, capacity: 4)
    female_bed = Bed.create!(room: female_room, name: "F1", score: 50, position: "TL")

    booking = Booking.new(
      hotel: @hotel,
      bed: female_bed,
      check_in_date: Date.tomorrow,
      check_out_date: Date.tomorrow + 2,
      guest_name: "남성 게스트",
      gender: :male,
      platform: 'direct'
    )

    assert_not booking.valid?
    assert_includes booking.errors[:bed_id], "게스트 성별과 객실 성별이 일치하지 않습니다"
  end

  test "mixed room accepts any gender" do
    booking_male = Booking.new(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.tomorrow,
      check_out_date: Date.tomorrow + 2,
      guest_name: "남성 게스트",
      gender: :male,
      platform: 'direct'
    )
    assert booking_male.valid?

    other_bed = Bed.create!(room: @room, name: "Test2", score: 50, position: "TR")
    booking_female = Booking.new(
      hotel: @hotel,
      bed: other_bed,
      check_in_date: Date.tomorrow,
      check_out_date: Date.tomorrow + 2,
      guest_name: "여성 게스트",
      gender: :female,
      platform: 'direct'
    )
    assert booking_female.valid?
  end

  test "calculates nights correctly" do
    booking = Booking.new(
      check_in_date: Date.parse("2026-01-20"),
      check_out_date: Date.parse("2026-01-25")
    )
    assert_equal 5, booking.nights
  end

  test "calculates average nightly rate" do
    booking = Booking.new(
      check_in_date: Date.parse("2026-01-20"),
      check_out_date: Date.parse("2026-01-25"),
      total_price: 150000
    )
    assert_equal 30000, booking.average_nightly_rate
  end
end
```

### BookingsController 테스트

```ruby
# test/controllers/bookings_controller_test.rb
require "test_helper"

class BookingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @hotel = hotels(:roaming_tiger)
    @user = users(:owner)
    @bed = beds(:bed_one)
    sign_in_as(@user, @hotel)
  end

  test "should get index" do
    get bookings_url
    assert_response :success
  end

  test "should get calendar" do
    get calendar_bookings_url
    assert_response :success
  end

  test "should get calendar as json" do
    get calendar_bookings_url(format: :json)
    assert_response :success
    json = JSON.parse(response.body)
    assert_includes json.keys, "floors"
    assert_includes json.keys, "start_date"
  end

  test "should get new" do
    get new_booking_url
    assert_response :success
  end

  test "should create booking" do
    assert_difference("Booking.count") do
      post bookings_url, params: {
        booking: {
          bed_id: @bed.id,
          check_in_date: Date.tomorrow,
          check_out_date: Date.tomorrow + 3,
          guest_name: "테스트 게스트",
          gender: "male",
          platform: "direct"
        }
      }
    end

    assert_redirected_to booking_url(Booking.last)
  end

  test "should not create invalid booking" do
    assert_no_difference("Booking.count") do
      post bookings_url, params: {
        booking: {
          check_in_date: Date.tomorrow,
          check_out_date: Date.tomorrow,  # 같은 날
          guest_name: "테스트 게스트",
          gender: "male",
          platform: "direct"
        }
      }
    end

    assert_response :unprocessable_entity
  end

  test "beds availability returns correct data" do
    Booking.create!(
      hotel: @hotel,
      bed: @bed,
      check_in_date: Date.parse("2026-01-20"),
      check_out_date: Date.parse("2026-01-25"),
      guest_name: "기존 게스트",
      gender: :male,
      platform: 'direct'
    )

    get beds_availability_url(check_in: "2026-01-22", check_out: "2026-01-24")
    assert_response :success

    json = JSON.parse(response.body)
    unavailable_ids = json["unavailable_beds"].map { |b| b["id"] }
    assert_includes unavailable_ids, @bed.id
  end

  private

  def sign_in_as(user, hotel)
    post sessions_path, params: { email: user.email }
    # 실제 구현에 맞게 세션 설정
  end
end
```

### Fixtures

```yaml
# test/fixtures/bookings.yml
existing_booking:
  hotel: roaming_tiger
  bed: bed_one
  check_in_date: <%= Date.current + 10 %>
  check_out_date: <%= Date.current + 13 %>
  guest_name: "기존 게스트"
  gender: 1
  platform: "direct"
  occupancy_adults: 1
  occupancy_children: 0
  currency: "KRW"
```

### 완료 기준
```bash
bin/rails test
# 0 failures, 0 errors
```

### Commit Message
```
test: add booking model and controller tests
```

---

## Phase 4 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 4.1 | Database Schema | ⬜ |
| 4.2 | Models | ⬜ |
| 4.3 | Controllers | ⬜ |
| 4.4 | Views & Calendar | ⬜ |
| 4.5 | Tests | ⬜ |

---

## 다음 Phase 연결

Phase 4 완료 후:
- Phase 5에서 침대 교환, 예약 병합/분할, 자동 최적화 기능 추가
- Phase 6에서 예약 상태(check-in/check-out)를 청소 시스템에서 참조
- Phase 8에서 OTA 예약 수신 시 이 시스템에 저장
