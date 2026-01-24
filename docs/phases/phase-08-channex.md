# Phase 8: Channex Integration (채널 매니저 연동)

## 1. 개요

### 1.1 목표
Channex를 통한 OTA 예약 동기화, 가용성/가격 푸시 구현.

### 1.2 의존성
- Phase 4 (예약 기본)
- Phase 5 (예약 고급)

### 1.3 예상 작업량
- 모델 확장: 2개 (Hotel, Booking)
- 신규 모델: 2개 (RatePlanMapping, WebhookEvent)
- 서비스: 4개
- 컨트롤러: 2개
- 백그라운드 잡: 2개
- 마이그레이션: 4개

---

## 2. 데이터 모델

### 2.1 hotels 테이블 확장

```ruby
# db/migrate/xxx_add_channex_fields_to_hotels.rb
class AddChannexFieldsToHotels < ActiveRecord::Migration[7.1]
  def change
    add_column :hotels, :channex_api_key, :string
    add_column :hotels, :channex_property_id, :string

    add_index :hotels, :channex_property_id, unique: true
  end
end
```

### 2.2 bookings 테이블 OTA 필드 확장

```ruby
# db/migrate/xxx_add_ota_fields_to_bookings.rb
class AddOtaFieldsToBookings < ActiveRecord::Migration[7.1]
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

### 2.3 rate_plan_mappings 테이블

```ruby
# db/migrate/xxx_create_rate_plan_mappings.rb
class CreateRatePlanMappings < ActiveRecord::Migration[7.1]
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

### 2.4 webhook_events 테이블

```ruby
# db/migrate/xxx_create_webhook_events.rb
class CreateWebhookEvents < ActiveRecord::Migration[7.1]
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

---

## 3. Model 확장

### 3.1 Booking Model OTA 확장

```ruby
# app/models/booking.rb 추가
class Booking < ApplicationRecord
  # ... 기존 코드 ...

  enum payment_collect: { property: 0, ota: 1 }, _prefix: true
  enum payment_type: { credit_card: 0, bank_transfer: 1, cash: 2 }, _prefix: true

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

### 3.2 WebhookEvent Model

```ruby
# app/models/webhook_event.rb
class WebhookEvent < ApplicationRecord
  belongs_to :hotel, optional: true
  belongs_to :booking, optional: true

  enum status: { pending: 0, processed: 1, failed: 2 }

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

### 3.3 RatePlanMapping Model

```ruby
# app/models/rate_plan_mapping.rb
class RatePlanMapping < ApplicationRecord
  belongs_to :hotel

  validates :channex_rate_plan_id, presence: true, uniqueness: true
  validates :default_rate, presence: true, numericality: { only_integer: true, greater_than: 0 }
end
```

---

## 4. Channex API 클라이언트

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

---

## 5. 핵심 서비스

### 5.1 웹훅 처리 서비스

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
          # 가용성 동기화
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

    def cancel_booking(hotel, booking_data)
      booking = hotel.bookings.find_by(channex_booking_id: booking_data['id'])
      return { success: false, error: "Booking not found" } unless booking

      booking.destroy
      { success: true }
    end
  end
end
```

### 5.2 예약 생성 서비스

```ruby
# app/services/channex/booking_creator.rb
module Channex
  class BookingCreator
    def initialize(hotel:, booking_data:)
      @hotel = hotel
      @data = booking_data
    end

    def call
      # 기존 예약 확인 (수정인 경우)
      existing = @hotel.bookings.find_by(channex_booking_id: @data['id'])

      booking = existing || @hotel.bookings.build
      booking.assign_attributes(map_attributes)

      # 자동 침대 배정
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
      # 룸 타입이나 메타데이터에서 성별 추출
      # 기본값: mixed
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
      # 카드 번호 마스킹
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

### 5.3 침대 자동 배정 서비스

```ruby
# app/services/channex/bed_allocator.rb
module Channex
  class BedAllocator
    LONG_STAY_THRESHOLD = 7  # 7박 이상 = 장기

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

      # 장기 숙박: 하단 침대 우선 (높은 점수)
      # 단기 숙박: 상단 침대 우선 (낮은 점수)
      if @nights >= LONG_STAY_THRESHOLD
        available_beds.max_by(&:score)
      else
        available_beds.min_by(&:score)
      end
    end

    private

    def find_available_beds
      beds = @room.beds

      # 성별 필터
      beds = beds.select do |bed|
        bed.room.gender == @gender || bed.room.gender == 'mixed'
      end

      # 가용성 필터
      beds.select { |bed| bed.available?(@check_in, @check_out) }
    end
  end
end
```

### 5.4 가용성 동기화 서비스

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
      # 50일씩 청크로 분할 (타임아웃 방지)
      (start_date..end_date).each_slice(50) do |date_chunk|
        dates = calculate_availability(mapping.room, date_chunk)

        client.update_availability(
          property_id: @hotel.channex_property_id,
          room_type_id: mapping.channex_room_type_id,
          dates: dates
        )

        sleep(0.1)  # Rate limiting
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

---

## 6. API 엔드포인트

### 6.1 웹훅 수신

#### POST /webhooks/channex
Channex 웹훅 엔드포인트

**Request Body** (예시 - 새 예약):
```json
{
  "event": "booking",
  "payload": {
    "booking": {
      "id": "ch_123456",
      "property_id": "prop_abc",
      "status": "new",
      "arrival_date": "2026-01-25",
      "departure_date": "2026-01-28",
      "ota_name": "Airbnb",
      "customer": {
        "name": "John",
        "surname": "Doe",
        "mail": "john@example.com",
        "phone": "+1234567890",
        "country": "US"
      },
      "rooms": [
        {
          "room_type_id": "rt_xyz",
          "occupancy": { "adults": 2, "children": 0 },
          "days": [
            { "date": "2026-01-25", "amount": 35000 },
            { "date": "2026-01-26", "amount": 35000 },
            { "date": "2026-01-27", "amount": 35000 }
          ]
        }
      ]
    }
  }
}
```

**Response (200)**:
```json
{
  "success": true,
  "booking_id": 123,
  "bed_assigned": "301A"
}
```

---

### 6.2 수동 동기화

#### POST /channex/sync/availability
가용성 수동 동기화

**Response**:
```json
{
  "success": true,
  "synced_rooms": 4,
  "synced_days": 500
}
```

---

#### POST /channex/sync/rates
가격 수동 동기화

**Response**:
```json
{
  "success": true,
  "synced_rate_plans": 2
}
```

---

### 6.3 매핑 관리

#### GET /channex/mappings
룸타입 매핑 목록

---

#### POST /channex/mappings
룸타입 매핑 생성

**Request Body**:
```json
{
  "room_id": 1,
  "channex_room_type_id": "rt_xyz"
}
```

---

#### DELETE /channex/mappings/:id
매핑 삭제

---

### 6.4 웹훅 이벤트 로그

#### GET /webhook_events
웹훅 이벤트 로그 조회

**Query Parameters**:
- `status`: pending/processed/failed
- `limit`: 개수 (default: 50)

**Response**:
```json
{
  "events": [
    {
      "id": 1,
      "event_type": "booking",
      "status": "processed",
      "booking_id": 123,
      "created_at": "2026-01-22T10:00:00Z",
      "processed_at": "2026-01-22T10:00:05Z"
    }
  ]
}
```

---

## 7. 컨트롤러 구현

```ruby
# app/controllers/webhooks/channex_controller.rb
module Webhooks
  class ChannexController < ActionController::API
    skip_before_action :verify_authenticity_token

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

```ruby
# app/controllers/channex_controller.rb
class ChannexController < ApplicationController
  before_action :require_owner

  def status
    @configured = current_hotel.channex_api_key.present?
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

---

## 8. 백그라운드 잡

```ruby
# app/jobs/availability_sync_job.rb
class AvailabilitySyncJob < ApplicationJob
  queue_as :default

  def perform(hotel_id, bed_id = nil)
    hotel = Hotel.find(hotel_id)
    return unless hotel.channex_api_key.present?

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

---

## 9. 라우팅

```ruby
# config/routes.rb
Rails.application.routes.draw do
  namespace :webhooks do
    post :channex, to: 'channex#create'
  end

  namespace :channex do
    get :status
    post 'sync/availability', to: 'channex#sync_availability'
    post 'sync/rates', to: 'channex#sync_rates'
    get :mappings
    post :mappings, to: 'channex#create_mapping'
    delete 'mappings/:id', to: 'channex#destroy_mapping'
  end

  resources :webhook_events, only: [:index]
end
```

---

## 10. 에러 처리

| 에러 코드 | 상황 | 처리 방법 |
|----------|------|----------|
| `INVALID_PAYLOAD` | 웹훅 데이터 파싱 실패 | 원본 저장 + 수동 처리 대기열 |
| `HOTEL_NOT_FOUND` | property_id 매핑 실패 | 에러 로그 + 관리자 알림 |
| `ROOM_TYPE_NOT_MAPPED` | 룸타입 매핑 없음 | 예약 생성 (bed_id=null) |
| `API_TIMEOUT` | Channex API 타임아웃 | 재시도 (최대 3회) |
| `RATE_LIMIT` | API 호출 한도 초과 | 지수 백오프 대기 |

---

## 11. 완료 조건 (Checklist)

- [ ] hotels 테이블 Channex 필드 추가
- [ ] bookings 테이블 OTA 필드 추가
- [ ] rate_plan_mappings 테이블 생성
- [ ] webhook_events 테이블 생성
- [ ] Channex::Client 구현
- [ ] WebhookProcessor 서비스 구현
- [ ] BookingCreator 서비스 구현
- [ ] BedAllocator 서비스 구현
- [ ] AvailabilitySyncService 구현
- [ ] 웹훅 컨트롤러 구현
- [ ] Channex 설정 UI 구현
- [ ] 룸타입 매핑 관리 UI 구현
- [ ] 웹훅 이벤트 로그 뷰 구현
- [ ] Channex 웹훅 수신 및 예약 자동 생성 확인
- [ ] 자동 침대 배정 알고리즘 동작 확인
- [ ] 예약 변경 시 가용성 자동 동기화 확인
- [ ] Full Sync (500일) 동작 확인
- [ ] 웹훅 이벤트 로깅 및 에러 처리 확인
- [ ] 모든 테스트 케이스 통과

---

## 12. 다음 Phase 연결

Phase 8 완료 후:
- Phase 9에서 Channex Message API로 게스트 커뮤니케이션 연동
- Phase 10에서 OTA별 예약 통계 대시보드에 통합
