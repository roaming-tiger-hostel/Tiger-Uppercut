# Phase 8: Channex Integration (채널 매니저 연동) - 5 Steps

> Channex를 통한 OTA 예약 동기화, 가용성/가격 푸시, 웹훅 처리 구현

## Step 8.1: Database Schema
**Branch**: `feat/phase-8-step-1-db`

### 작업 내용
- [ ] hotels 테이블 Channex 필드 추가
- [ ] bookings 테이블 OTA 필드 추가
- [ ] rate_plan_mappings 테이블 생성
- [ ] room_mappings 테이블 생성
- [ ] webhook_events 테이블 생성

### 마이그레이션

```ruby
# db/migrate/xxx_add_channex_fields_to_hotels.rb
class AddChannexFieldsToHotels < ActiveRecord::Migration[8.0]
  def change
    add_column :hotels, :channex_api_key, :string
    add_column :hotels, :channex_property_id, :string

    add_index :hotels, :channex_property_id, unique: true
  end
end
```

```ruby
# db/migrate/xxx_add_ota_fields_to_bookings.rb
class AddOtaFieldsToBookings < ActiveRecord::Migration[8.0]
  def change
    add_column :bookings, :channex_booking_id, :string
    add_column :bookings, :ota_source, :string
    add_column :bookings, :system_id, :string
    add_column :bookings, :ota_reservation_code, :string
    add_column :bookings, :revision_id, :string
    add_column :bookings, :ota_unique_id, :string
    add_column :bookings, :payment_collect, :integer  # enum
    add_column :bookings, :payment_type, :integer     # enum
    add_column :bookings, :commission, :integer
    add_column :bookings, :price_details, :json
    add_column :bookings, :services, :json
    add_column :bookings, :taxes, :json
    add_column :bookings, :guarantee, :json

    add_index :bookings, :channex_booking_id, unique: true
    add_index :bookings, :system_id
  end
end
```

```ruby
# db/migrate/xxx_create_room_mappings.rb
class CreateRoomMappings < ActiveRecord::Migration[8.0]
  def change
    create_table :room_mappings do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :room, null: false, foreign_key: true
      t.string :channex_room_type_id, null: false

      t.timestamps
    end

    add_index :room_mappings, :channex_room_type_id, unique: true
    add_index :room_mappings, [:hotel_id, :room_id], unique: true
  end
end
```

```ruby
# db/migrate/xxx_create_rate_plan_mappings.rb
class CreateRatePlanMappings < ActiveRecord::Migration[8.0]
  def change
    create_table :rate_plan_mappings do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.string :channex_rate_plan_id, null: false
      t.integer :default_rate, null: false

      t.timestamps
    end

    add_index :rate_plan_mappings, :channex_rate_plan_id, unique: true
  end
end
```

```ruby
# db/migrate/xxx_create_webhook_events.rb
class CreateWebhookEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :webhook_events do |t|
      t.references :hotel, foreign_key: true, type: :uuid
      t.string :event_type, null: false
      t.json :payload, null: false
      t.integer :status, null: false, default: 0  # enum
      t.text :error_message
      t.references :booking, foreign_key: true
      t.datetime :processed_at

      t.timestamps
    end

    add_index :webhook_events, :status
    add_index :webhook_events, :event_type
  end
end
```

### 필드 상세

#### hotels 확장 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `channex_api_key` | string | nullable | Channex API 키 |
| `channex_property_id` | string | unique | Channex 숙소 ID |

#### bookings OTA 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `channex_booking_id` | string | unique | Channex 예약 ID |
| `ota_source` | string | nullable | OTA 이름 (Airbnb, Booking.com 등) |
| `system_id` | string | nullable | OTA 시스템 ID |
| `ota_reservation_code` | string | nullable | OTA 예약 코드 |
| `revision_id` | string | nullable | 예약 수정 버전 ID |
| `payment_collect` | integer(enum) | nullable | 0=property, 1=ota |
| `payment_type` | integer(enum) | nullable | 0=credit_card, 1=bank_transfer, 2=cash |
| `commission` | integer | nullable | 수수료 (원화) |
| `price_details` | json | nullable | 일별 가격 상세 |
| `guarantee` | json | nullable | 카드 정보 (마스킹) |

#### webhook_events 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `hotel_id` | uuid | FK, nullable | 호텔 FK |
| `event_type` | string | NOT NULL | 이벤트 타입 (booking, booking_unmapped_room 등) |
| `payload` | json | NOT NULL | 원본 웹훅 데이터 |
| `status` | integer(enum) | NOT NULL, default: 0 | 0=pending, 1=processed, 2=failed |
| `error_message` | text | nullable | 에러 메시지 |
| `booking_id` | bigint | FK, nullable | 생성된 예약 FK |
| `processed_at` | datetime | nullable | 처리 완료 시각 |

### 완료 기준
```bash
bin/rails db:migrate
bin/rails db:migrate:status  # 모든 마이그레이션 확인
```

### Commit Message
```
feat: create channex integration database schema
```

---

## Step 8.2: Models
**Branch**: `feat/phase-8-step-2-models`

### 작업 내용
- [ ] Booking 모델 OTA 확장
- [ ] WebhookEvent 모델 구현
- [ ] RatePlanMapping 모델 구현
- [ ] RoomMapping 모델 구현
- [ ] Hotel 모델 연관관계 추가

### Booking Model OTA 확장

```ruby
# app/models/booking.rb 추가
class Booking < ApplicationRecord
  # ... 기존 코드 ...

  enum :payment_collect, { property: 0, ota: 1 }, _prefix: true
  enum :payment_type, { credit_card: 0, bank_transfer: 1, cash: 2 }, _prefix: true

  scope :from_ota, -> { where.not(channex_booking_id: nil) }
  scope :direct_only, -> { where(channex_booking_id: nil) }

  def from_ota?
    channex_booking_id.present?
  end

  def nightly_prices
    return [] unless price_details.present?
    price_details.map { |pd| { date: pd['date'], amount: pd['amount'] } }
  end
end
```

### WebhookEvent Model

```ruby
# app/models/webhook_event.rb
class WebhookEvent < ApplicationRecord
  belongs_to :hotel, optional: true
  belongs_to :booking, optional: true

  enum :status, { pending: 0, processed: 1, failed: 2 }

  validates :event_type, presence: true
  validates :payload, presence: true

  scope :recent, -> { order(created_at: :desc) }
  scope :unprocessed, -> { where(status: :pending) }

  def mark_processed!(booking: nil)
    update!(status: :processed, processed_at: Time.current, booking: booking)
  end

  def mark_failed!(message)
    update!(status: :failed, error_message: message)
  end
end
```

### RatePlanMapping Model

```ruby
# app/models/rate_plan_mapping.rb
class RatePlanMapping < ApplicationRecord
  belongs_to :hotel

  validates :channex_rate_plan_id, presence: true, uniqueness: true
  validates :default_rate, presence: true, numericality: { only_integer: true, greater_than: 0 }
end
```

### RoomMapping Model

```ruby
# app/models/room_mapping.rb
class RoomMapping < ApplicationRecord
  belongs_to :hotel
  belongs_to :room

  validates :channex_room_type_id, presence: true, uniqueness: true
  validates :room_id, uniqueness: { scope: :hotel_id }
end
```

### Hotel 연관관계 추가

```ruby
# app/models/hotel.rb 추가
has_many :room_mappings, dependent: :destroy
has_many :rate_plan_mappings, dependent: :destroy
has_many :webhook_events, dependent: :destroy

def channex_configured?
  channex_api_key.present? && channex_property_id.present?
end
```

### 완료 기준
```bash
bin/rails test test/models/webhook_event_test.rb
bin/rails test test/models/room_mapping_test.rb
bin/rails test test/models/rate_plan_mapping_test.rb
```

### Commit Message
```
feat: implement Channex-related models with OTA support
```

---

## Step 8.3: Controllers/Services
**Branch**: `feat/phase-8-step-3-controllers`

### 작업 내용
- [ ] Channex::Client API 클라이언트 구현
- [ ] Channex::WebhookProcessor 서비스 구현
- [ ] Channex::BookingCreator 서비스 구현
- [ ] Channex::BedAllocator 서비스 구현
- [ ] Channex::AvailabilitySyncService 구현
- [ ] Webhooks::ChannexController 구현
- [ ] ChannexController 구현
- [ ] 라우팅 설정

### Channex::Client

```ruby
# app/services/channex/client.rb
module Channex
  class Client
    BASE_URL = 'https://app.channex.io/api/v1'.freeze

    def initialize(api_key:)
      @api_key = api_key
    end

    # 가용성 업데이트
    def update_availability(property_id:, room_type_id:, dates:)
      post("/properties/#{property_id}/availability", {
        values: dates.map do |date, availability|
          {
            property_id: property_id,
            room_type_id: room_type_id,
            date: date,
            availability: availability
          }
        end
      })
    end

    # 가격 업데이트
    def update_rates(rate_plan_id:, dates:)
      put("/rate_plans/#{rate_plan_id}/restrictions", {
        values: dates.map do |date, rate|
          {
            date: date,
            rate: rate,
            min_stay_arrival: 1,
            closed: false
          }
        end
      })
    end

    # 예약 조회
    def get_booking(booking_id)
      get("/bookings/#{booking_id}")
    end

    private

    def get(path)
      request(:get, path)
    end

    def post(path, body)
      request(:post, path, body)
    end

    def put(path, body)
      request(:put, path, body)
    end

    def request(method, path, body = nil)
      conn = Faraday.new(url: BASE_URL) do |f|
        f.headers['api-key'] = @api_key
        f.headers['Content-Type'] = 'application/json'
        f.request :json
        f.response :json
        f.adapter Faraday.default_adapter
      end

      response = case method
                 when :get then conn.get(path)
                 when :post then conn.post(path, body.to_json)
                 when :put then conn.put(path, body.to_json)
                 end

      handle_response(response)
    end

    def handle_response(response)
      case response.status
      when 200..299
        { success: true, data: response.body }
      when 429
        raise RateLimitError, "API rate limit exceeded"
      else
        raise ApiError, "API error: #{response.status} - #{response.body}"
      end
    end

    class ApiError < StandardError; end
    class RateLimitError < ApiError; end
  end
end
```

### Channex::WebhookProcessor

```ruby
# app/services/channex/webhook_processor.rb
module Channex
  class WebhookProcessor
    def initialize(payload:)
      @payload = payload
      @event = nil
    end

    def call
      # 1. 이벤트 로깅
      @event = WebhookEvent.create!(
        event_type: @payload['event'],
        payload: @payload,
        status: :pending
      )

      # 2. 호텔 식별
      property_id = extract_property_id
      hotel = Hotel.find_by(channex_property_id: property_id)

      unless hotel
        @event.mark_failed!("Hotel not found for property_id: #{property_id}")
        return { success: false, error: "Hotel not found" }
      end

      @event.update!(hotel: hotel)

      # 3. 이벤트 타입별 처리
      case @payload['event']
      when 'booking'
        process_booking_event(hotel)
      when 'booking_unmapped_room'
        process_unmapped_room_event(hotel)
      else
        @event.mark_failed!("Unknown event type: #{@payload['event']}")
        { success: false, error: "Unknown event type" }
      end
    rescue => e
      @event&.mark_failed!(e.message)
      { success: false, error: e.message }
    end

    private

    def extract_property_id
      @payload.dig('payload', 'property_id') ||
        @payload.dig('payload', 'booking', 'property_id')
    end

    def process_booking_event(hotel)
      booking_data = @payload.dig('payload', 'booking')
      status = booking_data['status']

      case status
      when 'new', 'modified'
        result = BookingCreator.new(hotel: hotel, booking_data: booking_data).call
        if result[:success]
          @event.mark_processed!(booking: result[:booking])
          AvailabilitySyncJob.perform_later(hotel.id, result[:booking].bed_id)
        else
          @event.mark_failed!(result[:error])
        end
        result
      when 'cancelled'
        result = cancel_booking(hotel, booking_data)
        @event.mark_processed! if result[:success]
        result
      end
    end

    def process_unmapped_room_event(hotel)
      @event.mark_failed!("Room type not mapped")
      { success: false, error: "Room type not mapped" }
    end

    def cancel_booking(hotel, booking_data)
      booking = hotel.bookings.find_by(channex_booking_id: booking_data['id'])
      return { success: false, error: "Booking not found" } unless booking

      booking.destroy
      { success: true }
    end
  end
end
```

### Channex::BookingCreator

```ruby
# app/services/channex/booking_creator.rb
module Channex
  class BookingCreator
    def initialize(hotel:, booking_data:)
      @hotel = hotel
      @data = booking_data
    end

    def call
      existing = @hotel.bookings.find_by(channex_booking_id: @data['id'])

      booking = existing || @hotel.bookings.build
      booking.assign_attributes(map_attributes)

      if booking.bed_id.nil?
        bed = allocate_bed
        booking.bed_id = bed&.id
      end

      if booking.save
        { success: true, booking: booking }
      else
        { success: false, error: booking.errors.full_messages.join(', ') }
      end
    end

    private

    def map_attributes
      customer = @data['customer'] || {}
      room = @data['rooms']&.first || {}
      occupancy = room['occupancy'] || {}

      {
        channex_booking_id: @data['id'],
        revision_id: @data['revision_id'],
        system_id: @data['system_id'],
        ota_reservation_code: @data['ota_reservation_code'],
        ota_source: @data['ota_name'],
        platform: normalize_platform(@data['ota_name']),

        check_in_date: @data['arrival_date'],
        check_out_date: @data['departure_date'],
        arrival_hour: @data['arrival_hour'],

        guest_name: customer['name'],
        guest_surname: customer['surname'],
        guest_email: customer['mail'],
        guest_phone: customer['phone'],
        guest_country: customer['country'],
        gender: determine_gender(room),

        occupancy_adults: occupancy['adults'] || 1,
        occupancy_children: occupancy['children'] || 0,

        total_price: calculate_total_price(room),
        currency: @data['currency'] || 'KRW',
        price_details: room['days'],

        commission: @data.dig('ota_commission', 'amount'),
        notes: @data['notes'],
        guarantee: mask_card_info(@data['guarantee'])
      }
    end

    def normalize_platform(ota_name)
      mapping = {
        'Airbnb' => 'airbnb',
        'Hostelworld' => 'hostelworld',
        'Booking.com' => 'booking',
        'Agoda' => 'agoda'
      }
      mapping[ota_name] || 'other'
    end

    def determine_gender(room)
      room_type_id = room['room_type_id']
      room_mapping = @hotel.room_mappings.find_by(channex_room_type_id: room_type_id)
      room_mapping&.room&.gender || 'mixed'
    end

    def calculate_total_price(room)
      days = room['days'] || []
      days.sum { |d| d['amount'].to_i }
    end

    def mask_card_info(guarantee)
      return nil unless guarantee
      {
        card_type: guarantee['card_type'],
        last_four: guarantee['card_number']&.last(4),
        expiry: guarantee['expiry_date']
      }
    end

    def allocate_bed
      room_type_id = @data.dig('rooms', 0, 'room_type_id')
      room_mapping = @hotel.room_mappings.find_by(channex_room_type_id: room_type_id)

      return nil unless room_mapping

      check_in = Date.parse(@data['arrival_date'])
      check_out = Date.parse(@data['departure_date'])
      nights = (check_out - check_in).to_i
      gender = determine_gender(@data['rooms']&.first || {})

      BedAllocator.new(
        room: room_mapping.room,
        check_in: check_in,
        check_out: check_out,
        nights: nights,
        gender: gender
      ).call
    end
  end
end
```

### Channex::BedAllocator

```ruby
# app/services/channex/bed_allocator.rb
module Channex
  class BedAllocator
    LONG_STAY_THRESHOLD = 7

    def initialize(room:, check_in:, check_out:, nights:, gender:)
      @room = room
      @check_in = check_in
      @check_out = check_out
      @nights = nights
      @gender = gender
    end

    def call
      available_beds = find_available_beds
      return nil if available_beds.empty?

      if @nights >= LONG_STAY_THRESHOLD
        available_beds.max_by(&:score)
      else
        available_beds.min_by(&:score)
      end
    end

    private

    def find_available_beds
      beds = @room.beds

      beds = beds.select do |bed|
        bed.room.gender == @gender || bed.room.gender == 'mixed'
      end

      beds.select { |bed| bed.available?(@check_in, @check_out) }
    end
  end
end
```

### Channex::AvailabilitySyncService

```ruby
# app/services/channex/availability_sync_service.rb
module Channex
  class AvailabilitySyncService
    SYNC_DAYS = 500

    def initialize(hotel:, room_mapping: nil)
      @hotel = hotel
      @room_mappings = room_mapping ? [room_mapping] : @hotel.room_mappings.includes(:room)
    end

    def call
      return { success: false, error: "Channex not configured" } unless configured?

      client = Client.new(api_key: @hotel.channex_api_key)
      start_date = Date.current
      end_date = start_date + SYNC_DAYS.days

      @room_mappings.each do |mapping|
        sync_room_availability(client, mapping, start_date, end_date)
      end

      { success: true }
    rescue Client::ApiError => e
      { success: false, error: e.message }
    end

    private

    def configured?
      @hotel.channex_api_key.present? && @hotel.channex_property_id.present?
    end

    def sync_room_availability(client, mapping, start_date, end_date)
      (start_date..end_date).each_slice(50) do |date_chunk|
        dates = calculate_availability(mapping.room, date_chunk)

        client.update_availability(
          property_id: @hotel.channex_property_id,
          room_type_id: mapping.channex_room_type_id,
          dates: dates
        )

        sleep(0.1)
      end
    end

    def calculate_availability(room, dates)
      dates.each_with_object({}) do |date, hash|
        total_beds = room.beds.count
        booked_beds = room.beds.joins(:bookings)
                          .where("bookings.check_in_date <= ? AND bookings.check_out_date > ?", date, date)
                          .distinct
                          .count

        hash[date.to_s] = [total_beds - booked_beds, 0].max
      end
    end
  end
end
```

### Webhooks::ChannexController

```ruby
# app/controllers/webhooks/channex_controller.rb
module Webhooks
  class ChannexController < ActionController::API
    skip_before_action :verify_authenticity_token, raise: false

    def create
      result = Channex::WebhookProcessor.new(payload: webhook_params).call

      if result[:success]
        render json: {
          success: true,
          booking_id: result[:booking]&.id,
          bed_assigned: result[:booking]&.bed&.name
        }
      else
        render json: { success: false, error: result[:error] }, status: :unprocessable_entity
      end
    end

    private

    def webhook_params
      params.permit!.to_h
    end
  end
end
```

### ChannexController

```ruby
# app/controllers/channex_controller.rb
class ChannexController < ApplicationController
  include HotelAuthorization

  def status
    @configured = current_hotel.channex_configured?
    @mappings = current_hotel.room_mappings.includes(:room)
    @rate_plans = current_hotel.rate_plan_mappings
  end

  def sync_availability
    result = Channex::AvailabilitySyncService.new(hotel: current_hotel).call

    if result[:success]
      redirect_to channex_status_path, notice: "가용성이 동기화되었습니다"
    else
      redirect_to channex_status_path, alert: result[:error]
    end
  end

  def mappings
    @mappings = current_hotel.room_mappings.includes(:room)
  end

  def create_mapping
    mapping = current_hotel.room_mappings.build(mapping_params)

    if mapping.save
      redirect_to channex_mappings_path, notice: "매핑이 생성되었습니다"
    else
      flash[:alert] = mapping.errors.full_messages.join(', ')
      redirect_to channex_mappings_path
    end
  end

  def destroy_mapping
    mapping = current_hotel.room_mappings.find(params[:id])
    mapping.destroy
    redirect_to channex_mappings_path, notice: "매핑이 삭제되었습니다"
  end

  private

  def mapping_params
    params.require(:room_mapping).permit(:room_id, :channex_room_type_id)
  end
end
```

### 라우팅

```ruby
# config/routes.rb 추가
namespace :webhooks do
  post :channex, to: 'channex#create'
end

scope :channex do
  get :status, to: 'channex#status', as: :channex_status
  post 'sync/availability', to: 'channex#sync_availability', as: :channex_sync_availability
  get :mappings, to: 'channex#mappings', as: :channex_mappings
  post :mappings, to: 'channex#create_mapping'
  delete 'mappings/:id', to: 'channex#destroy_mapping', as: :channex_destroy_mapping
end

resources :webhook_events, only: [:index]
```

### 완료 기준
```bash
bin/rails routes | grep channex
bin/rails routes | grep webhook
bin/rails test test/controllers/webhooks/channex_controller_test.rb
bin/rails test test/services/channex/
```

### Commit Message
```
feat: implement Channex API client, webhook processor, and controllers
```

---

## Step 8.4: Views
**Branch**: `feat/phase-8-step-4-views`

### 작업 내용
- [ ] Channex 설정 상태 페이지
- [ ] 룸타입 매핑 관리 UI
- [ ] 웹훅 이벤트 로그 뷰
- [ ] Turbo Frame 적용

### Channex 설정 상태 페이지

```erb
<!-- app/views/channex/status.html.erb -->
<div class="channex-status">
  <h1>Channex 연동 설정</h1>

  <div class="status-card mb-6 p-4 rounded <%= @configured ? 'bg-green-100' : 'bg-yellow-100' %>">
    <h3 class="font-bold">연동 상태</h3>
    <p class="text-lg">
      <% if @configured %>
        <span class="text-green-600">연동됨</span>
      <% else %>
        <span class="text-yellow-600">미설정</span>
      <% end %>
    </p>
    <% if @configured %>
      <p class="text-sm text-gray-600">Property ID: <%= current_hotel.channex_property_id %></p>
    <% end %>
  </div>

  <% if @configured %>
    <div class="actions mb-6">
      <%= button_to "가용성 동기화 (500일)", channex_sync_availability_path,
                    method: :post, class: "btn btn-primary",
                    data: { confirm: "전체 가용성을 동기화합니다. 시간이 소요될 수 있습니다." } %>
    </div>

    <div class="mappings-section mb-6">
      <h2 class="text-xl font-bold mb-4">룸타입 매핑</h2>
      <%= link_to "매핑 관리", channex_mappings_path, class: "btn btn-secondary" %>

      <table class="table mt-4 w-full">
        <thead>
          <tr>
            <th>내부 객실</th>
            <th>Channex Room Type ID</th>
          </tr>
        </thead>
        <tbody>
          <% @mappings.each do |mapping| %>
            <tr>
              <td><%= mapping.room.name %></td>
              <td><%= mapping.channex_room_type_id %></td>
            </tr>
          <% end %>
          <% if @mappings.empty? %>
            <tr>
              <td colspan="2" class="text-gray-500">매핑된 룸타입이 없습니다</td>
            </tr>
          <% end %>
        </tbody>
      </table>
    </div>

    <div class="rate-plans-section">
      <h2 class="text-xl font-bold mb-4">요금제 매핑</h2>
      <table class="table w-full">
        <thead>
          <tr>
            <th>Channex Rate Plan ID</th>
            <th>기본 요금</th>
          </tr>
        </thead>
        <tbody>
          <% @rate_plans.each do |rp| %>
            <tr>
              <td><%= rp.channex_rate_plan_id %></td>
              <td><%= number_to_currency(rp.default_rate, unit: '₩', precision: 0) %></td>
            </tr>
          <% end %>
          <% if @rate_plans.empty? %>
            <tr>
              <td colspan="2" class="text-gray-500">매핑된 요금제가 없습니다</td>
            </tr>
          <% end %>
        </tbody>
      </table>
    </div>
  <% else %>
    <div class="setup-guide p-4 bg-gray-100 rounded">
      <h3 class="font-bold mb-2">Channex 연동 설정 방법</h3>
      <ol class="list-decimal list-inside">
        <li>Channex 계정에서 API 키를 발급받습니다</li>
        <li>호텔 설정에서 API 키와 Property ID를 입력합니다</li>
        <li>룸타입 매핑을 설정합니다</li>
      </ol>
    </div>
  <% end %>
</div>
```

### 룸타입 매핑 관리 페이지

```erb
<!-- app/views/channex/mappings.html.erb -->
<div class="mappings-page">
  <h1>룸타입 매핑 관리</h1>

  <%= link_to "← 설정으로 돌아가기", channex_status_path, class: "text-blue-600 mb-4 inline-block" %>

  <!-- 새 매핑 추가 폼 -->
  <div class="add-mapping-form p-4 bg-gray-50 rounded mb-6">
    <h3 class="font-bold mb-4">새 매핑 추가</h3>

    <%= form_with url: channex_mappings_path, method: :post do |f| %>
      <div class="grid grid-cols-3 gap-4">
        <div>
          <%= f.label :room_id, "내부 객실", class: "block text-sm font-medium" %>
          <%= f.collection_select :room_id, current_hotel.rooms.order(:name), :id, :name,
                                  { prompt: "객실 선택" }, class: "mt-1 block w-full rounded border-gray-300" %>
        </div>

        <div>
          <%= f.label :channex_room_type_id, "Channex Room Type ID", class: "block text-sm font-medium" %>
          <%= f.text_field :channex_room_type_id, placeholder: "rt_xxxxx",
                           class: "mt-1 block w-full rounded border-gray-300" %>
        </div>

        <div class="flex items-end">
          <%= f.submit "매핑 추가", class: "btn btn-primary" %>
        </div>
      </div>
    <% end %>
  </div>

  <!-- 기존 매핑 목록 -->
  <div class="mappings-list">
    <h3 class="font-bold mb-4">현재 매핑</h3>

    <table class="table w-full">
      <thead>
        <tr>
          <th>내부 객실</th>
          <th>층</th>
          <th>성별</th>
          <th>침대 수</th>
          <th>Channex Room Type ID</th>
          <th>액션</th>
        </tr>
      </thead>
      <tbody>
        <% @mappings.each do |mapping| %>
          <tr>
            <td><%= mapping.room.name %></td>
            <td><%= mapping.room.floor %>층</td>
            <td><%= mapping.room.gender %></td>
            <td><%= mapping.room.beds.count %></td>
            <td class="font-mono text-sm"><%= mapping.channex_room_type_id %></td>
            <td>
              <%= button_to "삭제", channex_destroy_mapping_path(mapping),
                            method: :delete, class: "text-red-600",
                            data: { confirm: "이 매핑을 삭제하시겠습니까?" } %>
            </td>
          </tr>
        <% end %>
        <% if @mappings.empty? %>
          <tr>
            <td colspan="6" class="text-gray-500 text-center py-4">매핑이 없습니다</td>
          </tr>
        <% end %>
      </tbody>
    </table>
  </div>
</div>
```

### 웹훅 이벤트 로그 뷰

```erb
<!-- app/views/webhook_events/index.html.erb -->
<div class="webhook-events">
  <h1>웹훅 이벤트 로그</h1>

  <!-- 필터 -->
  <div class="filters mb-4 flex gap-4">
    <%= link_to "전체", webhook_events_path,
                class: "btn #{params[:status].blank? ? 'btn-primary' : 'btn-secondary'}" %>
    <%= link_to "대기중", webhook_events_path(status: 'pending'),
                class: "btn #{params[:status] == 'pending' ? 'btn-primary' : 'btn-secondary'}" %>
    <%= link_to "처리됨", webhook_events_path(status: 'processed'),
                class: "btn #{params[:status] == 'processed' ? 'btn-primary' : 'btn-secondary'}" %>
    <%= link_to "실패", webhook_events_path(status: 'failed'),
                class: "btn #{params[:status] == 'failed' ? 'btn-primary' : 'btn-secondary'}" %>
  </div>

  <!-- 이벤트 목록 -->
  <div class="events-list">
    <% @events.each do |event| %>
      <div class="event-item p-4 border rounded mb-2 status-<%= event.status %>">
        <div class="flex justify-between items-start">
          <div>
            <span class="font-bold"><%= event.event_type %></span>
            <span class="ml-2 px-2 py-1 text-xs rounded
                        <%= event.processed? ? 'bg-green-100 text-green-800' :
                            event.failed? ? 'bg-red-100 text-red-800' :
                            'bg-yellow-100 text-yellow-800' %>">
              <%= event.status %>
            </span>
          </div>
          <span class="text-sm text-gray-500"><%= event.created_at.strftime('%Y-%m-%d %H:%M:%S') %></span>
        </div>

        <% if event.booking %>
          <p class="mt-2 text-sm">
            예약: <%= link_to event.booking.guest_name, booking_path(event.booking), class: "text-blue-600" %>
            (<%= event.booking.check_in_date %> ~ <%= event.booking.check_out_date %>)
          </p>
        <% end %>

        <% if event.failed? && event.error_message.present? %>
          <p class="mt-2 text-sm text-red-600">
            에러: <%= event.error_message %>
          </p>
        <% end %>

        <details class="mt-2">
          <summary class="text-sm text-gray-500 cursor-pointer">원본 데이터 보기</summary>
          <pre class="mt-2 p-2 bg-gray-100 text-xs overflow-auto max-h-40"><%= JSON.pretty_generate(event.payload) %></pre>
        </details>
      </div>
    <% end %>

    <% if @events.empty? %>
      <p class="text-gray-500 text-center py-8">이벤트가 없습니다</p>
    <% end %>
  </div>
</div>
```

### 완료 기준
```bash
bin/rails server
# /channex/status 접속 확인
# /channex/mappings 접속 확인
# /webhook_events 접속 확인
```

### Commit Message
```
feat: implement Channex settings and webhook events views
```

---

## Step 8.5: Tests & Background Jobs
**Branch**: `feat/phase-8-step-5-tests`

### 작업 내용
- [ ] WebhookEvent 모델 테스트
- [ ] Channex 서비스 테스트
- [ ] Controller 테스트
- [ ] AvailabilitySyncJob 구현
- [ ] Fixtures 추가

### AvailabilitySyncJob

```ruby
# app/jobs/availability_sync_job.rb
class AvailabilitySyncJob < ApplicationJob
  queue_as :default

  def perform(hotel_id, bed_id = nil)
    hotel = Hotel.find(hotel_id)
    return unless hotel.channex_configured?

    if bed_id
      bed = Bed.find(bed_id)
      room_mapping = hotel.room_mappings.find_by(room: bed.room)
      Channex::AvailabilitySyncService.new(hotel: hotel, room_mapping: room_mapping).call if room_mapping
    else
      Channex::AvailabilitySyncService.new(hotel: hotel).call
    end
  end
end
```

### WebhookEvent 테스트

```ruby
# test/models/webhook_event_test.rb
require "test_helper"

class WebhookEventTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:roaming_tiger)
  end

  test "valid webhook event" do
    event = WebhookEvent.new(
      event_type: "booking",
      payload: { "event" => "booking" },
      status: :pending
    )
    assert event.valid?
  end

  test "requires event_type" do
    event = WebhookEvent.new(payload: {})
    assert_not event.valid?
    assert_includes event.errors[:event_type], "can't be blank"
  end

  test "requires payload" do
    event = WebhookEvent.new(event_type: "booking")
    assert_not event.valid?
    assert_includes event.errors[:payload], "can't be blank"
  end

  test "mark_processed updates status and timestamp" do
    event = WebhookEvent.create!(
      event_type: "booking",
      payload: { "test" => true },
      status: :pending
    )

    event.mark_processed!

    assert event.processed?
    assert_not_nil event.processed_at
  end

  test "mark_failed updates status and error message" do
    event = WebhookEvent.create!(
      event_type: "booking",
      payload: { "test" => true },
      status: :pending
    )

    event.mark_failed!("Test error")

    assert event.failed?
    assert_equal "Test error", event.error_message
  end

  test "recent scope orders by created_at desc" do
    WebhookEvent.create!(event_type: "booking", payload: { "order" => 1 })
    sleep 0.01
    WebhookEvent.create!(event_type: "booking", payload: { "order" => 2 })

    events = WebhookEvent.recent
    assert_equal 2, events.first.payload["order"]
  end
end
```

### WebhookProcessor 테스트

```ruby
# test/services/channex/webhook_processor_test.rb
require "test_helper"

module Channex
  class WebhookProcessorTest < ActiveSupport::TestCase
    setup do
      @hotel = hotels(:roaming_tiger)
      @hotel.update!(
        channex_api_key: "test_api_key",
        channex_property_id: "prop_test123"
      )
    end

    test "creates webhook event on processing" do
      payload = {
        "event" => "booking",
        "payload" => {
          "property_id" => "prop_test123",
          "booking" => {
            "id" => "ch_booking_001",
            "status" => "new",
            "arrival_date" => Date.tomorrow.to_s,
            "departure_date" => (Date.tomorrow + 3).to_s,
            "customer" => { "name" => "Test Guest" },
            "rooms" => [{ "occupancy" => { "adults" => 1 } }]
          }
        }
      }

      assert_difference("WebhookEvent.count") do
        WebhookProcessor.new(payload: payload).call
      end
    end

    test "fails when hotel not found" do
      payload = {
        "event" => "booking",
        "payload" => {
          "property_id" => "unknown_property",
          "booking" => {}
        }
      }

      result = WebhookProcessor.new(payload: payload).call

      assert_not result[:success]
      assert_equal "Hotel not found", result[:error]
    end

    test "creates booking on new booking event" do
      @room = rooms(:mixed_dorm)
      @hotel.room_mappings.create!(room: @room, channex_room_type_id: "rt_test")

      payload = {
        "event" => "booking",
        "payload" => {
          "property_id" => "prop_test123",
          "booking" => {
            "id" => "ch_booking_002",
            "status" => "new",
            "arrival_date" => Date.tomorrow.to_s,
            "departure_date" => (Date.tomorrow + 3).to_s,
            "ota_name" => "Airbnb",
            "customer" => {
              "name" => "John",
              "surname" => "Doe",
              "mail" => "john@example.com"
            },
            "rooms" => [{
              "room_type_id" => "rt_test",
              "occupancy" => { "adults" => 1, "children" => 0 },
              "days" => [
                { "date" => Date.tomorrow.to_s, "amount" => 35000 },
                { "date" => (Date.tomorrow + 1).to_s, "amount" => 35000 },
                { "date" => (Date.tomorrow + 2).to_s, "amount" => 35000 }
              ]
            }]
          }
        }
      }

      assert_difference("Booking.count") do
        result = WebhookProcessor.new(payload: payload).call
        assert result[:success]
      end

      booking = Booking.last
      assert_equal "ch_booking_002", booking.channex_booking_id
      assert_equal "John", booking.guest_name
      assert_equal "airbnb", booking.platform
      assert_equal 105000, booking.total_price
    end

    test "cancels booking on cancelled event" do
      booking = @hotel.bookings.create!(
        channex_booking_id: "ch_cancel_001",
        check_in_date: Date.tomorrow,
        check_out_date: Date.tomorrow + 2,
        guest_name: "To Cancel",
        gender: :male,
        platform: "airbnb"
      )

      payload = {
        "event" => "booking",
        "payload" => {
          "property_id" => "prop_test123",
          "booking" => {
            "id" => "ch_cancel_001",
            "status" => "cancelled"
          }
        }
      }

      assert_difference("Booking.count", -1) do
        result = WebhookProcessor.new(payload: payload).call
        assert result[:success]
      end
    end
  end
end
```

### Controller 테스트

```ruby
# test/controllers/webhooks/channex_controller_test.rb
require "test_helper"

module Webhooks
  class ChannexControllerTest < ActionDispatch::IntegrationTest
    setup do
      @hotel = hotels(:roaming_tiger)
      @hotel.update!(
        channex_api_key: "test_key",
        channex_property_id: "prop_test"
      )
    end

    test "receives webhook and creates event" do
      payload = {
        event: "booking",
        payload: {
          property_id: "prop_test",
          booking: {
            id: "ch_test_001",
            status: "new",
            arrival_date: Date.tomorrow.to_s,
            departure_date: (Date.tomorrow + 2).to_s,
            customer: { name: "Test" },
            rooms: [{ occupancy: { adults: 1 } }]
          }
        }
      }

      assert_difference("WebhookEvent.count") do
        post webhooks_channex_url, params: payload, as: :json
      end

      assert_response :success
    end

    test "returns error for unknown property" do
      payload = {
        event: "booking",
        payload: {
          property_id: "unknown",
          booking: {}
        }
      }

      post webhooks_channex_url, params: payload, as: :json

      assert_response :unprocessable_entity
      json = JSON.parse(response.body)
      assert_equal false, json["success"]
    end
  end
end
```

### Fixtures

```yaml
# test/fixtures/webhook_events.yml
booking_received:
  hotel: roaming_tiger
  event_type: booking
  payload:
    event: booking
    payload:
      booking:
        id: ch_fixture_001
  status: 1  # processed
  processed_at: <%= Time.current %>

pending_event:
  event_type: booking
  payload:
    event: booking
  status: 0  # pending

failed_event:
  hotel: roaming_tiger
  event_type: booking_unmapped_room
  payload:
    event: booking_unmapped_room
  status: 2  # failed
  error_message: "Room type not mapped"
```

```yaml
# test/fixtures/room_mappings.yml
mixed_dorm_mapping:
  hotel: roaming_tiger
  room: mixed_dorm
  channex_room_type_id: rt_mixed_001
```

### 완료 기준
```bash
bin/rails test test/models/webhook_event_test.rb
bin/rails test test/services/channex/
bin/rails test test/controllers/webhooks/
# 0 failures, 0 errors
```

### Commit Message
```
test: add Channex integration tests and background job
```

---

## Phase 8 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 8.1 | Database Schema | :white_large_square: |
| 8.2 | Models | :white_large_square: |
| 8.3 | Controllers/Services | :white_large_square: |
| 8.4 | Views | :white_large_square: |
| 8.5 | Tests & Background Jobs | :white_large_square: |

---

## 다음 Phase 연결

Phase 8 완료 후:
- Phase 9에서 Channex Message API로 게스트 커뮤니케이션 연동
- Phase 10에서 OTA별 예약 통계 대시보드에 통합
