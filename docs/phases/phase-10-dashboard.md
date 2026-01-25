# Phase 10: Dashboard & Integration (대시보드 & 통합) - 5 Steps

> 전체 기능 통합, 대시보드 완성, 리포트 기능 구현

## Step 10.1: Database Schema
**Branch**: `feat/phase-10-step-1-db`

### 작업 내용
- [ ] daily_stats 테이블 생성 (일별 통계 캐싱)
- [ ] 인덱스 설정

### 마이그레이션

```ruby
# db/migrate/xxx_create_daily_stats.rb
class CreateDailyStats < ActiveRecord::Migration[8.0]
  def change
    create_table :daily_stats do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.date :date, null: false

      # 예약 통계
      t.integer :total_bookings, null: false, default: 0
      t.integer :new_bookings, null: false, default: 0
      t.integer :cancelled_bookings, null: false, default: 0
      t.integer :check_ins, null: false, default: 0
      t.integer :check_outs, null: false, default: 0

      # 점유율
      t.integer :total_beds, null: false, default: 0
      t.integer :occupied_beds, null: false, default: 0
      t.decimal :occupancy_rate, precision: 5, scale: 2

      # 수익
      t.integer :total_revenue, null: false, default: 0
      t.integer :total_commission, null: false, default: 0
      t.integer :net_revenue, null: false, default: 0

      # 플랫폼별 예약
      t.json :bookings_by_platform
      t.json :revenue_by_platform

      # 청소/세탁
      t.integer :cleaning_tasks_total, null: false, default: 0
      t.integer :cleaning_tasks_completed, null: false, default: 0
      t.integer :laundry_items_total, null: false, default: 0
      t.integer :laundry_cost, null: false, default: 0

      # 커뮤니케이션
      t.integer :messages_received, null: false, default: 0
      t.integer :messages_auto_replied, null: false, default: 0
      t.integer :hitl_sessions, null: false, default: 0

      t.timestamps
    end

    add_index :daily_stats, [:hotel_id, :date], unique: true
    add_index :daily_stats, :date
  end
end
```

### 필드 상세

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `hotel_id` | uuid | FK, NOT NULL | 호텔 FK |
| `date` | date | NOT NULL | 통계 날짜 |
| `total_bookings` | integer | NOT NULL, default: 0 | 해당 날짜 투숙 중인 총 예약 수 |
| `new_bookings` | integer | NOT NULL, default: 0 | 해당 날짜 신규 예약 수 |
| `check_ins` | integer | NOT NULL, default: 0 | 체크인 수 |
| `check_outs` | integer | NOT NULL, default: 0 | 체크아웃 수 |
| `total_beds` | integer | NOT NULL, default: 0 | 총 침대 수 |
| `occupied_beds` | integer | NOT NULL, default: 0 | 점유 침대 수 |
| `occupancy_rate` | decimal(5,2) | nullable | 점유율 (%) |
| `total_revenue` | integer | NOT NULL, default: 0 | 총 수익 (원) |
| `net_revenue` | integer | NOT NULL, default: 0 | 순 수익 (수수료 제외) |
| `bookings_by_platform` | json | nullable | 플랫폼별 예약 수 |
| `revenue_by_platform` | json | nullable | 플랫폼별 수익 |

### 완료 기준
```bash
bin/rails db:migrate
bin/rails db:migrate:status  # daily_stats 확인
```

### Commit Message
```
feat: create daily_stats table for dashboard caching
```

---

## Step 10.2: Models
**Branch**: `feat/phase-10-step-2-models`

### 작업 내용
- [ ] DailyStat 모델 구현
- [ ] Hotel 연관관계 추가
- [ ] 통계 계산 메서드 구현

### DailyStat Model

```ruby
# app/models/daily_stat.rb
class DailyStat < ApplicationRecord
  belongs_to :hotel

  validates :date, presence: true
  validates :date, uniqueness: { scope: :hotel_id }

  scope :for_period, ->(start_date, end_date) { where(date: start_date..end_date) }
  scope :recent, ->(days = 30) { where(date: (Date.current - days)..Date.current) }

  # 일별 통계 생성/갱신
  def self.generate_for(hotel, date)
    stat = find_or_initialize_by(hotel: hotel, date: date)

    stat.assign_attributes(
      total_bookings: calculate_total_bookings(hotel, date),
      new_bookings: calculate_new_bookings(hotel, date),
      cancelled_bookings: calculate_cancelled_bookings(hotel, date),
      check_ins: calculate_check_ins(hotel, date),
      check_outs: calculate_check_outs(hotel, date),
      total_beds: hotel.rooms.joins(:beds).count,
      occupied_beds: calculate_occupied_beds(hotel, date),
      total_revenue: calculate_revenue(hotel, date),
      total_commission: calculate_commission(hotel, date),
      bookings_by_platform: calculate_by_platform(hotel, date),
      revenue_by_platform: calculate_revenue_by_platform(hotel, date),
      cleaning_tasks_total: calculate_cleaning_tasks(hotel, date),
      cleaning_tasks_completed: calculate_cleaning_completed(hotel, date),
      laundry_items_total: calculate_laundry_items(hotel, date),
      laundry_cost: calculate_laundry_cost(hotel, date),
      messages_received: calculate_messages_received(hotel, date),
      messages_auto_replied: calculate_auto_replies(hotel, date),
      hitl_sessions: calculate_hitl_sessions(hotel, date)
    )

    stat.occupancy_rate = stat.total_beds > 0 ? (stat.occupied_beds.to_f / stat.total_beds * 100).round(2) : 0
    stat.net_revenue = stat.total_revenue - stat.total_commission

    stat.save!
    stat
  end

  private

  def self.calculate_total_bookings(hotel, date)
    hotel.bookings.where("check_in_date <= ? AND check_out_date > ?", date, date).count
  end

  def self.calculate_new_bookings(hotel, date)
    hotel.bookings.where("DATE(created_at) = ?", date).count
  end

  def self.calculate_cancelled_bookings(hotel, date)
    # 취소된 예약 추적 (향후 구현)
    0
  end

  def self.calculate_check_ins(hotel, date)
    hotel.bookings.where(check_in_date: date).count
  end

  def self.calculate_check_outs(hotel, date)
    hotel.bookings.where(check_out_date: date).count
  end

  def self.calculate_occupied_beds(hotel, date)
    hotel.bookings
         .where("check_in_date <= ? AND check_out_date > ?", date, date)
         .where.not(bed_id: nil)
         .count
  end

  def self.calculate_revenue(hotel, date)
    # 해당 날짜에 투숙 중인 예약의 1박 평균 가격 합계
    hotel.bookings
         .where("check_in_date <= ? AND check_out_date > ?", date, date)
         .sum { |b| b.average_nightly_rate || 0 }
  end

  def self.calculate_commission(hotel, date)
    hotel.bookings
         .where("check_in_date <= ? AND check_out_date > ?", date, date)
         .sum { |b| (b.commission || 0) / b.nights.to_f }
  end

  def self.calculate_by_platform(hotel, date)
    hotel.bookings
         .where("check_in_date <= ? AND check_out_date > ?", date, date)
         .group(:platform)
         .count
  end

  def self.calculate_revenue_by_platform(hotel, date)
    hotel.bookings
         .where("check_in_date <= ? AND check_out_date > ?", date, date)
         .group(:platform)
         .sum { |b| b.average_nightly_rate || 0 }
  end

  def self.calculate_cleaning_tasks(hotel, date)
    return 0 unless hotel.respond_to?(:cleaning_tasks)
    hotel.cleaning_tasks.where(date: date).count
  end

  def self.calculate_cleaning_completed(hotel, date)
    return 0 unless hotel.respond_to?(:cleaning_tasks)
    hotel.cleaning_tasks.where(date: date, status: :completed).count
  end

  def self.calculate_laundry_items(hotel, date)
    return 0 unless hotel.respond_to?(:laundry_orders)
    hotel.laundry_orders.where(date: date).sum(:quantity)
  end

  def self.calculate_laundry_cost(hotel, date)
    return 0 unless hotel.respond_to?(:laundry_orders)
    hotel.laundry_orders.where(date: date).sum(:total_cost)
  end

  def self.calculate_messages_received(hotel, date)
    return 0 unless hotel.respond_to?(:conversations)
    Message.joins(:conversation)
           .where(conversations: { hotel_id: hotel.id })
           .where(role: :guest)
           .where("DATE(sent_at) = ?", date)
           .count
  end

  def self.calculate_auto_replies(hotel, date)
    return 0 unless hotel.respond_to?(:conversations)
    Message.joins(:conversation)
           .where(conversations: { hotel_id: hotel.id })
           .where(is_auto_reply: true)
           .where("DATE(sent_at) = ?", date)
           .count
  end

  def self.calculate_hitl_sessions(hotel, date)
    return 0 unless hotel.respond_to?(:conversations)
    ConsultingSession.joins(conversation: :hotel)
                     .where(conversations: { hotel_id: hotel.id })
                     .where("DATE(consulting_sessions.created_at) = ?", date)
                     .count
  end
end
```

### Hotel 연관관계 추가

```ruby
# app/models/hotel.rb 추가
has_many :daily_stats, dependent: :destroy

def stats_for(date)
  daily_stats.find_by(date: date) || DailyStat.generate_for(self, date)
end

def today_stats
  stats_for(Date.current)
end
```

### 완료 기준
```bash
bin/rails test test/models/daily_stat_test.rb
```

### Commit Message
```
feat: implement DailyStat model with statistics calculation
```

---

## Step 10.3: Controllers/Services
**Branch**: `feat/phase-10-step-3-controllers`

### 작업 내용
- [ ] DashboardController 구현
- [ ] ReportsController 구현
- [ ] Reports 서비스 구현 (Bookings, Revenue, Occupancy, Cleaning, Laundry)
- [ ] DailyStatGeneratorJob 구현
- [ ] 라우팅 설정

### DashboardController

```ruby
# app/controllers/dashboard_controller.rb
class DashboardController < ApplicationController
  include HotelAuthorization

  def index
    @tab = params[:tab] || 'calendar'
    @date = parse_date(params[:date]) || Date.current

    load_stats
    load_tab_data
  end

  def calendar
    @start_date = parse_date(params[:start_date]) || Date.current
    @days = [params[:days].to_i, 60].min.then { |d| d > 0 ? d : 30 }
    @end_date = @start_date + @days.days

    @calendar_data = build_calendar_data(@start_date, @end_date)

    respond_to do |format|
      format.html { render partial: 'calendar' }
      format.json { render json: @calendar_data }
    end
  end

  def bed_assignment
    @date = parse_date(params[:date]) || Date.current
    @bed_data = build_bed_assignment_data(@date)

    respond_to do |format|
      format.html { render partial: 'bed_assignment' }
      format.json { render json: @bed_data }
    end
  end

  def list
    @bookings = current_hotel.bookings
                             .includes(:bed, bed: :room)
                             .order(:check_in_date)

    apply_list_filters

    respond_to do |format|
      format.html { render partial: 'list' }
      format.json { render json: @bookings.map { |b| booking_json(b) } }
    end
  end

  def events
    @events = current_hotel.webhook_events
                           .recent
                           .includes(:booking)
                           .limit(50)

    @events = @events.where('created_at > ?', Time.parse(params[:since])) if params[:since].present?

    respond_to do |format|
      format.html { render partial: 'events' }
      format.json { render json: { events: @events.map { |e| event_json(e) } } }
    end
  end

  private

  def load_stats
    stat = current_hotel.stats_for(@date)

    @stats = {
      checking_in: stat.check_ins,
      checking_out: stat.check_outs,
      staying: stat.total_bookings,
      occupancy_rate: stat.occupancy_rate,
      total_revenue: stat.total_revenue,
      unassigned: current_hotel.bookings.unassigned.active.count
    }
  end

  def load_tab_data
    case @tab
    when 'calendar'
      @start_date = @date.beginning_of_week
      @calendar_data = build_calendar_data(@start_date, @start_date + 30)
    when 'bed_assignment'
      @bed_data = build_bed_assignment_data(@date)
    when 'list'
      @bookings = current_hotel.bookings.order(:check_in_date).limit(100)
    when 'events'
      @events = current_hotel.webhook_events.recent.limit(50)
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

  def build_bed_assignment_data(date)
    floors = current_hotel.rooms.includes(beds: :bookings).group_by(&:floor)

    {
      date: date,
      floors: floors.map do |floor, rooms|
        {
          floor: floor,
          beds: rooms.flat_map(&:beds).map { |bed| bed_status_data(bed, date) }
        }
      end,
      summary: build_summary(date)
    }
  end

  def bed_status_data(bed, date)
    current_booking = bed.bookings.find { |b| b.check_in_date <= date && b.check_out_date > date }
    next_booking = bed.bookings.find { |b| b.check_in_date == date }
    previous_booking = bed.bookings.find { |b| b.check_out_date == date }

    {
      bed_id: bed.id,
      bed_name: bed.name,
      room_name: bed.room.name,
      booking: current_booking ? booking_summary(current_booking) : nil,
      next_booking: next_booking ? booking_summary(next_booking) : nil,
      checking_out: previous_booking.present?,
      checking_in: next_booking.present? && next_booking != current_booking
    }
  end

  def booking_summary(booking)
    {
      id: booking.id,
      guest_name: booking.guest_name,
      check_in_date: booking.check_in_date,
      check_out_date: booking.check_out_date,
      platform: booking.platform
    }
  end

  def build_summary(date)
    bookings = current_hotel.bookings
    {
      total_beds: current_hotel.rooms.joins(:beds).count,
      checking_in: bookings.where(check_in_date: date).count,
      checking_out: bookings.where(check_out_date: date).count,
      staying: bookings.where("check_in_date < ? AND check_out_date > ?", date, date).count,
      empty: current_hotel.rooms.joins(:beds).count - bookings.where("check_in_date <= ? AND check_out_date > ?", date, date).where.not(bed_id: nil).count
    }
  end

  def apply_list_filters
    if params[:start_date].present? && params[:end_date].present?
      @bookings = @bookings.for_date_range(Date.parse(params[:start_date]), Date.parse(params[:end_date]))
    end

    @bookings = @bookings.by_platform(params[:platform]) if params[:platform].present?

    case params[:status]
    when 'upcoming'
      @bookings = @bookings.where('check_in_date > ?', Date.current)
    when 'current'
      @bookings = @bookings.where('check_in_date <= ? AND check_out_date > ?', Date.current, Date.current)
    when 'past'
      @bookings = @bookings.where('check_out_date <= ?', Date.current)
    end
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
      total_price: booking.total_price
    }
  end

  def event_json(event)
    {
      id: event.id,
      event_type: event.event_type,
      status: event.status,
      booking: event.booking ? { id: event.booking.id, guest_name: event.booking.guest_name } : nil,
      created_at: event.created_at,
      error_message: event.error_message
    }
  end

  def parse_date(date_str)
    Date.parse(date_str) rescue nil
  end
end
```

### ReportsController

```ruby
# app/controllers/reports_controller.rb
class ReportsController < ApplicationController
  include HotelAuthorization
  before_action :set_period

  def index
    @available_reports = %w[bookings revenue occupancy cleaning laundry]
  end

  def bookings
    @data = Reports::BookingsReport.new(
      hotel: current_hotel,
      period: @period,
      start_date: @start_date,
      end_date: @end_date
    ).generate

    respond_to do |format|
      format.html
      format.json { render json: @data }
      format.csv { send_data Reports::CsvExporter.bookings(@data), filename: "bookings_#{@period}_#{Date.current}.csv" }
    end
  end

  def revenue
    @data = Reports::RevenueReport.new(
      hotel: current_hotel,
      period: @period,
      start_date: @start_date,
      end_date: @end_date
    ).generate

    respond_to do |format|
      format.html
      format.json { render json: @data }
    end
  end

  def occupancy
    @data = Reports::OccupancyReport.new(
      hotel: current_hotel,
      period: @period,
      start_date: @start_date,
      end_date: @end_date
    ).generate

    respond_to do |format|
      format.html
      format.json { render json: @data }
    end
  end

  def cleaning
    @data = Reports::CleaningReport.new(
      hotel: current_hotel,
      period: @period,
      start_date: @start_date,
      end_date: @end_date
    ).generate

    respond_to do |format|
      format.html
      format.json { render json: @data }
    end
  end

  def laundry
    @data = Reports::LaundryReport.new(
      hotel: current_hotel,
      period: @period,
      start_date: @start_date,
      end_date: @end_date
    ).generate

    respond_to do |format|
      format.html
      format.json { render json: @data }
    end
  end

  private

  def set_period
    @period = params[:period] || 'monthly'
    @start_date = parse_date(params[:start_date]) || 3.months.ago.to_date.beginning_of_month
    @end_date = parse_date(params[:end_date]) || Date.current.end_of_month
  end

  def parse_date(date_str)
    Date.parse(date_str) rescue nil
  end
end
```

### Reports::OccupancyReport

```ruby
# app/services/reports/occupancy_report.rb
module Reports
  class OccupancyReport
    TARGET_OCCUPANCY = 80

    def initialize(hotel:, period:, start_date:, end_date:)
      @hotel = hotel
      @period = period
      @start_date = start_date
      @end_date = end_date
    end

    def generate
      periods = split_into_periods

      data = periods.map do |period_start, period_end|
        calculate_period_data(period_start, period_end)
      end

      {
        period: @period,
        data: data,
        target_achievement: calculate_target_achievement(data),
        summary: calculate_summary(data)
      }
    end

    private

    def split_into_periods
      case @period
      when 'daily'
        (@start_date..@end_date).map { |d| [d, d] }
      when 'weekly'
        result = []
        current = @start_date.beginning_of_week
        while current <= @end_date
          result << [current, [current.end_of_week, @end_date].min]
          current = current.next_week
        end
        result
      when 'monthly'
        result = []
        current = @start_date.beginning_of_month
        while current <= @end_date
          result << [current, current.end_of_month]
          current = current.next_month
        end
        result
      end
    end

    def calculate_period_data(period_start, period_end)
      days = (period_end - period_start).to_i + 1
      total_beds = @hotel.rooms.joins(:beds).count
      available_bed_nights = total_beds * days

      occupied_bed_nights = count_occupied_nights(period_start, period_end)
      occupancy_rate = available_bed_nights > 0 ? (occupied_bed_nights.to_f / available_bed_nights * 100).round(1) : 0

      by_floor = calculate_by_floor(period_start, period_end, days)

      {
        period_label: format_period_label(period_start),
        period_start: period_start,
        period_end: period_end,
        occupancy_rate: occupancy_rate,
        target_rate: TARGET_OCCUPANCY,
        by_floor: by_floor,
        available_bed_nights: available_bed_nights,
        occupied_bed_nights: occupied_bed_nights
      }
    end

    def count_occupied_nights(start_date, end_date)
      @hotel.bookings
            .where("check_in_date <= ? AND check_out_date > ?", end_date, start_date)
            .where.not(bed_id: nil)
            .sum do |booking|
              overlap_start = [booking.check_in_date, start_date].max
              overlap_end = [booking.check_out_date, end_date + 1.day].min
              (overlap_end - overlap_start).to_i
            end
    end

    def calculate_by_floor(start_date, end_date, days)
      @hotel.rooms.group_by(&:floor).transform_values do |rooms|
        beds_count = rooms.sum { |r| r.beds.count }
        available = beds_count * days
        next 0 if available == 0

        occupied = rooms.flat_map(&:beds).sum do |bed|
          bed.bookings
             .where("check_in_date <= ? AND check_out_date > ?", end_date, start_date)
             .sum do |b|
               overlap_start = [b.check_in_date, start_date].max
               overlap_end = [b.check_out_date, end_date + 1.day].min
               (overlap_end - overlap_start).to_i
             end
        end
        (occupied.to_f / available * 100).round(1)
      end
    end

    def calculate_target_achievement(data)
      return 0 if data.empty?
      avg_occupancy = data.sum { |d| d[:occupancy_rate] } / data.size
      (avg_occupancy / TARGET_OCCUPANCY * 100).round(1)
    end

    def calculate_summary(data)
      return {} if data.empty?
      {
        average_occupancy: (data.sum { |d| d[:occupancy_rate] } / data.size).round(1),
        highest: data.max_by { |d| d[:occupancy_rate] },
        lowest: data.min_by { |d| d[:occupancy_rate] }
      }
    end

    def format_period_label(date)
      case @period
      when 'daily' then date.strftime('%Y-%m-%d')
      when 'weekly' then "#{date.strftime('%m/%d')}~#{(date + 6).strftime('%m/%d')}"
      when 'monthly' then date.strftime('%Y-%m')
      end
    end
  end
end
```

### Reports::BookingsReport

```ruby
# app/services/reports/bookings_report.rb
module Reports
  class BookingsReport
    def initialize(hotel:, period:, start_date:, end_date:)
      @hotel = hotel
      @period = period
      @start_date = start_date
      @end_date = end_date
    end

    def generate
      periods = split_into_periods

      data = periods.map do |period_start, period_end|
        calculate_period_data(period_start, period_end)
      end

      {
        period: @period,
        data: data,
        summary: calculate_summary(data)
      }
    end

    private

    def split_into_periods
      case @period
      when 'daily'
        (@start_date..@end_date).map { |d| [d, d] }
      when 'weekly'
        result = []
        current = @start_date.beginning_of_week
        while current <= @end_date
          result << [current, [current.end_of_week, @end_date].min]
          current = current.next_week
        end
        result
      when 'monthly'
        result = []
        current = @start_date.beginning_of_month
        while current <= @end_date
          result << [current, current.end_of_month]
          current = current.next_month
        end
        result
      end
    end

    def calculate_period_data(period_start, period_end)
      bookings = @hotel.bookings.where(check_in_date: period_start..period_end)

      {
        period_label: format_period_label(period_start),
        total_bookings: bookings.count,
        total_nights: bookings.sum(&:nights),
        average_stay: bookings.any? ? (bookings.sum(&:nights).to_f / bookings.count).round(1) : 0,
        by_platform: bookings.group(:platform).count,
        check_ins: @hotel.bookings.where(check_in_date: period_start..period_end).count,
        check_outs: @hotel.bookings.where(check_out_date: period_start..period_end).count
      }
    end

    def calculate_summary(data)
      {
        total_bookings: data.sum { |d| d[:total_bookings] },
        total_nights: data.sum { |d| d[:total_nights] },
        average_stay: data.any? ? (data.sum { |d| d[:total_nights] }.to_f / [data.sum { |d| d[:total_bookings] }, 1].max).round(1) : 0
      }
    end

    def format_period_label(date)
      case @period
      when 'daily' then date.strftime('%Y-%m-%d')
      when 'weekly' then "#{date.strftime('%m/%d')}~"
      when 'monthly' then date.strftime('%Y-%m')
      end
    end
  end
end
```

### Reports::RevenueReport

```ruby
# app/services/reports/revenue_report.rb
module Reports
  class RevenueReport
    def initialize(hotel:, period:, start_date:, end_date:)
      @hotel = hotel
      @period = period
      @start_date = start_date
      @end_date = end_date
    end

    def generate
      periods = split_into_periods

      data = periods.map do |period_start, period_end|
        calculate_period_data(period_start, period_end)
      end

      {
        period: @period,
        data: data,
        summary: calculate_summary(data)
      }
    end

    private

    def split_into_periods
      case @period
      when 'daily'
        (@start_date..@end_date).map { |d| [d, d] }
      when 'weekly'
        result = []
        current = @start_date.beginning_of_week
        while current <= @end_date
          result << [current, [current.end_of_week, @end_date].min]
          current = current.next_week
        end
        result
      when 'monthly'
        result = []
        current = @start_date.beginning_of_month
        while current <= @end_date
          result << [current, current.end_of_month]
          current = current.next_month
        end
        result
      end
    end

    def calculate_period_data(period_start, period_end)
      bookings = @hotel.bookings.where(check_in_date: period_start..period_end)

      total_revenue = bookings.sum(:total_price)
      total_commission = bookings.sum(:commission)

      {
        period_label: format_period_label(period_start),
        total_revenue: total_revenue || 0,
        by_platform: bookings.group(:platform).sum(:total_price),
        total_commission: total_commission || 0,
        net_revenue: (total_revenue || 0) - (total_commission || 0),
        average_daily_rate: bookings.any? ? ((total_revenue || 0).to_f / [bookings.sum(&:nights), 1].max).round(0) : 0,
        booking_count: bookings.count
      }
    end

    def calculate_summary(data)
      {
        total_revenue: data.sum { |d| d[:total_revenue] },
        total_commission: data.sum { |d| d[:total_commission] },
        net_revenue: data.sum { |d| d[:net_revenue] },
        average_daily_rate: data.any? ? (data.sum { |d| d[:average_daily_rate] } / data.size).round(0) : 0
      }
    end

    def format_period_label(date)
      case @period
      when 'daily' then date.strftime('%Y-%m-%d')
      when 'weekly' then "#{date.strftime('%m/%d')}~"
      when 'monthly' then date.strftime('%Y-%m')
      end
    end
  end
end
```

### DailyStatGeneratorJob

```ruby
# app/jobs/daily_stat_generator_job.rb
class DailyStatGeneratorJob < ApplicationJob
  queue_as :default

  def perform(hotel_id = nil, date = nil)
    date ||= Date.yesterday

    if hotel_id
      hotel = Hotel.find(hotel_id)
      DailyStat.generate_for(hotel, date)
    else
      Hotel.find_each do |hotel|
        DailyStat.generate_for(hotel, date)
      end
    end
  end
end
```

### 라우팅

```ruby
# config/routes.rb 추가
get 'dashboard', to: 'dashboard#index'
namespace :dashboard do
  get :calendar
  get :bed_assignment
  get :list
  get :events
end

namespace :reports do
  get :index
  get :bookings
  get :revenue
  get :occupancy
  get :cleaning
  get :laundry
end
```

### 완료 기준
```bash
bin/rails routes | grep dashboard
bin/rails routes | grep reports
bin/rails test test/controllers/dashboard_controller_test.rb
bin/rails test test/services/reports/
```

### Commit Message
```
feat: implement dashboard and reports controllers with statistics services
```

---

## Step 10.4: Views
**Branch**: `feat/phase-10-step-4-views`

### 작업 내용
- [ ] 대시보드 레이아웃 (4탭 구조)
- [ ] 통계 카드 컴포넌트
- [ ] 캘린더 뷰 (Phase 4 재사용)
- [ ] 침대 배정 그리드
- [ ] 예약 목록 테이블
- [ ] 이벤트 피드
- [ ] 리포트 뷰 및 차트
- [ ] Stimulus 컨트롤러

### 대시보드 레이아웃

```erb
<!-- app/views/dashboard/index.html.erb -->
<div class="dashboard" data-controller="dashboard">
  <!-- 헤더 -->
  <div class="dashboard-header flex justify-between items-center mb-6">
    <h1 class="text-2xl font-bold">Dashboard</h1>

    <!-- 날짜 선택 -->
    <div class="date-selector flex items-center gap-4">
      <%= form_with url: dashboard_path, method: :get, data: { turbo_frame: "_top" } do |f| %>
        <%= f.hidden_field :tab, value: @tab %>
        <button type="button" data-action="dashboard#prevDay" class="btn btn-secondary">
          ← 이전
        </button>
        <%= f.date_field :date, value: @date, class: "rounded border-gray-300",
                         data: { action: "change->dashboard#submitForm" } %>
        <button type="button" data-action="dashboard#nextDay" class="btn btn-secondary">
          다음 →
        </button>
        <button type="button" data-action="dashboard#goToday" class="btn btn-primary">
          오늘
        </button>
      <% end %>
    </div>
  </div>

  <!-- 통계 카드 -->
  <div class="stats-cards grid grid-cols-4 gap-4 mb-6">
    <div class="stat-card p-4 bg-white rounded shadow">
      <h3 class="text-sm text-gray-500">오늘 체크인</h3>
      <p class="text-3xl font-bold text-blue-600"><%= @stats[:checking_in] %></p>
    </div>
    <div class="stat-card p-4 bg-white rounded shadow">
      <h3 class="text-sm text-gray-500">오늘 체크아웃</h3>
      <p class="text-3xl font-bold text-orange-600"><%= @stats[:checking_out] %></p>
    </div>
    <div class="stat-card p-4 bg-white rounded shadow">
      <h3 class="text-sm text-gray-500">현재 투숙</h3>
      <p class="text-3xl font-bold text-green-600"><%= @stats[:staying] %></p>
    </div>
    <div class="stat-card p-4 bg-white rounded shadow highlight">
      <h3 class="text-sm text-gray-500">점유율</h3>
      <p class="text-3xl font-bold <%= @stats[:occupancy_rate] >= 80 ? 'text-green-600' : 'text-yellow-600' %>">
        <%= @stats[:occupancy_rate] %>%
      </p>
      <p class="text-xs text-gray-400">목표: 80%</p>
    </div>
  </div>

  <% if @stats[:unassigned] > 0 %>
    <div class="alert alert-warning mb-4 p-4 bg-yellow-50 border border-yellow-200 rounded">
      <strong>미배정 예약 <%= @stats[:unassigned] %>건</strong>이 있습니다.
      <%= link_to "배정하기", unassigned_bookings_path, class: "text-blue-600 underline" %>
    </div>
  <% end %>

  <!-- 탭 네비게이션 -->
  <nav class="dashboard-tabs flex border-b mb-4">
    <%= link_to "Calendar", dashboard_path(tab: 'calendar', date: @date),
                class: "tab px-4 py-2 -mb-px #{@tab == 'calendar' ? 'border-b-2 border-blue-500 text-blue-600' : 'text-gray-500'}",
                data: { turbo_frame: "_top" } %>
    <%= link_to "Bed Assignment", dashboard_path(tab: 'bed_assignment', date: @date),
                class: "tab px-4 py-2 -mb-px #{@tab == 'bed_assignment' ? 'border-b-2 border-blue-500 text-blue-600' : 'text-gray-500'}",
                data: { turbo_frame: "_top" } %>
    <%= link_to "List", dashboard_path(tab: 'list', date: @date),
                class: "tab px-4 py-2 -mb-px #{@tab == 'list' ? 'border-b-2 border-blue-500 text-blue-600' : 'text-gray-500'}",
                data: { turbo_frame: "_top" } %>
    <%= link_to "Events", dashboard_path(tab: 'events', date: @date),
                class: "tab px-4 py-2 -mb-px #{@tab == 'events' ? 'border-b-2 border-blue-500 text-blue-600' : 'text-gray-500'}",
                data: { turbo_frame: "_top" } %>
  </nav>

  <!-- 탭 콘텐츠 -->
  <div class="tab-content bg-white rounded shadow p-4">
    <%= render @tab %>
  </div>
</div>
```

### 침대 배정 뷰

```erb
<!-- app/views/dashboard/_bed_assignment.html.erb -->
<div class="bed-assignment" data-controller="bed-assignment">
  <div class="flex justify-between items-center mb-4">
    <h2 class="text-lg font-bold"><%= @date.strftime('%Y-%m-%d (%a)') %> 침대 현황</h2>

    <div class="legend flex gap-4 text-sm">
      <span class="flex items-center gap-1">
        <span class="w-4 h-4 bg-green-100 rounded"></span> 투숙중
      </span>
      <span class="flex items-center gap-1">
        <span class="w-4 h-4 bg-blue-100 rounded"></span> 체크인
      </span>
      <span class="flex items-center gap-1">
        <span class="w-4 h-4 bg-orange-100 rounded"></span> 체크아웃
      </span>
      <span class="flex items-center gap-1">
        <span class="w-4 h-4 bg-gray-100 rounded"></span> 빈 침대
      </span>
    </div>
  </div>

  <!-- 요약 -->
  <div class="summary flex gap-4 mb-4 p-3 bg-gray-50 rounded">
    <span>총 침대: <strong><%= @bed_data[:summary][:total_beds] %></strong></span>
    <span>체크인: <strong class="text-blue-600"><%= @bed_data[:summary][:checking_in] %></strong></span>
    <span>체크아웃: <strong class="text-orange-600"><%= @bed_data[:summary][:checking_out] %></strong></span>
    <span>투숙중: <strong class="text-green-600"><%= @bed_data[:summary][:staying] %></strong></span>
    <span>빈 침대: <strong><%= @bed_data[:summary][:empty] %></strong></span>
  </div>

  <!-- 층별 침대 그리드 -->
  <% @bed_data[:floors].each do |floor_data| %>
    <div class="floor-section mb-6">
      <h3 class="font-bold mb-2"><%= floor_data[:floor] %>층</h3>

      <div class="beds-grid grid grid-cols-4 gap-2">
        <% floor_data[:beds].each do |bed| %>
          <div class="bed-card p-3 rounded border
                      <%= bed[:checking_out] ? 'bg-orange-50 border-orange-200' :
                          bed[:checking_in] ? 'bg-blue-50 border-blue-200' :
                          bed[:booking] ? 'bg-green-50 border-green-200' :
                          'bg-gray-50 border-gray-200' %>">
            <div class="bed-name font-medium"><%= bed[:bed_name] %></div>
            <div class="room-name text-xs text-gray-500"><%= bed[:room_name] %></div>

            <% if bed[:booking] %>
              <div class="guest-info mt-2">
                <p class="text-sm font-medium truncate"><%= bed[:booking][:guest_name] %></p>
                <p class="text-xs text-gray-500">
                  <%= bed[:booking][:check_in_date] %> ~ <%= bed[:booking][:check_out_date] %>
                </p>
              </div>
            <% else %>
              <div class="empty mt-2 text-sm text-gray-400">빈 침대</div>
            <% end %>

            <% if bed[:checking_out] && bed[:next_booking] %>
              <div class="next-guest mt-2 pt-2 border-t">
                <p class="text-xs text-blue-600">다음: <%= bed[:next_booking][:guest_name] %></p>
              </div>
            <% end %>
          </div>
        <% end %>
      </div>
    </div>
  <% end %>
</div>
```

### 이벤트 피드 뷰

```erb
<!-- app/views/dashboard/_events.html.erb -->
<div class="events-feed" data-controller="events-feed" data-events-feed-refresh-interval-value="10000">
  <div class="flex justify-between items-center mb-4">
    <h2 class="text-lg font-bold">웹훅 이벤트</h2>
    <span class="text-sm text-gray-500" data-events-feed-target="lastUpdate">
      마지막 갱신: <%= Time.current.strftime('%H:%M:%S') %>
    </span>
  </div>

  <div class="events-list" data-events-feed-target="list">
    <% @events.each do |event| %>
      <div class="event-item flex items-start gap-4 p-3 border-b">
        <div class="event-icon">
          <% case event.event_type %>
          <% when 'booking' %>
            <span class="text-2xl">📅</span>
          <% else %>
            <span class="text-2xl">📨</span>
          <% end %>
        </div>

        <div class="event-content flex-1">
          <div class="flex justify-between">
            <span class="font-medium"><%= event.event_type %></span>
            <span class="text-sm text-gray-500"><%= time_ago_in_words(event.created_at) %> 전</span>
          </div>

          <% if event.booking %>
            <p class="text-sm text-gray-600">
              <%= event.booking.guest_name %> -
              <%= event.booking.check_in_date %> ~ <%= event.booking.check_out_date %>
            </p>
          <% end %>

          <span class="inline-block mt-1 px-2 py-0.5 text-xs rounded
                      <%= event.processed? ? 'bg-green-100 text-green-800' :
                          event.failed? ? 'bg-red-100 text-red-800' :
                          'bg-yellow-100 text-yellow-800' %>">
            <%= event.status %>
          </span>

          <% if event.failed? && event.error_message %>
            <p class="text-xs text-red-600 mt-1"><%= event.error_message %></p>
          <% end %>
        </div>
      </div>
    <% end %>

    <% if @events.empty? %>
      <p class="text-gray-500 text-center py-8">이벤트가 없습니다</p>
    <% end %>
  </div>
</div>
```

### 리포트 뷰

```erb
<!-- app/views/reports/occupancy.html.erb -->
<div class="report-page">
  <div class="flex justify-between items-center mb-6">
    <h1 class="text-2xl font-bold">점유율 리포트</h1>
    <%= link_to "← 리포트 목록", reports_index_path, class: "text-blue-600" %>
  </div>

  <!-- 기간 선택기 -->
  <div class="period-selector mb-6 p-4 bg-gray-50 rounded">
    <%= form_with url: reports_occupancy_path, method: :get do |f| %>
      <div class="flex gap-4 items-end">
        <div>
          <%= f.label :period, "기간 단위", class: "block text-sm font-medium" %>
          <%= f.select :period, [['일별', 'daily'], ['주별', 'weekly'], ['월별', 'monthly']],
                       { selected: @period }, class: "mt-1 rounded border-gray-300" %>
        </div>
        <div>
          <%= f.label :start_date, "시작일", class: "block text-sm font-medium" %>
          <%= f.date_field :start_date, value: @start_date, class: "mt-1 rounded border-gray-300" %>
        </div>
        <div>
          <%= f.label :end_date, "종료일", class: "block text-sm font-medium" %>
          <%= f.date_field :end_date, value: @end_date, class: "mt-1 rounded border-gray-300" %>
        </div>
        <div>
          <%= f.submit "조회", class: "btn btn-primary" %>
        </div>
      </div>
    <% end %>
  </div>

  <!-- 요약 -->
  <div class="summary-cards grid grid-cols-3 gap-4 mb-6">
    <div class="p-4 bg-white rounded shadow">
      <h3 class="text-sm text-gray-500">평균 점유율</h3>
      <p class="text-3xl font-bold"><%= @data[:summary][:average_occupancy] %>%</p>
    </div>
    <div class="p-4 bg-white rounded shadow">
      <h3 class="text-sm text-gray-500">최고 점유율</h3>
      <p class="text-2xl font-bold text-green-600">
        <%= @data[:summary][:highest][:occupancy_rate] %>%
      </p>
      <p class="text-xs text-gray-500"><%= @data[:summary][:highest][:period_label] %></p>
    </div>
    <div class="p-4 bg-white rounded shadow">
      <h3 class="text-sm text-gray-500">최저 점유율</h3>
      <p class="text-2xl font-bold text-red-600">
        <%= @data[:summary][:lowest][:occupancy_rate] %>%
      </p>
      <p class="text-xs text-gray-500"><%= @data[:summary][:lowest][:period_label] %></p>
    </div>
  </div>

  <!-- 차트 -->
  <div class="chart-container mb-6 p-4 bg-white rounded shadow" data-controller="chart"
       data-chart-type-value="line"
       data-chart-data-value="<%= @data[:data].to_json %>">
    <canvas data-chart-target="canvas" height="300"></canvas>
  </div>

  <!-- 목표 달성률 -->
  <div class="target-achievement mb-6 p-4 bg-white rounded shadow">
    <h3 class="font-bold mb-2">목표 달성률</h3>
    <div class="flex items-center gap-4">
      <div class="w-full bg-gray-200 rounded-full h-4">
        <div class="bg-blue-600 h-4 rounded-full" style="width: <%= [@data[:target_achievement], 100].min %>%"></div>
      </div>
      <span class="font-bold"><%= @data[:target_achievement] %>%</span>
    </div>
  </div>

  <!-- 상세 테이블 -->
  <div class="detail-table bg-white rounded shadow overflow-hidden">
    <table class="w-full">
      <thead class="bg-gray-50">
        <tr>
          <th class="px-4 py-3 text-left">기간</th>
          <th class="px-4 py-3 text-right">점유율</th>
          <th class="px-4 py-3 text-right">목표</th>
          <th class="px-4 py-3 text-right">달성</th>
          <th class="px-4 py-3 text-right">점유 침대/밤</th>
          <th class="px-4 py-3 text-right">가용 침대/밤</th>
        </tr>
      </thead>
      <tbody>
        <% @data[:data].each do |row| %>
          <tr class="border-t">
            <td class="px-4 py-3"><%= row[:period_label] %></td>
            <td class="px-4 py-3 text-right font-medium"><%= row[:occupancy_rate] %>%</td>
            <td class="px-4 py-3 text-right text-gray-500"><%= row[:target_rate] %>%</td>
            <td class="px-4 py-3 text-right">
              <% achievement = (row[:occupancy_rate] / row[:target_rate] * 100).round %>
              <span class="<%= achievement >= 100 ? 'text-green-600' : 'text-yellow-600' %>">
                <%= achievement %>%
              </span>
            </td>
            <td class="px-4 py-3 text-right"><%= row[:occupied_bed_nights] %></td>
            <td class="px-4 py-3 text-right"><%= row[:available_bed_nights] %></td>
          </tr>
        <% end %>
      </tbody>
    </table>
  </div>
</div>
```

### Chart Stimulus Controller

```javascript
// app/javascript/controllers/chart_controller.js
import { Controller } from "@hotwired/stimulus"
import Chart from "chart.js/auto"

export default class extends Controller {
  static targets = ["canvas"]
  static values = {
    type: { type: String, default: "line" },
    data: Array
  }

  connect() {
    this.renderChart()
  }

  disconnect() {
    if (this.chart) {
      this.chart.destroy()
    }
  }

  renderChart() {
    const ctx = this.canvasTarget.getContext('2d')

    const labels = this.dataValue.map(d => d.period_label)
    const values = this.dataValue.map(d => d.occupancy_rate || d.total_revenue || d.total_bookings)

    this.chart = new Chart(ctx, {
      type: this.typeValue,
      data: {
        labels: labels,
        datasets: [{
          label: 'Value',
          data: values,
          borderColor: 'rgb(59, 130, 246)',
          backgroundColor: 'rgba(59, 130, 246, 0.1)',
          tension: 0.1,
          fill: true
        }]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        scales: {
          y: {
            beginAtZero: true
          }
        }
      }
    })
  }
}
```

### Dashboard Stimulus Controller

```javascript
// app/javascript/controllers/dashboard_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dateInput"]

  prevDay() {
    this.changeDate(-1)
  }

  nextDay() {
    this.changeDate(1)
  }

  goToday() {
    const today = new Date().toISOString().split('T')[0]
    this.element.querySelector('input[type="date"]').value = today
    this.submitForm()
  }

  changeDate(days) {
    const input = this.element.querySelector('input[type="date"]')
    const currentDate = new Date(input.value)
    currentDate.setDate(currentDate.getDate() + days)
    input.value = currentDate.toISOString().split('T')[0]
    this.submitForm()
  }

  submitForm() {
    this.element.querySelector('form').requestSubmit()
  }
}
```

### 완료 기준
```bash
bin/rails server
# /dashboard 접속 확인 (4개 탭 전환)
# /reports/occupancy 접속 확인 (차트 렌더링)
```

### Commit Message
```
feat: implement dashboard views with tabs and reports with charts
```

---

## Step 10.5: Tests
**Branch**: `feat/phase-10-step-5-tests`

### 작업 내용
- [ ] DailyStat 모델 테스트
- [ ] Reports 서비스 테스트
- [ ] DashboardController 테스트
- [ ] ReportsController 테스트
- [ ] 통합 테스트

### DailyStat 테스트

```ruby
# test/models/daily_stat_test.rb
require "test_helper"

class DailyStatTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:roaming_tiger)
    @date = Date.current
  end

  test "generates daily stat for hotel" do
    stat = DailyStat.generate_for(@hotel, @date)

    assert stat.persisted?
    assert_equal @hotel, stat.hotel
    assert_equal @date, stat.date
    assert_not_nil stat.occupancy_rate
  end

  test "updates existing stat on regenerate" do
    stat1 = DailyStat.generate_for(@hotel, @date)
    stat2 = DailyStat.generate_for(@hotel, @date)

    assert_equal stat1.id, stat2.id
  end

  test "calculates check_ins correctly" do
    @hotel.bookings.create!(
      check_in_date: @date,
      check_out_date: @date + 2,
      guest_name: "Test",
      gender: :male,
      platform: 'direct'
    )

    stat = DailyStat.generate_for(@hotel, @date)

    assert_equal 1, stat.check_ins
  end

  test "calculates occupancy_rate" do
    # 총 침대 수 가져오기
    total_beds = @hotel.rooms.joins(:beds).count
    return if total_beds == 0

    bed = @hotel.rooms.first.beds.first
    @hotel.bookings.create!(
      bed: bed,
      check_in_date: @date - 1,
      check_out_date: @date + 1,
      guest_name: "Test",
      gender: :male,
      platform: 'direct'
    )

    stat = DailyStat.generate_for(@hotel, @date)

    expected_rate = (1.0 / total_beds * 100).round(2)
    assert_equal expected_rate, stat.occupancy_rate
  end

  test "for_period scope" do
    DailyStat.generate_for(@hotel, @date)
    DailyStat.generate_for(@hotel, @date - 1)
    DailyStat.generate_for(@hotel, @date - 5)

    results = @hotel.daily_stats.for_period(@date - 2, @date)
    assert_equal 2, results.count
  end
end
```

### OccupancyReport 테스트

```ruby
# test/services/reports/occupancy_report_test.rb
require "test_helper"

module Reports
  class OccupancyReportTest < ActiveSupport::TestCase
    setup do
      @hotel = hotels(:roaming_tiger)
    end

    test "generates monthly report" do
      report = OccupancyReport.new(
        hotel: @hotel,
        period: 'monthly',
        start_date: Date.current.beginning_of_month,
        end_date: Date.current.end_of_month
      )

      data = report.generate

      assert_equal 'monthly', data[:period]
      assert_not_empty data[:data]
      assert_not_nil data[:target_achievement]
    end

    test "generates daily report" do
      report = OccupancyReport.new(
        hotel: @hotel,
        period: 'daily',
        start_date: Date.current - 7,
        end_date: Date.current
      )

      data = report.generate

      assert_equal 'daily', data[:period]
      assert_equal 8, data[:data].size  # 8 days inclusive
    end

    test "calculates occupancy rate correctly" do
      bed = @hotel.rooms.first&.beds&.first
      return unless bed

      @hotel.bookings.create!(
        bed: bed,
        check_in_date: Date.current,
        check_out_date: Date.current + 5,
        guest_name: "Test Guest",
        gender: :male,
        platform: 'direct'
      )

      report = OccupancyReport.new(
        hotel: @hotel,
        period: 'daily',
        start_date: Date.current,
        end_date: Date.current
      )

      data = report.generate

      assert data[:data].first[:occupied_bed_nights] > 0
    end

    test "includes summary with highest and lowest" do
      report = OccupancyReport.new(
        hotel: @hotel,
        period: 'monthly',
        start_date: 3.months.ago.beginning_of_month,
        end_date: Date.current.end_of_month
      )

      data = report.generate

      assert_not_nil data[:summary][:average_occupancy]
      assert_not_nil data[:summary][:highest]
      assert_not_nil data[:summary][:lowest]
    end
  end
end
```

### DashboardController 테스트

```ruby
# test/controllers/dashboard_controller_test.rb
require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup do
    @hotel = hotels(:roaming_tiger)
    @user = users(:owner)
    sign_in_as(@user, @hotel)
  end

  test "should get index with calendar tab" do
    get dashboard_url(tab: 'calendar')
    assert_response :success
    assert_select '.dashboard'
  end

  test "should get index with bed_assignment tab" do
    get dashboard_url(tab: 'bed_assignment')
    assert_response :success
  end

  test "should get index with list tab" do
    get dashboard_url(tab: 'list')
    assert_response :success
  end

  test "should get index with events tab" do
    get dashboard_url(tab: 'events')
    assert_response :success
  end

  test "should get calendar as json" do
    get dashboard_calendar_url(format: :json)
    assert_response :success

    json = JSON.parse(response.body)
    assert_includes json.keys, 'floors'
    assert_includes json.keys, 'start_date'
  end

  test "should get bed_assignment as json" do
    get dashboard_bed_assignment_url(format: :json, date: Date.current)
    assert_response :success

    json = JSON.parse(response.body)
    assert_includes json.keys, 'floors'
    assert_includes json.keys, 'summary'
  end

  test "shows stats in dashboard" do
    get dashboard_url
    assert_response :success
    assert_select '.stats-cards .stat-card', minimum: 4
  end

  test "respects date parameter" do
    get dashboard_url(date: '2026-01-15')
    assert_response :success
  end

  private

  def sign_in_as(user, hotel)
    post sessions_path, params: { email: user.email }
  end
end
```

### ReportsController 테스트

```ruby
# test/controllers/reports_controller_test.rb
require "test_helper"

class ReportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @hotel = hotels(:roaming_tiger)
    @user = users(:owner)
    sign_in_as(@user, @hotel)
  end

  test "should get reports index" do
    get reports_index_url
    assert_response :success
  end

  test "should get bookings report" do
    get reports_bookings_url
    assert_response :success
  end

  test "should get bookings report as json" do
    get reports_bookings_url(format: :json)
    assert_response :success

    json = JSON.parse(response.body)
    assert_includes json.keys, 'period'
    assert_includes json.keys, 'data'
  end

  test "should get revenue report" do
    get reports_revenue_url
    assert_response :success
  end

  test "should get occupancy report" do
    get reports_occupancy_url
    assert_response :success
  end

  test "should get cleaning report" do
    get reports_cleaning_url
    assert_response :success
  end

  test "should get laundry report" do
    get reports_laundry_url
    assert_response :success
  end

  test "respects period parameter" do
    get reports_occupancy_url(period: 'daily')
    assert_response :success
  end

  test "respects date range parameters" do
    get reports_occupancy_url(
      start_date: '2026-01-01',
      end_date: '2026-01-31'
    )
    assert_response :success
  end

  private

  def sign_in_as(user, hotel)
    post sessions_path, params: { email: user.email }
  end
end
```

### Fixtures

```yaml
# test/fixtures/daily_stats.yml
today_stat:
  hotel: roaming_tiger
  date: <%= Date.current %>
  total_bookings: 10
  new_bookings: 2
  check_ins: 3
  check_outs: 2
  total_beds: 32
  occupied_beds: 25
  occupancy_rate: 78.13
  total_revenue: 875000
  total_commission: 87500
  net_revenue: 787500
  bookings_by_platform:
    direct: 4
    airbnb: 3
    hostelworld: 3
  cleaning_tasks_total: 12
  cleaning_tasks_completed: 10
  messages_received: 5
  messages_auto_replied: 3

yesterday_stat:
  hotel: roaming_tiger
  date: <%= Date.current - 1 %>
  total_bookings: 8
  check_ins: 2
  check_outs: 3
  total_beds: 32
  occupied_beds: 20
  occupancy_rate: 62.5
  total_revenue: 700000
```

### 완료 기준
```bash
bin/rails test test/models/daily_stat_test.rb
bin/rails test test/services/reports/
bin/rails test test/controllers/dashboard_controller_test.rb
bin/rails test test/controllers/reports_controller_test.rb
# 0 failures, 0 errors
```

### Commit Message
```
test: add dashboard and reports tests with fixtures
```

---

## Phase 10 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 10.1 | Database Schema | :white_large_square: |
| 10.2 | Models | :white_large_square: |
| 10.3 | Controllers/Services | :white_large_square: |
| 10.4 | Views | :white_large_square: |
| 10.5 | Tests | :white_large_square: |

---

## 성공 지표

### PMS 지표

| 지표 | 목표 |
|------|------|
| 예약 처리 정확도 | > 99% |
| 채널 동기화 지연 | < 5분 |
| 시스템 가용성 | > 99.5% |

### 커뮤니케이션 모듈 지표

| 지표 | 목표 |
|------|------|
| 컨설팅 루프 왕복 횟수 | < 3회 |
| 메시지 응답 시간 | < 30분 |
| 자동 응답률 (L3) | > 60% |

---

## 전체 프로젝트 완료

Phase 10 완료로 Tiger Uppercut PMS의 모든 핵심 기능이 구현됩니다:

1. **인증 시스템** (Phase 1)
2. **멀티테넌트 호텔 관리** (Phase 2)
3. **객실/침대 관리** (Phase 3)
4. **예약 관리 (기본)** (Phase 4)
5. **예약 관리 (고급)** (Phase 5)
6. **청소/하우스키핑** (Phase 6)
7. **세탁 관리** (Phase 7)
8. **채널 매니저 연동** (Phase 8)
9. **AI 커뮤니케이션** (Phase 9)
10. **대시보드 & 리포트** (Phase 10)
