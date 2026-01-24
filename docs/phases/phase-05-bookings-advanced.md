# Phase 5: Bookings Advanced (예약 고급)

## 1. 개요

### 1.1 목표
침대 교환, 예약 병합/분할, 자동 침대 최적화 기능 구현.

### 1.2 의존성
- Phase 4 (예약 기본) - `bookings` 테이블 필요

### 1.3 예상 작업량
- 모델: 3개 (BookingMergeGroup, BookingMergeLink, BedOptimizationSetting)
- 서비스: 4개 (SwapService, MergeService, SplitService, OptimizationService)
- 컨트롤러: 1개 (Bookings::AdvancedController)
- 마이그레이션: 4개

---

## 2. 데이터 모델

### 2.1 bookings 테이블 확장

```ruby
# db/migrate/xxx_add_advanced_fields_to_bookings.rb
class AddAdvancedFieldsToBookings < ActiveRecord::Migration[7.1]
  def change
    add_column :bookings, :notification_sent_at, :datetime
    add_column :bookings, :ai_analysis, :json
    add_column :bookings, :ai_analyzed_at, :datetime

    add_index :bookings, :notification_sent_at
  end
end
```

### 2.2 booking_merge_groups 테이블

```ruby
# db/migrate/xxx_create_booking_merge_groups.rb
class CreateBookingMergeGroups < ActiveRecord::Migration[7.1]
  def change
    create_table :booking_merge_groups do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.integer :reason, null: false, default: 0  # enum
      t.references :created_by, null: false, foreign_key: { to_table: :users }

      t.timestamps
    end
  end
end
```

### 2.3 booking_merge_links 테이블

```ruby
# db/migrate/xxx_create_booking_merge_links.rb
class CreateBookingMergeLinks < ActiveRecord::Migration[7.1]
  def change
    create_table :booking_merge_links do |t|
      t.references :merge_group, null: false, foreign_key: { to_table: :booking_merge_groups }
      t.references :booking, null: false, foreign_key: true
      t.integer :position, null: false

      t.timestamps
    end

    add_index :booking_merge_links, [:merge_group_id, :position], unique: true
    add_index :booking_merge_links, :booking_id, unique: true
  end
end
```

### 2.4 bed_optimization_settings 테이블

```ruby
# db/migrate/xxx_create_bed_optimization_settings.rb
class CreateBedOptimizationSettings < ActiveRecord::Migration[7.1]
  def change
    create_table :bed_optimization_settings, id: false do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid, primary_key: true
      t.boolean :enabled, null: false, default: true
      t.boolean :allow_auto_swap, null: false, default: true
      t.boolean :allow_priority_realloc, null: false, default: true
      t.integer :max_swaps_per_booking, null: false, default: 5
      t.integer :cutoff_hour, null: false, default: 14

      t.timestamps
    end
  end
end
```

---

## 3. Model 구현

### 3.1 BookingMergeGroup Model

```ruby
# app/models/booking_merge_group.rb
class BookingMergeGroup < ApplicationRecord
  belongs_to :hotel
  belongs_to :created_by, class_name: 'User'
  has_many :booking_merge_links, foreign_key: :merge_group_id, dependent: :destroy
  has_many :bookings, through: :booking_merge_links

  enum reason: { same_guest: 0, extend_stay: 1 }

  validates :reason, presence: true
  validate :all_bookings_same_bed
  validate :bookings_are_consecutive
  validate :minimum_two_bookings, on: :create

  # 병합된 예약의 전체 기간
  def date_range
    return nil if bookings.empty?
    bookings.minimum(:check_in_date)..bookings.maximum(:check_out_date)
  end

  # 병합된 예약의 총 숙박일
  def total_nights
    bookings.sum { |b| b.nights }
  end

  # 병합된 예약의 총 가격
  def total_price
    bookings.sum(&:total_price)
  end

  # 내부 경계 날짜들 (청소 스킵 대상)
  def internal_boundaries
    sorted = bookings.order(:check_in_date)
    sorted[0..-2].map(&:check_out_date)
  end

  private

  def all_bookings_same_bed
    return if bookings.empty?

    bed_ids = bookings.map(&:bed_id).uniq
    if bed_ids.size > 1
      errors.add(:base, "모든 예약이 같은 침대여야 합니다")
    end
  end

  def bookings_are_consecutive
    return if bookings.size < 2

    sorted = bookings.sort_by(&:check_in_date)
    sorted.each_cons(2) do |prev_booking, next_booking|
      unless prev_booking.check_out_date == next_booking.check_in_date
        errors.add(:base, "예약들이 연속되어야 합니다")
        break
      end
    end
  end

  def minimum_two_bookings
    if bookings.size < 2
      errors.add(:base, "최소 2개의 예약이 필요합니다")
    end
  end
end
```

### 3.2 BookingMergeLink Model

```ruby
# app/models/booking_merge_link.rb
class BookingMergeLink < ApplicationRecord
  belongs_to :merge_group, class_name: 'BookingMergeGroup'
  belongs_to :booking

  validates :booking_id, uniqueness: true  # 하나의 예약은 하나의 병합 그룹에만
  validates :position, uniqueness: { scope: :merge_group_id }
end
```

### 3.3 BedOptimizationSetting Model

```ruby
# app/models/bed_optimization_setting.rb
class BedOptimizationSetting < ApplicationRecord
  self.primary_key = :hotel_id

  belongs_to :hotel

  validates :max_swaps_per_booking, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 20 }
  validates :cutoff_hour, numericality: { only_integer: true, in: 0..23 }

  def self.for_hotel(hotel)
    find_or_create_by(hotel: hotel)
  end
end
```

### 3.4 Booking Model 확장

```ruby
# app/models/booking.rb 에 추가
class Booking < ApplicationRecord
  # ... 기존 코드 ...

  has_one :merge_link, class_name: 'BookingMergeLink', dependent: :destroy
  has_one :merge_group, through: :merge_link

  # 병합된 예약인지 확인
  def merged?
    merge_link.present?
  end

  # 같은 병합 그룹의 다른 예약들
  def merged_siblings
    return Booking.none unless merged?
    merge_group.bookings.where.not(id: id)
  end

  # 게스트 가치 계산 (최적화용)
  def guest_value
    base = average_nightly_rate || 0
    base += 10000 if platform == 'direct'  # 직접 예약 보너스
    base += 5000 if returning_guest?       # 재방문 보너스
    base
  end

  # 재방문 게스트 여부
  def returning_guest?
    return false unless guest_email.present?
    hotel.bookings
         .where(guest_email: guest_email)
         .where("check_out_date < ?", check_in_date)
         .exists?
  end

  # 당일 이동 가능 여부
  def movable_today?
    return true unless check_in_date == Date.current
    return true if Time.current.hour < optimization_cutoff_hour
    notification_sent_at.nil?
  end

  private

  def optimization_cutoff_hour
    BedOptimizationSetting.for_hotel(hotel).cutoff_hour
  end
end
```

---

## 4. 서비스 구현

### 4.1 침대 교환 서비스 (SwapService)

```ruby
# app/services/bookings/swap_service.rb
module Bookings
  class SwapService
    Result = Struct.new(:success?, :error, :swapped_bookings, keyword_init: true)

    def initialize(source_booking:, target_bookings:)
      @source = source_booking
      @targets = Array(target_bookings)
    end

    def call
      validate!

      ActiveRecord::Base.transaction do
        original_bed = @source.bed_id

        # 소스 → 타겟의 침대로
        @source.update!(bed_id: @targets.first.bed_id)

        # 타겟들 → 소스의 원래 침대로
        @targets.each { |t| t.update!(bed_id: original_bed) }
      end

      Result.new(success?: true, swapped_bookings: [@source] + @targets)
    rescue ValidationError => e
      Result.new(success?: false, error: e.message)
    rescue ActiveRecord::RecordInvalid => e
      Result.new(success?: false, error: e.message)
    end

    private

    def validate!
      # 같은 호텔인지 확인
      hotel_ids = ([@source] + @targets).map(&:hotel_id).uniq
      raise ValidationError, "모든 예약이 같은 호텔이어야 합니다" if hotel_ids.size > 1

      # 날짜 겹침 확인 (교환 가능하려면 겹쳐야 함)
      @targets.each do |target|
        unless dates_overlap?(@source, target)
          raise ValidationError, "교환하려면 예약 날짜가 겹쳐야 합니다"
        end
      end

      # 성별 호환성 확인
      [@source, *@targets].each do |booking|
        target_bed = booking == @source ? @targets.first.bed : @source.bed
        unless gender_compatible?(booking.gender, target_bed.room.gender)
          raise ValidationError, "성별이 호환되지 않는 침대로 교환할 수 없습니다"
        end
      end
    end

    def dates_overlap?(booking1, booking2)
      booking1.check_in_date < booking2.check_out_date &&
        booking1.check_out_date > booking2.check_in_date
    end

    def gender_compatible?(guest_gender, room_gender)
      room_gender == 'mixed' || guest_gender == room_gender
    end

    class ValidationError < StandardError; end
  end
end
```

### 4.2 예약 병합 서비스 (MergeService)

```ruby
# app/services/bookings/merge_service.rb
module Bookings
  class MergeService
    Result = Struct.new(:success?, :error, :merge_group, keyword_init: true)

    def initialize(bookings:, reason:, created_by:)
      @bookings = bookings
      @reason = reason
      @created_by = created_by
    end

    def call
      validate!

      merge_group = nil

      ActiveRecord::Base.transaction do
        merge_group = BookingMergeGroup.create!(
          hotel: @bookings.first.hotel,
          reason: @reason,
          created_by: @created_by
        )

        sorted = @bookings.sort_by(&:check_in_date)
        sorted.each_with_index do |booking, index|
          BookingMergeLink.create!(
            merge_group: merge_group,
            booking: booking,
            position: index
          )
        end
      end

      Result.new(success?: true, merge_group: merge_group)
    rescue ValidationError => e
      Result.new(success?: false, error: e.message)
    rescue ActiveRecord::RecordInvalid => e
      Result.new(success?: false, error: e.message)
    end

    private

    def validate!
      raise ValidationError, "최소 2개의 예약이 필요합니다" if @bookings.size < 2

      # 같은 침대인지
      bed_ids = @bookings.map(&:bed_id).uniq
      raise ValidationError, "모든 예약이 같은 침대여야 합니다" if bed_ids.size > 1
      raise ValidationError, "침대가 배정되지 않은 예약은 병합할 수 없습니다" if bed_ids.include?(nil)

      # 이미 병합된 예약이 있는지
      if @bookings.any?(&:merged?)
        raise ValidationError, "이미 병합된 예약이 포함되어 있습니다"
      end

      # 연속성 확인
      sorted = @bookings.sort_by(&:check_in_date)
      sorted.each_cons(2) do |prev_b, next_b|
        unless prev_b.check_out_date == next_b.check_in_date
          raise ValidationError, "예약들이 연속되어야 합니다 (#{prev_b.check_out_date} != #{next_b.check_in_date})"
        end
      end
    end

    class ValidationError < StandardError; end
  end
end
```

### 4.3 예약 분할 서비스 (SplitService)

```ruby
# app/services/bookings/split_service.rb
module Bookings
  class SplitService
    Result = Struct.new(:success?, :error, :original_booking, :new_booking, keyword_init: true)

    def initialize(booking:, split_date:)
      @booking = booking
      @split_date = split_date.to_date
    end

    def call
      validate!

      new_booking = nil

      ActiveRecord::Base.transaction do
        # 가격 분할 계산
        original_nights = (@split_date - @booking.check_in_date).to_i
        new_nights = (@booking.check_out_date - @split_date).to_i
        total_nights = @booking.nights

        original_price = nil
        new_price = nil

        if @booking.total_price
          # 비율로 분배
          original_price = (@booking.total_price * original_nights.to_f / total_nights).round
          new_price = @booking.total_price - original_price
        end

        # 원본 예약 수정
        original_check_out = @booking.check_out_date
        @booking.update!(
          check_out_date: @split_date,
          total_price: original_price
        )

        # 새 예약 생성
        new_booking = @booking.dup
        new_booking.assign_attributes(
          check_in_date: @split_date,
          check_out_date: original_check_out,
          total_price: new_price
        )
        new_booking.save!
      end

      Result.new(success?: true, original_booking: @booking, new_booking: new_booking)
    rescue ValidationError => e
      Result.new(success?: false, error: e.message)
    rescue ActiveRecord::RecordInvalid => e
      Result.new(success?: false, error: e.message)
    end

    private

    def validate!
      raise ValidationError, "최소 2박 이상의 예약만 분할할 수 있습니다" if @booking.nights < 2

      unless @split_date > @booking.check_in_date && @split_date < @booking.check_out_date
        raise ValidationError, "분할 날짜는 체크인과 체크아웃 사이여야 합니다"
      end

      if @booking.merged?
        raise ValidationError, "병합된 예약은 분할할 수 없습니다 (먼저 병합 해제 필요)"
      end
    end

    class ValidationError < StandardError; end
  end
end
```

### 4.4 자동 최적화 서비스 (OptimizationService)

```ruby
# app/services/bookings/optimization_service.rb
module Bookings
  class OptimizationService
    Result = Struct.new(:success?, :error, :changes, :stats, keyword_init: true)

    def initialize(hotel:, date_range:, dry_run: false)
      @hotel = hotel
      @date_range = date_range
      @dry_run = dry_run
      @settings = BedOptimizationSetting.for_hotel(hotel)
      @changes = []
    end

    def call
      return Result.new(success?: false, error: "최적화가 비활성화되어 있습니다") unless @settings.enabled

      bookings = fetch_bookings
      beds = fetch_beds

      optimized_assignments = run_greedy_algorithm(bookings, beds)

      unless @dry_run
        apply_changes(optimized_assignments)
      end

      Result.new(
        success?: true,
        changes: @changes,
        stats: calculate_stats(bookings, optimized_assignments)
      )
    rescue => e
      Result.new(success?: false, error: e.message)
    end

    private

    def fetch_bookings
      @hotel.bookings
            .assigned
            .for_date_range(@date_range.first, @date_range.last)
            .includes(:bed)
            .select { |b| b.movable_today? }
    end

    def fetch_beds
      @hotel.rooms.joins(:beds).includes(:beds).flat_map(&:beds)
    end

    def run_greedy_algorithm(bookings, beds)
      # 게스트 가치 내림차순 정렬
      sorted_bookings = bookings.sort_by { |b| -b.guest_value }

      assignments = {}
      bed_schedules = Hash.new { |h, k| h[k] = [] }

      sorted_bookings.each do |booking|
        # 가용한 침대 중 점수 높은 순으로 시도
        available_beds = beds.select do |bed|
          gender_compatible?(booking.gender, bed.room.gender) &&
            !overlaps_schedule?(bed_schedules[bed.id], booking)
        end

        best_bed = available_beds.max_by(&:score)

        if best_bed
          assignments[booking.id] = best_bed.id
          bed_schedules[best_bed.id] << [booking.check_in_date, booking.check_out_date]
        else
          # 가용 침대 없음 - 현재 배정 유지
          assignments[booking.id] = booking.bed_id
        end
      end

      assignments
    end

    def gender_compatible?(guest_gender, room_gender)
      room_gender == 'mixed' || guest_gender == room_gender
    end

    def overlaps_schedule?(schedule, booking)
      schedule.any? do |check_in, check_out|
        booking.check_in_date < check_out && booking.check_out_date > check_in
      end
    end

    def apply_changes(assignments)
      ActiveRecord::Base.transaction do
        assignments.each do |booking_id, new_bed_id|
          booking = Booking.find(booking_id)
          next if booking.bed_id == new_bed_id

          old_bed = booking.bed
          new_bed = Bed.find(new_bed_id)

          booking.update!(bed_id: new_bed_id)

          @changes << {
            booking_id: booking_id,
            guest_name: booking.guest_name,
            from_bed: old_bed.display_name,
            to_bed: new_bed.display_name
          }
        end
      end
    end

    def calculate_stats(bookings, assignments)
      original_score = bookings.sum { |b| b.guest_value * b.bed.score }
      optimized_score = bookings.sum do |b|
        new_bed = Bed.find(assignments[b.id])
        b.guest_value * new_bed.score
      end

      {
        total_bookings: bookings.size,
        changes_made: @changes.size,
        original_score: original_score,
        optimized_score: optimized_score,
        improvement: ((optimized_score - original_score).to_f / original_score * 100).round(2)
      }
    end
  end
end
```

---

## 5. API 엔드포인트

### 5.1 침대 교환

#### POST /bookings/swap
두 예약의 침대 교환

**Request Body**:
```json
{
  "source_booking_id": 1,
  "target_booking_ids": [2]
}
```

**Success Response (200)**:
```json
{
  "success": true,
  "swapped_bookings": [
    { "id": 1, "bed_id": 5, "bed_name": "302A" },
    { "id": 2, "bed_id": 3, "bed_name": "301A" }
  ]
}
```

**Error Response (422)**:
```json
{
  "success": false,
  "error": "성별이 호환되지 않는 침대로 교환할 수 없습니다"
}
```

---

### 5.2 예약 병합

#### POST /bookings/merge
연속 예약 병합

**Request Body**:
```json
{
  "booking_ids": [1, 2, 3],
  "reason": "same_guest"
}
```

**Success Response (201)**:
```json
{
  "success": true,
  "merge_group": {
    "id": 1,
    "reason": "same_guest",
    "bookings": [
      { "id": 1, "check_in_date": "2026-01-20", "check_out_date": "2026-01-23" },
      { "id": 2, "check_in_date": "2026-01-23", "check_out_date": "2026-01-26" },
      { "id": 3, "check_in_date": "2026-01-26", "check_out_date": "2026-01-28" }
    ],
    "total_nights": 8,
    "total_price": 240000
  }
}
```

---

#### DELETE /bookings/merge/:group_id
병합 해제

**Success Response (200)**:
```json
{
  "success": true,
  "unmerged_booking_ids": [1, 2, 3]
}
```

---

### 5.3 예약 분할

#### POST /bookings/:id/split
예약 분할

**Request Body**:
```json
{
  "split_date": "2026-01-25"
}
```

**Success Response (201)**:
```json
{
  "success": true,
  "original_booking": {
    "id": 1,
    "check_in_date": "2026-01-20",
    "check_out_date": "2026-01-25",
    "total_price": 150000
  },
  "new_booking": {
    "id": 10,
    "check_in_date": "2026-01-25",
    "check_out_date": "2026-01-28",
    "total_price": 90000
  }
}
```

---

### 5.4 자동 최적화

#### POST /bookings/optimize
자동 침대 최적화 실행

**Request Body**:
```json
{
  "start_date": "2026-01-20",
  "end_date": "2026-02-20",
  "dry_run": true
}
```

**Success Response (200)**:
```json
{
  "success": true,
  "dry_run": true,
  "stats": {
    "total_bookings": 45,
    "changes_made": 8,
    "original_score": 450000,
    "optimized_score": 485000,
    "improvement": 7.78
  },
  "changes": [
    {
      "booking_id": 5,
      "guest_name": "홍길동",
      "from_bed": "301A",
      "to_bed": "302B"
    }
  ]
}
```

---

### 5.5 최적화 설정

#### GET /settings/bed_optimization
설정 조회

**Response**:
```json
{
  "enabled": true,
  "allow_auto_swap": true,
  "allow_priority_realloc": true,
  "max_swaps_per_booking": 5,
  "cutoff_hour": 14
}
```

---

#### PATCH /settings/bed_optimization
설정 수정

**Request Body**:
```json
{
  "bed_optimization_setting": {
    "enabled": true,
    "cutoff_hour": 12
  }
}
```

---

## 6. 컨트롤러 구현

```ruby
# app/controllers/bookings/advanced_controller.rb
module Bookings
  class AdvancedController < ApplicationController
    before_action :require_admin_or_owner

    def swap
      source = current_hotel.bookings.find(params[:source_booking_id])
      targets = current_hotel.bookings.where(id: params[:target_booking_ids])

      result = SwapService.new(source_booking: source, target_bookings: targets).call

      if result.success?
        render json: {
          success: true,
          swapped_bookings: result.swapped_bookings.map { |b| booking_json(b) }
        }
      else
        render json: { success: false, error: result.error }, status: :unprocessable_entity
      end
    end

    def merge
      bookings = current_hotel.bookings.where(id: params[:booking_ids])

      result = MergeService.new(
        bookings: bookings,
        reason: params[:reason],
        created_by: current_user
      ).call

      if result.success?
        render json: {
          success: true,
          merge_group: merge_group_json(result.merge_group)
        }, status: :created
      else
        render json: { success: false, error: result.error }, status: :unprocessable_entity
      end
    end

    def unmerge
      merge_group = current_hotel.booking_merge_groups.find(params[:group_id])
      booking_ids = merge_group.booking_ids

      merge_group.destroy!

      render json: { success: true, unmerged_booking_ids: booking_ids }
    end

    def split
      booking = current_hotel.bookings.find(params[:id])

      result = SplitService.new(booking: booking, split_date: params[:split_date]).call

      if result.success?
        render json: {
          success: true,
          original_booking: booking_json(result.original_booking),
          new_booking: booking_json(result.new_booking)
        }, status: :created
      else
        render json: { success: false, error: result.error }, status: :unprocessable_entity
      end
    end

    def optimize
      date_range = Date.parse(params[:start_date])..Date.parse(params[:end_date])
      dry_run = params[:dry_run] == true || params[:dry_run] == 'true'

      result = OptimizationService.new(
        hotel: current_hotel,
        date_range: date_range,
        dry_run: dry_run
      ).call

      if result.success?
        render json: {
          success: true,
          dry_run: dry_run,
          stats: result.stats,
          changes: result.changes
        }
      else
        render json: { success: false, error: result.error }, status: :unprocessable_entity
      end
    end

    private

    def booking_json(booking)
      {
        id: booking.id,
        guest_name: booking.guest_name,
        check_in_date: booking.check_in_date,
        check_out_date: booking.check_out_date,
        bed_id: booking.bed_id,
        bed_name: booking.bed&.display_name,
        total_price: booking.total_price
      }
    end

    def merge_group_json(group)
      {
        id: group.id,
        reason: group.reason,
        bookings: group.bookings.order(:check_in_date).map { |b| booking_json(b) },
        total_nights: group.total_nights,
        total_price: group.total_price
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
  namespace :bookings do
    post :swap
    post :merge
    delete 'merge/:group_id', to: 'advanced#unmerge', as: :unmerge
    post ':id/split', to: 'advanced#split', as: :split
    post :optimize
  end

  namespace :settings do
    resource :bed_optimization, only: [:show, :update]
  end
end
```

---

## 8. 뷰 컴포넌트

### 8.1 침대 교환 다이얼로그

```erb
<!-- app/views/bookings/_swap_dialog.html.erb -->
<div class="modal" data-controller="swap-dialog">
  <div class="modal-content">
    <h3>침대 교환</h3>

    <div class="swap-source">
      <h4>교환할 예약</h4>
      <div class="booking-card" data-swap-dialog-target="source">
        <!-- 동적으로 채워짐 -->
      </div>
    </div>

    <div class="swap-arrow">⇄</div>

    <div class="swap-targets">
      <h4>교환 대상</h4>
      <div data-swap-dialog-target="targets">
        <!-- 겹치는 날짜의 다른 예약들 표시 -->
      </div>
    </div>

    <div class="modal-actions">
      <button data-action="swap-dialog#execute" class="btn-primary">교환</button>
      <button data-action="swap-dialog#close" class="btn-secondary">취소</button>
    </div>
  </div>
</div>
```

### 8.2 예약 병합 다이얼로그

```erb
<!-- app/views/bookings/_merge_dialog.html.erb -->
<div class="modal" data-controller="merge-dialog">
  <div class="modal-content">
    <h3>예약 병합</h3>

    <p class="description">
      같은 게스트의 연속 예약을 병합하면 중간 청소를 건너뛸 수 있습니다.
    </p>

    <div class="merge-bookings" data-merge-dialog-target="bookings">
      <!-- 선택된 예약들 표시 -->
    </div>

    <div class="merge-reason">
      <label>병합 사유</label>
      <select data-merge-dialog-target="reason">
        <option value="same_guest">같은 게스트</option>
        <option value="extend_stay">숙박 연장</option>
      </select>
    </div>

    <div class="merge-summary" data-merge-dialog-target="summary">
      <!-- 병합 결과 미리보기 -->
    </div>

    <div class="modal-actions">
      <button data-action="merge-dialog#execute" class="btn-primary">병합</button>
      <button data-action="merge-dialog#close" class="btn-secondary">취소</button>
    </div>
  </div>
</div>
```

### 8.3 병합된 예약 캘린더 표시

```erb
<!-- 캘린더에서 병합된 예약은 하나의 연속 바로 표시 -->
<% if booking.merged? %>
  <div class="booking-bar merged"
       style="width: calc(<%= merged_width(booking) %> * var(--cell-width));">
    <span class="guest-name"><%= booking.guest_name %></span>
    <span class="merged-indicator">병합됨</span>

    <!-- 내부 경계선 -->
    <% booking.merge_group.internal_boundaries.each do |boundary_date| %>
      <div class="internal-boundary"
           style="left: calc(<%= days_from_start(boundary_date) %> * var(--cell-width));">
      </div>
    <% end %>
  </div>
<% end %>
```

### 8.4 예약 분할 UI

```erb
<!-- app/views/bookings/_split_dialog.html.erb -->
<div class="modal" data-controller="split-dialog">
  <div class="modal-content">
    <h3>예약 분할</h3>

    <div class="booking-info">
      <p>게스트: <strong data-split-dialog-target="guestName"></strong></p>
      <p>현재 기간: <span data-split-dialog-target="dateRange"></span></p>
      <p>총 가격: <span data-split-dialog-target="totalPrice"></span></p>
    </div>

    <div class="split-date-picker">
      <label>분할 날짜 선택</label>
      <input type="date"
             data-split-dialog-target="splitDate"
             data-action="change->split-dialog#updatePreview">
    </div>

    <div class="split-preview" data-split-dialog-target="preview">
      <!-- 분할 결과 미리보기 -->
      <div class="preview-section">
        <h4>예약 1 (원본)</h4>
        <p>기간: <span data-split-dialog-target="originalDates"></span></p>
        <p>예상 가격: <span data-split-dialog-target="originalPrice"></span></p>
      </div>
      <div class="preview-section">
        <h4>예약 2 (신규)</h4>
        <p>기간: <span data-split-dialog-target="newDates"></span></p>
        <p>예상 가격: <span data-split-dialog-target="newPrice"></span></p>
      </div>
    </div>

    <div class="modal-actions">
      <button data-action="split-dialog#execute" class="btn-primary">분할</button>
      <button data-action="split-dialog#close" class="btn-secondary">취소</button>
    </div>
  </div>
</div>
```

---

## 9. 테스트 시나리오

### 9.1 침대 교환 테스트

```ruby
# test/services/bookings/swap_service_test.rb

test "swaps beds between two bookings" do
  booking1 = create_booking(bed: @bed_a, check_in: "2026-01-20", check_out: "2026-01-25")
  booking2 = create_booking(bed: @bed_b, check_in: "2026-01-22", check_out: "2026-01-27")

  result = Bookings::SwapService.new(
    source_booking: booking1,
    target_bookings: [booking2]
  ).call

  assert result.success?
  assert_equal @bed_b.id, booking1.reload.bed_id
  assert_equal @bed_a.id, booking2.reload.bed_id
end

test "fails when bookings don't overlap" do
  booking1 = create_booking(bed: @bed_a, check_in: "2026-01-20", check_out: "2026-01-22")
  booking2 = create_booking(bed: @bed_b, check_in: "2026-01-25", check_out: "2026-01-27")

  result = Bookings::SwapService.new(
    source_booking: booking1,
    target_bookings: [booking2]
  ).call

  assert_not result.success?
  assert_match /겹쳐야/, result.error
end

test "fails when gender incompatible" do
  male_bed = create_bed(room: create_room(gender: "male"))
  female_booking = create_booking(bed: @bed_a, gender: "female", check_in: "2026-01-20", check_out: "2026-01-25")
  male_booking = create_booking(bed: male_bed, gender: "male", check_in: "2026-01-22", check_out: "2026-01-27")

  result = Bookings::SwapService.new(
    source_booking: female_booking,
    target_bookings: [male_booking]
  ).call

  assert_not result.success?
  assert_match /성별/, result.error
end
```

### 9.2 예약 병합 테스트

```ruby
# test/services/bookings/merge_service_test.rb

test "merges consecutive bookings" do
  b1 = create_booking(bed: @bed, check_in: "2026-01-20", check_out: "2026-01-23")
  b2 = create_booking(bed: @bed, check_in: "2026-01-23", check_out: "2026-01-26")

  result = Bookings::MergeService.new(
    bookings: [b1, b2],
    reason: :same_guest,
    created_by: @user
  ).call

  assert result.success?
  assert_equal 2, result.merge_group.bookings.count
  assert b1.reload.merged?
  assert b2.reload.merged?
end

test "fails when bookings not consecutive" do
  b1 = create_booking(bed: @bed, check_in: "2026-01-20", check_out: "2026-01-23")
  b2 = create_booking(bed: @bed, check_in: "2026-01-25", check_out: "2026-01-28")  # 갭 있음

  result = Bookings::MergeService.new(
    bookings: [b1, b2],
    reason: :same_guest,
    created_by: @user
  ).call

  assert_not result.success?
  assert_match /연속/, result.error
end

test "fails when bookings on different beds" do
  b1 = create_booking(bed: @bed_a, check_in: "2026-01-20", check_out: "2026-01-23")
  b2 = create_booking(bed: @bed_b, check_in: "2026-01-23", check_out: "2026-01-26")

  result = Bookings::MergeService.new(
    bookings: [b1, b2],
    reason: :same_guest,
    created_by: @user
  ).call

  assert_not result.success?
  assert_match /같은 침대/, result.error
end
```

### 9.3 예약 분할 테스트

```ruby
# test/services/bookings/split_service_test.rb

test "splits booking at given date" do
  booking = create_booking(
    check_in: "2026-01-20",
    check_out: "2026-01-26",
    total_price: 180000
  )

  result = Bookings::SplitService.new(
    booking: booking,
    split_date: "2026-01-23"
  ).call

  assert result.success?
  assert_equal Date.parse("2026-01-23"), result.original_booking.check_out_date
  assert_equal Date.parse("2026-01-23"), result.new_booking.check_in_date
  assert_equal Date.parse("2026-01-26"), result.new_booking.check_out_date
  assert_equal 90000, result.original_booking.total_price  # 3박 / 6박 * 180000
  assert_equal 90000, result.new_booking.total_price       # 3박 / 6박 * 180000
end

test "fails when booking is too short" do
  booking = create_booking(check_in: "2026-01-20", check_out: "2026-01-21")  # 1박

  result = Bookings::SplitService.new(
    booking: booking,
    split_date: "2026-01-20"
  ).call

  assert_not result.success?
  assert_match /2박 이상/, result.error
end
```

### 9.4 최적화 테스트

```ruby
# test/services/bookings/optimization_service_test.rb

test "optimizes bed assignments by guest value" do
  # 고가치 게스트
  high_value = create_booking(
    bed: @low_score_bed,  # 점수 낮은 침대에 배정됨
    total_price: 300000,
    platform: "direct"
  )

  # 저가치 게스트
  low_value = create_booking(
    bed: @high_score_bed,  # 점수 높은 침대에 배정됨
    total_price: 100000,
    platform: "hostelworld"
  )

  result = Bookings::OptimizationService.new(
    hotel: @hotel,
    date_range: Date.current..Date.current + 30,
    dry_run: false
  ).call

  assert result.success?
  # 고가치 게스트가 점수 높은 침대로 이동해야 함
  assert_equal @high_score_bed.id, high_value.reload.bed_id
  assert_equal @low_score_bed.id, low_value.reload.bed_id
end

test "respects cutoff hour for today's check-ins" do
  # 14시 이후, 안내 발송된 예약은 이동 불가
  travel_to Time.zone.local(2026, 1, 22, 15, 0) do
    notified = create_booking(
      check_in: Date.current,
      notification_sent_at: 1.hour.ago
    )

    result = Bookings::OptimizationService.new(
      hotel: @hotel,
      date_range: Date.current..Date.current + 30,
      dry_run: true
    ).call

    # notified 예약은 변경 대상에 포함되지 않아야 함
    assert_not result.changes.any? { |c| c[:booking_id] == notified.id }
  end
end
```

---

## 10. 완료 조건 (Checklist)

- [ ] bookings 테이블 확장 마이그레이션
- [ ] booking_merge_groups 테이블 마이그레이션
- [ ] booking_merge_links 테이블 마이그레이션
- [ ] bed_optimization_settings 테이블 마이그레이션
- [ ] BookingMergeGroup 모델 구현
- [ ] BookingMergeLink 모델 구현
- [ ] BedOptimizationSetting 모델 구현
- [ ] Booking 모델 확장 (merged?, guest_value 등)
- [ ] SwapService 구현
- [ ] MergeService 구현
- [ ] SplitService 구현
- [ ] OptimizationService 구현
- [ ] Bookings::AdvancedController 구현
- [ ] 라우팅 설정
- [ ] 침대 교환 다이얼로그 구현
- [ ] 예약 병합 다이얼로그 구현
- [ ] 예약 분할 UI 구현
- [ ] 최적화 설정 페이지 구현
- [ ] 캘린더에서 병합된 예약 시각화
- [ ] 침대 교환 정상 동작 확인
- [ ] 예약 병합/해제 정상 동작 확인
- [ ] 예약 분할 시 가격 분배 확인
- [ ] 당일 14시 이후 자동 이동 불가 확인
- [ ] 모든 테스트 케이스 통과

---

## 11. 다음 Phase 연결

Phase 5 완료 후:
- Phase 6에서 병합된 예약의 내부 경계일에 청소 스킵 처리
- Phase 8에서 OTA 예약 수신 시 자동 침대 배정에 최적화 로직 활용
