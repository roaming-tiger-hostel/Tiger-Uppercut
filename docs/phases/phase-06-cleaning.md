# Phase 6: Cleaning (청소/하우스키핑) - 5 Steps

> 각 step 완료 후 git commit하여 진행 상황 추적
> 의존성: Phase 4 (예약 기본), Phase 5 (예약 고급 - 병합 예약 처리)

## 핵심 원칙

**중요**: 예약 CRUD 작업은 침대 상태를 절대 변경하지 않음

| 구분 | 물리 상태 (Physical State) | 예약 상태 (Booking Status) |
|------|--------------------------|--------------------------|
| 목적 | 침대의 실제 청소 상태 | 예약 관점의 상태 표시 |
| 변경 주체 | 청소 스태프의 액션만 | 예약 데이터에서 계산 |
| 값 | DIRTY/STRIPPED/READY/OUT_OF_ORDER | check-in/check-out/split/staying/empty |

---

## Step 6.1: Database Schema
**Branch**: `feat/phase-6-step-1-db`

### 작업 내용
- [ ] `bed_states` 테이블 마이그레이션 (침대 물리 상태)
- [ ] `bed_state_logs` 테이블 마이그레이션 (감사 로그)
- [ ] `cleaning_tasks` 테이블 마이그레이션 (청소 작업)

### 생성할 마이그레이션

#### 1. bed_states 테이블
```ruby
# db/migrate/xxx_create_bed_states.rb
class CreateBedStates < ActiveRecord::Migration[8.0]
  def change
    create_table :bed_states do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :bed, null: false, foreign_key: true
      t.date :date, null: false
      t.integer :state, null: false, default: 0  # dirty/stripped/ready/out_of_order
      t.references :updated_by, foreign_key: { to_table: :users }
      t.string :override_reason
      t.string :out_of_order_reason

      t.timestamps
    end

    add_index :bed_states, [:bed_id, :date], unique: true
    add_index :bed_states, [:hotel_id, :date]
  end
end
```

#### 2. bed_state_logs 테이블 (감사 로그)
```ruby
# db/migrate/xxx_create_bed_state_logs.rb
class CreateBedStateLogs < ActiveRecord::Migration[8.0]
  def change
    create_table :bed_state_logs do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :bed, null: false, foreign_key: true
      t.date :date, null: false
      t.string :action, null: false
      t.string :previous_state
      t.string :new_state, null: false
      t.references :performed_by, null: false, foreign_key: { to_table: :users }
      t.datetime :performed_at, null: false
      t.string :reason

      t.timestamps
    end

    add_index :bed_state_logs, [:hotel_id, :date]
    add_index :bed_state_logs, [:bed_id, :date]
  end
end
```

#### 3. cleaning_tasks 테이블
```ruby
# db/migrate/xxx_create_cleaning_tasks.rb
class CreateCleaningTasks < ActiveRecord::Migration[8.0]
  def change
    create_table :cleaning_tasks do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :bed, null: false, foreign_key: true
      t.date :date, null: false
      t.integer :task_type, null: false  # replace/remove/set
      t.boolean :completed, null: false, default: false
      t.boolean :skipped, null: false, default: false
      t.references :assigned_to, foreign_key: { to_table: :users }

      t.timestamps
    end

    add_index :cleaning_tasks, [:hotel_id, :date]
    add_index :cleaning_tasks, [:bed_id, :date], unique: true
    add_index :cleaning_tasks, :assigned_to_id
  end
end
```

### 완료 기준
```bash
rails db:migrate
rails db:migrate:status  # 모든 마이그레이션 up 확인
```

### Commit Message
```
feat: add bed_states, bed_state_logs, and cleaning_tasks tables
```

---

## Step 6.2: Models & State Machine
**Branch**: `feat/phase-6-step-2-models`

### 작업 내용
- [ ] BedState 모델 (상태 전이 로직 포함)
- [ ] BedStateLog 모델 (감사 로그)
- [ ] CleaningTask 모델

### 상태 다이어그램
```
                    ┌─────────────┐
        restore     │OUT_OF_ORDER │
      ┌─────────────┤   사용불가   │
      │             └──────┬──────┘
      │                    │ mark_out_of_order
      ▼                    │
┌──────────┐  collect   ┌──────────┐  set_linen  ┌──────────┐
│  DIRTY   │──────────► │ STRIPPED │────────────►│  READY   │
│ 청소필요  │◄──────────│ 시트수거  │◄────────────│ 사용가능  │
└──────────┘ undo_collect└──────────┘  undo_set   └──────────┘
      ▲                                                │
      │                                                │
      └────────────────── mark_dirty ──────────────────┘
```

### BedState 모델
```ruby
# app/models/bed_state.rb
class BedState < ApplicationRecord
  belongs_to :hotel
  belongs_to :bed
  belongs_to :updated_by, class_name: 'User', optional: true

  enum state: {
    dirty: 0,      # 청소 필요
    stripped: 1,   # 시트 수거 완료
    ready: 2,      # 사용 가능
    out_of_order: 3 # 사용 불가
  }

  validates :date, presence: true, uniqueness: { scope: :bed_id }
  validates :state, presence: true
  validates :out_of_order_reason, presence: true, if: :out_of_order?

  # 상태 전이 정의
  TRANSITIONS = {
    collect_linen: { from: [:dirty], to: :stripped },
    set_linen: { from: [:stripped], to: :ready },
    mark_dirty: { from: [:ready], to: :dirty },
    undo_collect: { from: [:stripped], to: :dirty },
    undo_set: { from: [:ready], to: :stripped },
    mark_out_of_order: { from: [:dirty, :stripped, :ready], to: :out_of_order },
    restore_service: { from: [:out_of_order], to: :dirty }
  }.freeze

  def can_transition?(action)
    transition = TRANSITIONS[action.to_sym]
    return false unless transition
    transition[:from].include?(state.to_sym)
  end

  def transition!(action, user:, reason: nil)
    transition = TRANSITIONS[action.to_sym]
    raise InvalidTransitionError, "Invalid action: #{action}" unless transition
    raise InvalidTransitionError, "Cannot #{action} from #{state}" unless can_transition?(action)

    previous = state
    new_state = transition[:to]

    self.state = new_state
    self.updated_by = user
    self.override_reason = reason if reason.present?
    save!

    log_transition(action, previous, new_state, user, reason)
  end

  private

  def log_transition(action, previous, new_state, user, reason)
    BedStateLog.create!(
      hotel: hotel,
      bed: bed,
      date: date,
      action: action,
      previous_state: previous,
      new_state: new_state,
      performed_by: user,
      performed_at: Time.current,
      reason: reason
    )
  end

  class InvalidTransitionError < StandardError; end
end
```

### BedStateLog 모델
```ruby
# app/models/bed_state_log.rb
class BedStateLog < ApplicationRecord
  belongs_to :hotel
  belongs_to :bed
  belongs_to :performed_by, class_name: 'User'

  validates :date, presence: true
  validates :action, presence: true
  validates :new_state, presence: true
  validates :performed_at, presence: true

  scope :for_date, ->(date) { where(date: date) }
  scope :for_bed, ->(bed) { where(bed: bed) }
  scope :recent, -> { order(performed_at: :desc) }
end
```

### CleaningTask 모델
```ruby
# app/models/cleaning_task.rb
class CleaningTask < ApplicationRecord
  belongs_to :hotel
  belongs_to :bed
  belongs_to :assigned_to, class_name: 'User', optional: true

  enum task_type: {
    replace: 0,  # 시트 전체 교체
    remove: 1,   # 시트 제거만
    set: 2       # 시트 세팅만
  }

  validates :date, presence: true, uniqueness: { scope: :bed_id }
  validates :task_type, presence: true

  scope :for_date, ->(date) { where(date: date) }
  scope :pending, -> { where(completed: false, skipped: false) }
  scope :completed, -> { where(completed: true) }
  scope :by_floor, -> { joins(bed: :room).order('rooms.floor', 'beds.name') }

  def complete!
    update!(completed: true)
  end

  def skip!(reason: nil)
    update!(skipped: true)
  end

  def status
    return :skipped if skipped?
    return :completed if completed?
    :pending
  end
end
```

### 완료 기준
```bash
rails console
> state = BedState.create!(hotel: Hotel.first, bed: Bed.first, date: Date.current, state: :dirty)
> state.can_transition?(:collect_linen)  # => true
> state.transition!(:collect_linen, user: User.first)
> state.state  # => "stripped"
```

### Commit Message
```
feat: implement BedState model with state transitions
```

---

## Step 6.3: Services (Calculator)
**Branch**: `feat/phase-6-step-3-services`

### 작업 내용
- [ ] PhysicalStateCalculator 서비스 (물리 상태 결정)
- [ ] BookingStatusCalculator 서비스 (예약 상태 결정)
- [ ] TaskTypeCalculator 서비스 (청소 작업 타입 결정)

### PhysicalStateCalculator (물리 상태 결정)
```ruby
# app/services/cleaning/physical_state_calculator.rb
module Cleaning
  class PhysicalStateCalculator
    def initialize(bed:, query_date:)
      @bed = bed
      @query_date = query_date
    end

    def call
      # 1. 명시적으로 저장된 상태가 있는지 확인
      explicit_state = BedState.find_by(bed: @bed, date: @query_date)
      return explicit_state.state.to_sym if explicit_state

      # 2. query_date 이전 마지막 체크아웃 찾기
      last_checkout = find_last_checkout

      # 3. query_date 이전 마지막 스태프 액션 찾기
      last_action = find_last_action

      # 4. 상태 결정
      determine_state(last_checkout, last_action)
    end

    private

    def find_last_checkout
      @bed.bookings
          .where("check_out_date <= ?", @query_date)
          .order(check_out_date: :desc)
          .first
          &.check_out_date
    end

    def find_last_action
      BedState.where(bed: @bed)
              .where("date <= ?", @query_date)
              .order(date: :desc)
              .first
    end

    def determine_state(last_checkout, last_action)
      # 체크아웃 기록 없음
      return last_action&.state&.to_sym || :ready if last_checkout.nil?

      # 체크아웃만 있고 스태프 액션 없음
      return :dirty if last_action.nil?

      # 둘 다 있음 - 최신 것 기준
      if last_checkout > last_action.date
        :dirty  # 새 체크아웃 발생
      else
        last_action.state.to_sym
      end
    end
  end
end
```

### BookingStatusCalculator (예약 상태 결정)
```ruby
# app/services/cleaning/booking_status_calculator.rb
module Cleaning
  class BookingStatusCalculator
    def initialize(bed:, query_date:)
      @bed = bed
      @query_date = query_date
    end

    def call
      checking_out = find_checking_out
      checking_in = find_checking_in
      staying = find_staying

      if checking_out && checking_in
        # 같은 병합 그룹이면 staying으로 처리
        if same_merge_group?(checking_out, checking_in)
          return { status: :staying, booking: staying || checking_in }
        end
        return { status: :split, check_out: checking_out, check_in: checking_in }
      end

      return { status: :check_out, booking: checking_out } if checking_out
      return { status: :check_in, booking: checking_in } if checking_in
      return { status: :staying, booking: staying } if staying

      { status: :empty }
    end

    private

    def find_checking_out
      @bed.bookings.find_by(check_out_date: @query_date)
    end

    def find_checking_in
      @bed.bookings.find_by(check_in_date: @query_date)
    end

    def find_staying
      @bed.bookings
          .where("check_in_date < ? AND check_out_date > ?", @query_date, @query_date)
          .first
    end

    def same_merge_group?(booking1, booking2)
      return false unless booking1.merged? && booking2.merged?
      booking1.merge_group_id == booking2.merge_group_id
    end
  end
end
```

### TaskTypeCalculator (청소 작업 타입 결정)
```ruby
# app/services/cleaning/task_type_calculator.rb
module Cleaning
  class TaskTypeCalculator
    def initialize(booking_status:, physical_state:, override: nil)
      @booking_status = booking_status
      @physical_state = physical_state
      @override = override
    end

    def call
      case @booking_status[:status]
      when :split
        :replace  # 무조건 교체 (오버라이드 무시)
      when :check_out
        @override || :replace
      when :check_in
        determine_checkin_task
      when :empty
        @override  # 유지보수용
      when :staying
        nil  # 작업 없음
      end
    end

    private

    def determine_checkin_task
      case @physical_state
      when :dirty then :replace
      when :stripped then :set
      when :ready then nil
      when :out_of_order then nil  # 별도 처리 필요
      end
    end
  end
end
```

### 완료 기준
```bash
rails console
> bed = Bed.first
> Cleaning::PhysicalStateCalculator.new(bed: bed, query_date: Date.current).call
# => :ready 또는 :dirty 등

> booking_status = Cleaning::BookingStatusCalculator.new(bed: bed, query_date: Date.current).call
# => { status: :check_out, booking: #<Booking...> }
```

### Commit Message
```
feat: add cleaning state calculator services
```

---

## Step 6.4: Controllers & Views
**Branch**: `feat/phase-6-step-4-views`

### 작업 내용
- [ ] CleaningController 구현 (index, staff, manage)
- [ ] BedStatesController 구현 (상태 전이 API)
- [ ] 스태프 뷰 (모바일 최적화)
- [ ] 매니저 뷰 (작업 할당)
- [ ] 라우팅 설정

### CleaningController
```ruby
# app/controllers/cleaning_controller.rb
class CleaningController < ApplicationController
  def index
    @date = parse_date(params[:date]) || Date.current
    @cleaning_data = build_cleaning_data(@date)
  end

  def staff
    @date = parse_date(params[:date]) || Date.current
    @beds_by_floor = build_staff_view_data(@date)
  end

  def manage
    @date = parse_date(params[:date]) || Date.current
    @tasks = CleaningTask.for_date(@date)
                         .includes(bed: :room)
                         .by_floor
    @staff_members = current_hotel.users.where(role: [:staff, :admin, :owner])
  end

  private

  def parse_date(date_string)
    Date.parse(date_string) rescue nil
  end

  def build_cleaning_data(date)
    beds = current_hotel.rooms.includes(:beds).flat_map(&:beds)

    beds_data = beds.map do |bed|
      physical_state = Cleaning::PhysicalStateCalculator.new(bed: bed, query_date: date).call
      booking_status = Cleaning::BookingStatusCalculator.new(bed: bed, query_date: date).call
      task_type = Cleaning::TaskTypeCalculator.new(
        booking_status: booking_status,
        physical_state: physical_state
      ).call

      {
        bed_id: bed.id,
        bed_name: bed.name,
        room_name: bed.room.name,
        floor: bed.floor,
        physical_state: physical_state,
        booking_status: booking_status[:status],
        task_type: task_type,
        guest_name: extract_guest_name(booking_status)
      }
    end

    {
      date: date,
      summary: calculate_summary(beds_data),
      by_floor: group_by_floor(beds_data)
    }
  end

  def build_staff_view_data(date)
    beds_data = build_cleaning_data(date)[:by_floor]
    beds_data
  end

  def calculate_summary(beds_data)
    {
      total_beds: beds_data.size,
      dirty: beds_data.count { |b| b[:physical_state] == :dirty },
      stripped: beds_data.count { |b| b[:physical_state] == :stripped },
      ready: beds_data.count { |b| b[:physical_state] == :ready },
      out_of_order: beds_data.count { |b| b[:physical_state] == :out_of_order }
    }
  end

  def group_by_floor(beds_data)
    beds_data.group_by { |b| b[:floor] }.sort.to_h
  end

  def extract_guest_name(booking_status)
    case booking_status[:status]
    when :check_out, :check_in, :staying
      booking_status[:booking]&.guest_name
    when :split
      "#{booking_status[:check_out]&.guest_name} -> #{booking_status[:check_in]&.guest_name}"
    end
  end
end
```

### BedStatesController
```ruby
# app/controllers/bed_states_controller.rb
class BedStatesController < ApplicationController
  def create
    bed = current_hotel.rooms.joins(:beds).where(beds: { id: params[:bed_id] }).first&.beds&.find(params[:bed_id])

    unless bed
      return render json: { success: false, error: "침대를 찾을 수 없습니다" }, status: :not_found
    end

    date = Date.parse(params[:date])
    transition = params[:transition].to_sym

    bed_state = BedState.find_or_initialize_by(bed: bed, date: date, hotel: current_hotel)

    # 초기 상태가 없으면 계산
    if bed_state.new_record?
      current_state = Cleaning::PhysicalStateCalculator.new(bed: bed, query_date: date).call
      bed_state.state = current_state
      bed_state.save!
    end

    bed_state.transition!(transition, user: current_user, reason: params[:reason])

    render json: {
      success: true,
      bed_state: {
        bed_id: bed.id,
        date: date,
        state: bed_state.state,
        updated_by: current_user.email
      }
    }
  rescue BedState::InvalidTransitionError => e
    render json: { success: false, error: e.message }, status: :unprocessable_entity
  end
end
```

### BedStateLogsController
```ruby
# app/controllers/bed_state_logs_controller.rb
class BedStateLogsController < ApplicationController
  def index
    @date = Date.parse(params[:date]) rescue Date.current
    @logs = current_hotel.bed_state_logs
                         .for_date(@date)
                         .includes(:bed, :performed_by)
                         .recent

    @logs = @logs.for_bed(params[:bed_id]) if params[:bed_id].present?

    respond_to do |format|
      format.html
      format.json { render json: logs_json(@logs) }
    end
  end

  private

  def logs_json(logs)
    {
      logs: logs.map do |log|
        {
          id: log.id,
          bed_name: log.bed.name,
          action: log.action,
          previous_state: log.previous_state,
          new_state: log.new_state,
          performed_by: log.performed_by.name,
          performed_at: log.performed_at.iso8601
        }
      end
    }
  end
end
```

### 스태프 뷰 (모바일 최적화)
```erb
<!-- app/views/cleaning/staff.html.erb -->
<div class="staff-view" data-controller="cleaning-staff" data-date="<%= @date %>">
  <header class="staff-header">
    <h1>청소 현황</h1>
    <div class="date-nav">
      <%= link_to "<", cleaning_staff_path(date: @date - 1) %>
      <span><%= @date.strftime("%m/%d (%a)") %></span>
      <%= link_to ">", cleaning_staff_path(date: @date + 1) %>
    </div>
  </header>

  <% @beds_by_floor.each do |floor, beds| %>
    <section class="floor-section">
      <h2><%= floor %>층</h2>

      <div class="beds-grid">
        <% beds.each do |bed_data| %>
          <div class="bed-card state-<%= bed_data[:physical_state] %>"
               data-bed-id="<%= bed_data[:bed_id] %>">

            <div class="bed-info">
              <span class="bed-name"><%= bed_data[:bed_name] %></span>
              <span class="room-name"><%= bed_data[:room_name] %></span>
            </div>

            <div class="booking-info">
              <% case bed_data[:booking_status] %>
              <% when :check_in %>
                <span class="badge check-in">입실</span>
                <span class="guest"><%= bed_data[:guest_name] %></span>
              <% when :check_out %>
                <span class="badge check-out">퇴실</span>
                <span class="guest"><%= bed_data[:guest_name] %></span>
              <% when :split %>
                <span class="badge split">교체</span>
                <span class="guest"><%= bed_data[:guest_name] %></span>
              <% when :staying %>
                <span class="badge staying">투숙중</span>
              <% end %>
            </div>

            <div class="state-indicator">
              <%= bed_data[:physical_state].to_s.upcase %>
            </div>

            <div class="action-buttons">
              <%= render partial: 'state_buttons', locals: { bed_data: bed_data, date: @date } %>
            </div>
          </div>
        <% end %>
      </div>
    </section>
  <% end %>
</div>
```

### 상태 전이 버튼
```erb
<!-- app/views/cleaning/_state_buttons.html.erb -->
<% case bed_data[:physical_state] %>
<% when :dirty %>
  <button class="btn-action"
          data-action="cleaning-staff#transition"
          data-transition="collect_linen"
          data-bed-id="<%= bed_data[:bed_id] %>"
          data-date="<%= date %>">
    시트 수거
  </button>

<% when :stripped %>
  <button class="btn-action btn-primary"
          data-action="cleaning-staff#transition"
          data-transition="set_linen"
          data-bed-id="<%= bed_data[:bed_id] %>"
          data-date="<%= date %>">
    시트 세팅
  </button>
  <button class="btn-action btn-secondary"
          data-action="cleaning-staff#transition"
          data-transition="undo_collect"
          data-bed-id="<%= bed_data[:bed_id] %>"
          data-date="<%= date %>">
    수거 취소
  </button>

<% when :ready %>
  <button class="btn-action btn-warning"
          data-action="cleaning-staff#transition"
          data-transition="mark_dirty"
          data-bed-id="<%= bed_data[:bed_id] %>"
          data-date="<%= date %>">
    더러움 표시
  </button>
<% end %>

<button class="btn-action btn-danger"
        data-action="cleaning-staff#transition"
        data-transition="mark_out_of_order"
        data-bed-id="<%= bed_data[:bed_id] %>"
        data-date="<%= date %>">
  사용 불가
</button>
```

### 라우팅
```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Cleaning
  get 'cleaning', to: 'cleaning#index'
  get 'cleaning/staff', to: 'cleaning#staff'
  get 'cleaning/manage', to: 'cleaning#manage'

  resources :bed_states, only: [:create]
  resources :cleaning_tasks, only: [:update]
  resources :bed_state_logs, only: [:index]
end
```

### 완료 기준
- GET /cleaning -> 청소 대시보드 렌더링
- GET /cleaning/staff -> 스태프 뷰 렌더링
- POST /bed_states -> 상태 전이 성공

### Commit Message
```
feat: add cleaning controllers and views
```

---

## Step 6.5: State Transitions & Tests
**Branch**: `feat/phase-6-step-5-transitions`

### 작업 내용
- [ ] Stimulus controller로 상태 전이 버튼
- [ ] AJAX 상태 전이 요청
- [ ] 감사 로그 확인 뷰
- [ ] 테스트 작성

### Stimulus Controller
```javascript
// app/javascript/controllers/cleaning_staff_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  async transition(event) {
    const button = event.currentTarget
    const bedId = button.dataset.bedId || button.closest('.bed-card').dataset.bedId
    const transition = button.dataset.transition
    const date = button.dataset.date || this.element.dataset.date

    let reason = null
    if (transition === 'mark_out_of_order') {
      reason = prompt('사용 불가 사유를 입력하세요:')
      if (!reason) return
    }

    try {
      const response = await fetch('/bed_states', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]').content
        },
        body: JSON.stringify({
          bed_id: bedId,
          transition: transition,
          date: date,
          reason: reason
        })
      })

      const data = await response.json()

      if (data.success) {
        // 페이지 새로고침 또는 Turbo Frame 업데이트
        location.reload()
      } else {
        alert(data.error)
      }
    } catch (error) {
      alert('오류가 발생했습니다: ' + error.message)
    }
  }
}
```

### CleaningTasksController (작업 오버라이드)
```ruby
# app/controllers/cleaning_tasks_controller.rb
class CleaningTasksController < ApplicationController
  before_action :require_admin_or_owner

  def update
    @task = current_hotel.cleaning_tasks.find(params[:id])

    if @task.update(task_params)
      respond_to do |format|
        format.html { redirect_to cleaning_manage_path(date: @task.date), notice: "작업이 수정되었습니다" }
        format.json { render json: { success: true, task: task_json(@task) } }
      end
    else
      respond_to do |format|
        format.html { redirect_to cleaning_manage_path(date: @task.date), alert: @task.errors.full_messages.join(', ') }
        format.json { render json: { success: false, errors: @task.errors }, status: :unprocessable_entity }
      end
    end
  end

  private

  def task_params
    params.require(:cleaning_task).permit(:task_type, :assigned_to_id)
  end

  def task_json(task)
    {
      id: task.id,
      bed_name: task.bed.name,
      task_type: task.task_type,
      assigned_to: task.assigned_to&.name,
      status: task.status
    }
  end
end
```

### 테스트 시나리오

#### 물리 상태 계산 테스트
```ruby
# test/services/cleaning/physical_state_calculator_test.rb
class Cleaning::PhysicalStateCalculatorTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:main)
    @bed = beds(:bed_3f_a)
  end

  test "returns dirty after checkout without staff action" do
    create_booking(bed: @bed, check_out: Date.current)

    result = Cleaning::PhysicalStateCalculator.new(
      bed: @bed,
      query_date: Date.current
    ).call

    assert_equal :dirty, result
  end

  test "returns stripped after collect_linen action" do
    create_booking(bed: @bed, check_out: Date.current)
    BedState.create!(bed: @bed, date: Date.current, state: :stripped, hotel: @hotel)

    result = Cleaning::PhysicalStateCalculator.new(
      bed: @bed,
      query_date: Date.current
    ).call

    assert_equal :stripped, result
  end

  test "returns dirty when new checkout after staff action" do
    # 1/20에 체크아웃 -> stripped 처리
    BedState.create!(bed: @bed, date: Date.parse("2026-01-20"), state: :stripped, hotel: @hotel)

    # 1/22에 새 체크아웃 발생
    create_booking(bed: @bed, check_out: Date.parse("2026-01-22"))

    result = Cleaning::PhysicalStateCalculator.new(
      bed: @bed,
      query_date: Date.parse("2026-01-22")
    ).call

    assert_equal :dirty, result
  end

  test "returns ready when no checkouts and no actions" do
    result = Cleaning::PhysicalStateCalculator.new(
      bed: @bed,
      query_date: Date.current
    ).call

    assert_equal :ready, result
  end
end
```

#### 예약 상태 계산 테스트
```ruby
# test/services/cleaning/booking_status_calculator_test.rb
class Cleaning::BookingStatusCalculatorTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:main)
    @bed = beds(:bed_3f_a)
    @user = users(:admin)
  end

  test "returns check_out when guest checking out today" do
    booking = create_booking(bed: @bed, check_out: Date.current)

    result = Cleaning::BookingStatusCalculator.new(
      bed: @bed,
      query_date: Date.current
    ).call

    assert_equal :check_out, result[:status]
    assert_equal booking, result[:booking]
  end

  test "returns split when checkout and checkin same day" do
    checkout_booking = create_booking(bed: @bed, check_in: "2026-01-20", check_out: "2026-01-22")
    checkin_booking = create_booking(bed: @bed, check_in: "2026-01-22", check_out: "2026-01-25")

    result = Cleaning::BookingStatusCalculator.new(
      bed: @bed,
      query_date: Date.parse("2026-01-22")
    ).call

    assert_equal :split, result[:status]
    assert_equal checkout_booking, result[:check_out]
    assert_equal checkin_booking, result[:check_in]
  end

  test "returns staying for merged bookings internal boundary" do
    b1 = create_booking(bed: @bed, check_in: "2026-01-20", check_out: "2026-01-23")
    b2 = create_booking(bed: @bed, check_in: "2026-01-23", check_out: "2026-01-26")

    # 병합
    Bookings::MergeService.new(bookings: [b1, b2], reason: :same_guest, created_by: @user).call

    result = Cleaning::BookingStatusCalculator.new(
      bed: @bed,
      query_date: Date.parse("2026-01-23")
    ).call

    # 병합되었으므로 split이 아닌 staying
    assert_equal :staying, result[:status]
  end

  test "returns empty when no bookings" do
    result = Cleaning::BookingStatusCalculator.new(
      bed: @bed,
      query_date: Date.current
    ).call

    assert_equal :empty, result[:status]
  end
end
```

#### 상태 전이 테스트
```ruby
# test/models/bed_state_test.rb
class BedStateTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:main)
    @bed = beds(:bed_3f_a)
    @staff = users(:staff)
  end

  test "transitions from dirty to stripped" do
    state = BedState.create!(bed: @bed, date: Date.current, state: :dirty, hotel: @hotel)

    state.transition!(:collect_linen, user: @staff)

    assert_equal "stripped", state.reload.state
  end

  test "transitions from stripped to ready" do
    state = BedState.create!(bed: @bed, date: Date.current, state: :stripped, hotel: @hotel)

    state.transition!(:set_linen, user: @staff)

    assert_equal "ready", state.reload.state
  end

  test "cannot transition from ready to stripped directly" do
    state = BedState.create!(bed: @bed, date: Date.current, state: :ready, hotel: @hotel)

    assert_raises(BedState::InvalidTransitionError) do
      state.transition!(:collect_linen, user: @staff)
    end
  end

  test "logs all transitions" do
    state = BedState.create!(bed: @bed, date: Date.current, state: :dirty, hotel: @hotel)

    state.transition!(:collect_linen, user: @staff)

    log = BedStateLog.last
    assert_equal "collect_linen", log.action
    assert_equal "dirty", log.previous_state
    assert_equal "stripped", log.new_state
    assert_equal @staff, log.performed_by
  end

  test "can mark out of order from any state except out_of_order" do
    state = BedState.create!(bed: @bed, date: Date.current, state: :ready, hotel: @hotel)

    state.transition!(:mark_out_of_order, user: @staff, reason: "수리 필요")

    assert_equal "out_of_order", state.reload.state
  end

  test "can restore service from out_of_order" do
    state = BedState.create!(
      bed: @bed,
      date: Date.current,
      state: :out_of_order,
      hotel: @hotel,
      out_of_order_reason: "수리 필요"
    )

    state.transition!(:restore_service, user: @staff)

    assert_equal "dirty", state.reload.state
  end
end
```

### 완료 기준
```bash
rails test
# 모든 테스트 통과
```

### 통합 테스트 시나리오
1. 체크아웃 예약 있는 침대 -> dirty 상태 확인
2. 시트 수거 버튼 클릭 -> stripped 상태로 전이
3. 시트 세팅 버튼 클릭 -> ready 상태로 전이
4. 감사 로그에 모든 전이 기록 확인
5. 병합된 예약의 내부 경계일 -> staying 상태 (청소 스킵)

### Commit Message
```
feat: complete phase 6 with state transitions and tests
```

---

## Phase 6 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 6.1 | Database Schema | ⬜ |
| 6.2 | Models & State Machine | ⬜ |
| 6.3 | Calculator Services | ⬜ |
| 6.4 | Controllers & Views | ⬜ |
| 6.5 | Transitions & Tests | ⬜ |

## 다음 Phase 연결

Phase 6 완료 후:
- Phase 7에서 시트 수거 시 세탁 배치 연계 가능
- Phase 10에서 청소 현황 대시보드에 통합
