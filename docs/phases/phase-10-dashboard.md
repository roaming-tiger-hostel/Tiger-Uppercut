# Phase 10: Dashboard & Integration (대시보드 & 통합)

## 1. 개요

### 1.1 목표
전체 기능 통합, 대시보드 완성, 리포트 기능 구현.

### 1.2 의존성
- Phase 1~9 전체

### 1.3 예상 작업량
- 컨트롤러: 2개 (Dashboard, Reports)
- 뷰: 10개
- Stimulus 컨트롤러: 5개
- 서비스: 5개 (리포트 생성)

---

## 2. 대시보드 구성

### 2.1 4개 탭 구조

| 탭 | 기능 | 주요 컴포넌트 |
|-----|------|-------------|
| **Calendar** | 예약 캘린더 | 30일 그리드, 예약 바 |
| **Bed Assignment** | 청소 상태 + 침대 배정 | 상태 카드, 액션 버튼 |
| **List View** | 예약 목록 | 필터링 테이블 |
| **Events** | 웹훅 실시간 피드 | 이벤트 스트림 |

---

## 3. API 엔드포인트

### 3.1 대시보드

#### GET /dashboard
대시보드 메인 페이지

#### GET /dashboard/calendar
캘린더 데이터 (Phase 4에서 구현된 것 재사용)

#### GET /dashboard/bed_assignment
침대 배정 현황

**Response**:
```json
{
  "date": "2026-01-22",
  "floors": [
    {
      "floor": 3,
      "beds": [
        {
          "bed_id": 1,
          "bed_name": "301A",
          "room_name": "3층 여성",
          "physical_state": "dirty",
          "booking_status": "check_out",
          "task_type": "replace",
          "booking": {
            "id": 10,
            "guest_name": "홍길동",
            "check_out_date": "2026-01-22"
          },
          "next_booking": {
            "id": 11,
            "guest_name": "Jane Doe",
            "check_in_date": "2026-01-22"
          }
        }
      ]
    }
  ],
  "summary": {
    "total_beds": 32,
    "checking_in": 8,
    "checking_out": 6,
    "splits": 2,
    "staying": 12,
    "empty": 4
  }
}
```

#### GET /dashboard/list
예약 목록 데이터

**Query Parameters**:
- `start_date`, `end_date`
- `platform`
- `status`: upcoming/current/past

#### GET /dashboard/events
웹훅 이벤트 피드

**Query Parameters**:
- `since`: ISO timestamp

**Response**:
```json
{
  "events": [
    {
      "id": 100,
      "event_type": "booking",
      "status": "processed",
      "booking": {
        "id": 15,
        "guest_name": "John Doe",
        "platform": "airbnb"
      },
      "created_at": "2026-01-22T10:30:00Z"
    }
  ],
  "last_event_id": 100
}
```

---

### 3.2 리포트

#### GET /reports/bookings
예약 리포트

**Query Parameters**:
- `period`: daily/weekly/monthly
- `start_date`, `end_date`

**Response**:
```json
{
  "period": "monthly",
  "data": [
    {
      "period_label": "2026-01",
      "total_bookings": 150,
      "total_nights": 320,
      "average_stay": 2.1,
      "by_platform": {
        "direct": 45,
        "airbnb": 60,
        "hostelworld": 35,
        "other": 10
      }
    }
  ]
}
```

#### GET /reports/revenue
수익 리포트

**Response**:
```json
{
  "period": "monthly",
  "data": [
    {
      "period_label": "2026-01",
      "total_revenue": 15000000,
      "by_platform": {
        "direct": 6000000,
        "airbnb": 5500000,
        "hostelworld": 3000000,
        "other": 500000
      },
      "total_commission": 850000,
      "net_revenue": 14150000,
      "average_daily_rate": 35000
    }
  ]
}
```

#### GET /reports/occupancy
점유율 리포트

**Response**:
```json
{
  "period": "monthly",
  "data": [
    {
      "period_label": "2026-01",
      "occupancy_rate": 78.5,
      "target_rate": 80,
      "by_floor": {
        "3": 82.1,
        "4": 75.0
      },
      "available_bed_nights": 992,
      "occupied_bed_nights": 779
    }
  ],
  "target_achievement": 98.1
}
```

#### GET /reports/cleaning
청소 리포트

**Response**:
```json
{
  "period": "daily",
  "data": [
    {
      "date": "2026-01-22",
      "total_tasks": 12,
      "completed": 10,
      "skipped": 1,
      "pending": 1,
      "by_staff": {
        "스태프A": 6,
        "스태프B": 4
      },
      "average_completion_time": "45분"
    }
  ]
}
```

#### GET /reports/laundry
세탁 리포트

**Response**:
```json
{
  "period": "monthly",
  "data": [
    {
      "period_label": "2026-01",
      "total_cost": 450000,
      "by_item": {
        "sheet": { "quantity": 200, "cost": 300000 },
        "duvet_cover": { "quantity": 60, "cost": 150000 }
      },
      "vs_previous_month": {
        "cost_change": 5.2,
        "quantity_change": 3.1
      }
    }
  ]
}
```

---

## 4. 컨트롤러 구현

### 4.1 DashboardController

```ruby
# app/controllers/dashboard_controller.rb
class DashboardController < ApplicationController
  def index
    @tab = params[:tab] || 'calendar'
    @date = parse_date(params[:date]) || Date.current

    case @tab
    when 'calendar'
      load_calendar_data
    when 'bed_assignment'
      load_bed_assignment_data
    when 'list'
      load_list_data
    when 'events'
      load_events_data
    end
  end

  def calendar
    @start_date = parse_date(params[:start_date]) || Date.current
    @days = 30
    @calendar_data = build_calendar_data(@start_date, @start_date + @days)

    respond_to do |format|
      format.html { render partial: 'calendar' }
      format.json { render json: @calendar_data }
    end
  end

  def bed_assignment
    @date = parse_date(params[:date]) || Date.current
    @bed_data = Cleaning::DashboardDataBuilder.new(hotel: current_hotel, date: @date).call

    respond_to do |format|
      format.html { render partial: 'bed_assignment' }
      format.json { render json: @bed_data }
    end
  end

  def list
    @bookings = current_hotel.bookings
                             .includes(:bed, bed: :room)
                             .order(:check_in_date)

    apply_filters

    respond_to do |format|
      format.html { render partial: 'list' }
      format.json { render json: @bookings.map { |b| booking_json(b) } }
    end
  end

  def events
    @events = current_hotel.webhook_events
                           .recent
                           .limit(50)

    if params[:since]
      @events = @events.where('created_at > ?', Time.parse(params[:since]))
    end

    respond_to do |format|
      format.html { render partial: 'events' }
      format.json { render json: { events: @events.map { |e| event_json(e) } } }
    end
  end

  private

  def load_calendar_data
    @start_date = @date.beginning_of_month
    @calendar_data = build_calendar_data(@start_date, @start_date + 30)
  end

  def load_bed_assignment_data
    @bed_data = Cleaning::DashboardDataBuilder.new(hotel: current_hotel, date: @date).call
  end

  def load_list_data
    @bookings = current_hotel.bookings.order(:check_in_date).limit(100)
  end

  def load_events_data
    @events = current_hotel.webhook_events.recent.limit(50)
  end

  def apply_filters
    @bookings = @bookings.for_date_range(start_date, end_date) if params[:start_date]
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
end
```

### 4.2 ReportsController

```ruby
# app/controllers/reports_controller.rb
class ReportsController < ApplicationController
  before_action :set_period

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
      format.csv { send_data Reports::CsvExporter.bookings(@data), filename: "bookings_#{@period}.csv" }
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
    @start_date = parse_date(params[:start_date]) || Date.current.beginning_of_month
    @end_date = parse_date(params[:end_date]) || Date.current.end_of_month
  end
end
```

---

## 5. 리포트 서비스

### 5.1 점유율 리포트

```ruby
# app/services/reports/occupancy_report.rb
module Reports
  class OccupancyReport
    TARGET_OCCUPANCY = 80  # 목표 점유율 80%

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
        target_achievement: calculate_target_achievement(data)
      }
    end

    private

    def split_into_periods
      case @period
      when 'daily'
        (@start_date..@end_date).map { |d| [d, d] }
      when 'weekly'
        (@start_date..@end_date).step(7).map { |d| [d, d + 6] }
      when 'monthly'
        months = []
        current = @start_date.beginning_of_month
        while current <= @end_date
          months << [current, current.end_of_month]
          current = current.next_month
        end
        months
      end
    end

    def calculate_period_data(period_start, period_end)
      days = (period_end - period_start).to_i + 1
      total_beds = @hotel.rooms.joins(:beds).count
      available_bed_nights = total_beds * days

      occupied_bed_nights = count_occupied_nights(period_start, period_end)
      occupancy_rate = (occupied_bed_nights.to_f / available_bed_nights * 100).round(1)

      by_floor = calculate_by_floor(period_start, period_end, days)

      {
        period_label: format_period_label(period_start),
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
            .sum do |booking|
              overlap_start = [booking.check_in_date, start_date].max
              overlap_end = [booking.check_out_date, end_date + 1].min
              (overlap_end - overlap_start).to_i
            end
    end

    def calculate_by_floor(start_date, end_date, days)
      @hotel.rooms.group_by(&:floor).transform_values do |rooms|
        beds_count = rooms.sum { |r| r.beds.count }
        available = beds_count * days
        occupied = rooms.flat_map(&:beds).sum do |bed|
          bed.bookings
             .where("check_in_date <= ? AND check_out_date > ?", end_date, start_date)
             .sum { |b| [(b.check_out_date - b.check_in_date).to_i, days].min }
        end
        (occupied.to_f / available * 100).round(1)
      end
    end

    def calculate_target_achievement(data)
      avg_occupancy = data.sum { |d| d[:occupancy_rate] } / data.size
      (avg_occupancy / TARGET_OCCUPANCY * 100).round(1)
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

---

## 6. 뷰 컴포넌트

### 6.1 대시보드 레이아웃

```erb
<!-- app/views/dashboard/index.html.erb -->
<div class="dashboard" data-controller="dashboard">
  <!-- 탭 네비게이션 -->
  <nav class="dashboard-tabs">
    <%= link_to "Calendar", dashboard_path(tab: 'calendar'),
                class: "tab #{'active' if @tab == 'calendar'}",
                data: { turbo_frame: "dashboard-content" } %>
    <%= link_to "Bed Assignment", dashboard_path(tab: 'bed_assignment'),
                class: "tab #{'active' if @tab == 'bed_assignment'}",
                data: { turbo_frame: "dashboard-content" } %>
    <%= link_to "List", dashboard_path(tab: 'list'),
                class: "tab #{'active' if @tab == 'list'}",
                data: { turbo_frame: "dashboard-content" } %>
    <%= link_to "Events", dashboard_path(tab: 'events'),
                class: "tab #{'active' if @tab == 'events'}",
                data: { turbo_frame: "dashboard-content" } %>
  </nav>

  <!-- 날짜 선택 -->
  <div class="date-selector">
    <%= form_with url: dashboard_path, method: :get, data: { turbo_frame: "dashboard-content" } do |f| %>
      <%= f.hidden_field :tab, value: @tab %>
      <%= f.date_field :date, value: @date, onchange: "this.form.requestSubmit()" %>
    <% end %>
  </div>

  <!-- 통계 카드 -->
  <%= render 'stats_cards' %>

  <!-- 메인 콘텐츠 -->
  <%= turbo_frame_tag "dashboard-content" do %>
    <%= render @tab %>
  <% end %>
</div>
```

### 6.2 통계 카드

```erb
<!-- app/views/dashboard/_stats_cards.html.erb -->
<div class="stats-cards">
  <div class="stat-card">
    <h3>오늘 체크인</h3>
    <p class="stat-value"><%= @stats[:checking_in] %></p>
  </div>
  <div class="stat-card">
    <h3>오늘 체크아웃</h3>
    <p class="stat-value"><%= @stats[:checking_out] %></p>
  </div>
  <div class="stat-card">
    <h3>현재 투숙</h3>
    <p class="stat-value"><%= @stats[:staying] %></p>
  </div>
  <div class="stat-card highlight">
    <h3>점유율</h3>
    <p class="stat-value"><%= @stats[:occupancy_rate] %>%</p>
    <p class="stat-target">목표: 80%</p>
  </div>
</div>
```

### 6.3 이벤트 피드

```erb
<!-- app/views/dashboard/_events.html.erb -->
<div class="events-feed" data-controller="events-feed" data-events-feed-refresh-interval="5000">
  <div class="events-list" data-events-feed-target="list">
    <% @events.each do |event| %>
      <div class="event-item status-<%= event.status %>">
        <div class="event-icon">
          <%= event_icon(event.event_type) %>
        </div>
        <div class="event-content">
          <p class="event-title">
            <%= event_title(event) %>
          </p>
          <p class="event-meta">
            <%= time_ago_in_words(event.created_at) %> 전
            <span class="status-badge"><%= event.status %></span>
          </p>
        </div>
      </div>
    <% end %>
  </div>
</div>
```

### 6.4 리포트 차트

```erb
<!-- app/views/reports/occupancy.html.erb -->
<div class="report-page">
  <h1>점유율 리포트</h1>

  <%= render 'period_selector' %>

  <div class="chart-container" data-controller="chart">
    <canvas data-chart-target="canvas"
            data-chart-type="line"
            data-chart-data="<%= @data.to_json %>">
    </canvas>
  </div>

  <div class="report-summary">
    <h3>목표 달성률: <%= @data[:target_achievement] %>%</h3>

    <table class="report-table">
      <thead>
        <tr>
          <th>기간</th>
          <th>점유율</th>
          <th>목표</th>
          <th>달성</th>
        </tr>
      </thead>
      <tbody>
        <% @data[:data].each do |row| %>
          <tr>
            <td><%= row[:period_label] %></td>
            <td><%= row[:occupancy_rate] %>%</td>
            <td><%= row[:target_rate] %>%</td>
            <td>
              <% achievement = (row[:occupancy_rate] / row[:target_rate] * 100).round %>
              <span class="<%= achievement >= 100 ? 'success' : 'warning' %>">
                <%= achievement %>%
              </span>
            </td>
          </tr>
        <% end %>
      </tbody>
    </table>
  </div>
</div>
```

---

## 7. 라우팅

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Dashboard
  get 'dashboard', to: 'dashboard#index'
  get 'dashboard/calendar', to: 'dashboard#calendar'
  get 'dashboard/bed_assignment', to: 'dashboard#bed_assignment'
  get 'dashboard/list', to: 'dashboard#list'
  get 'dashboard/events', to: 'dashboard#events'

  # Reports
  namespace :reports do
    get :bookings
    get :revenue
    get :occupancy
    get :cleaning
    get :laundry
  end
end
```

---

## 8. 성공 지표

### 8.1 PMS 지표

| 지표 | 목표 |
|------|------|
| 예약 처리 정확도 | > 99% |
| 채널 동기화 지연 | < 5분 |
| 시스템 가용성 | > 99.5% |

### 8.2 커뮤니케이션 모듈 지표

| 지표 | 목표 |
|------|------|
| 컨설팅 루프 왕복 횟수 | < 3회 |
| 메시지 응답 시간 | < 30분 |
| 자동 응답률 (L3) | > 60% |

---

## 9. 완료 조건 (Checklist)

- [ ] DashboardController 구현
- [ ] ReportsController 구현
- [ ] 대시보드 4개 탭 뷰 구현
- [ ] 통계 카드 컴포넌트 구현
- [ ] 캘린더 그리드 (Phase 4 재사용)
- [ ] 침대 배정 그리드 구현
- [ ] 예약 목록 테이블 구현
- [ ] 이벤트 피드 (실시간 갱신) 구현
- [ ] BookingsReport 서비스 구현
- [ ] RevenueReport 서비스 구현
- [ ] OccupancyReport 서비스 구현
- [ ] CleaningReport 서비스 구현
- [ ] LaundryReport 서비스 구현
- [ ] 리포트 차트 컴포넌트 구현
- [ ] 기간 선택기 구현
- [ ] CSV 내보내기 기능 구현
- [ ] 대시보드 4개 탭 모두 동작 확인
- [ ] 통계 카드 실시간 업데이트 확인
- [ ] 리포트 5종 생성 확인
- [ ] 모바일 반응형 UI 확인
- [ ] 모든 Phase 기능 통합 테스트 통과

---

## 10. 전체 프로젝트 완료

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
