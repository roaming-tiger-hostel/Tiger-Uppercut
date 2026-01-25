# Phase 7: Laundry (세탁 관리) - 5 Steps

> 각 step 완료 후 git commit하여 진행 상황 추적
> 의존성: Phase 6 (청소 관리) - 시트 수거와 연계

## 품목 및 기본 단가

| 코드 | 한글명 | 기본 단가 |
|------|--------|-----------|
| `sheet` | 고무줄 시트 | 1,500원 |
| `duvet_cover` | 이불 커버 | 2,500원 |
| `duvet` | 이불 | 3,000원 |
| `pillowcase` | 베개피 | 1,000원 |
| `towel` | 수건 | 1,000원 |
| `pad` | 패드 | 2,000원 |

---

## Step 7.1: Database Schema
**Branch**: `feat/phase-7-step-1-db`

### 작업 내용
- [ ] `laundry_batches` 테이블 마이그레이션 (세탁 배치)
- [ ] `laundry_batch_items` 테이블 마이그레이션 (배치별 품목)
- [ ] `laundry_prices` 테이블 마이그레이션 (호텔별 가격 설정)

### 생성할 마이그레이션

#### 1. laundry_batches 테이블
```ruby
# db/migrate/xxx_create_laundry_batches.rb
class CreateLaundryBatches < ActiveRecord::Migration[8.0]
  def change
    create_table :laundry_batches do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.integer :batch_type, null: false  # enum: pickup/delivery
      t.date :date, null: false
      t.text :note

      t.timestamps
    end

    add_index :laundry_batches, [:hotel_id, :date]
  end
end
```

#### 2. laundry_batch_items 테이블
```ruby
# db/migrate/xxx_create_laundry_batch_items.rb
class CreateLaundryBatchItems < ActiveRecord::Migration[8.0]
  def change
    create_table :laundry_batch_items do |t|
      t.references :laundry_batch, null: false, foreign_key: true
      t.integer :item_type, null: false  # enum: sheet/duvet_cover/duvet/pillowcase/towel/pad
      t.integer :quantity, null: false

      t.timestamps
    end

    add_index :laundry_batch_items, [:laundry_batch_id, :item_type], unique: true
  end
end
```

#### 3. laundry_prices 테이블
```ruby
# db/migrate/xxx_create_laundry_prices.rb
class CreateLaundryPrices < ActiveRecord::Migration[8.0]
  def change
    create_table :laundry_prices do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.integer :item_type, null: false  # enum
      t.integer :price, null: false  # 원화

      t.timestamps
    end

    add_index :laundry_prices, [:hotel_id, :item_type], unique: true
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
feat: add laundry_batches, laundry_batch_items, and laundry_prices tables
```

---

## Step 7.2: Models
**Branch**: `feat/phase-7-step-2-models`

### 작업 내용
- [ ] LaundryBatch 모델 구현
- [ ] LaundryBatchItem 모델 구현
- [ ] LaundryPrice 모델 구현
- [ ] Hotel 모델에 has_many 관계 추가
- [ ] nested_attributes 설정

### LaundryBatch 모델
```ruby
# app/models/laundry_batch.rb
class LaundryBatch < ApplicationRecord
  belongs_to :hotel
  has_many :items, class_name: 'LaundryBatchItem', dependent: :destroy

  accepts_nested_attributes_for :items, allow_destroy: true, reject_if: :all_blank

  enum batch_type: { pickup: 0, delivery: 1 }

  validates :date, presence: true
  validates :batch_type, presence: true
  validate :has_at_least_one_item

  # 정기 세탁일: 화, 금, 일
  REGULAR_DAYS = [0, 2, 5].freeze  # Sunday, Tuesday, Friday

  scope :pickups, -> { where(batch_type: :pickup) }
  scope :deliveries, -> { where(batch_type: :delivery) }
  scope :for_month, ->(year, month) {
    start_date = Date.new(year, month, 1)
    end_date = start_date.end_of_month
    where(date: start_date..end_date)
  }

  def regular_laundry_day?
    REGULAR_DAYS.include?(date.wday)
  end

  def total_items
    items.sum(&:quantity)
  end

  def total_cost
    items.sum do |item|
      price = hotel.laundry_prices.find_by(item_type: item.item_type)
      (price&.price || 0) * item.quantity
    end
  end

  private

  def has_at_least_one_item
    # 수량이 0보다 큰 아이템이 최소 1개 필요
    valid_items = items.reject(&:marked_for_destruction?).select { |i| i.quantity.to_i > 0 }
    if valid_items.empty?
      errors.add(:base, "최소 1개의 품목이 필요합니다")
    end
  end
end
```

### LaundryBatchItem 모델
```ruby
# app/models/laundry_batch_item.rb
class LaundryBatchItem < ApplicationRecord
  belongs_to :laundry_batch

  enum item_type: {
    sheet: 0,         # 고무줄 시트
    duvet_cover: 1,   # 이불 커버
    duvet: 2,         # 이불
    pillowcase: 3,    # 베개피
    towel: 4,         # 수건
    pad: 5            # 패드
  }

  validates :item_type, presence: true, uniqueness: { scope: :laundry_batch_id }
  validates :quantity, presence: true, numericality: { only_integer: true, greater_than: 0 }

  ITEM_LABELS = {
    sheet: '고무줄 시트',
    duvet_cover: '이불 커버',
    duvet: '이불',
    pillowcase: '베개피',
    towel: '수건',
    pad: '패드'
  }.freeze

  DEFAULT_PRICES = {
    sheet: 1500,
    duvet_cover: 2500,
    duvet: 3000,
    pillowcase: 1000,
    towel: 1000,
    pad: 2000
  }.freeze

  def label
    ITEM_LABELS[item_type.to_sym]
  end
end
```

### LaundryPrice 모델
```ruby
# app/models/laundry_price.rb
class LaundryPrice < ApplicationRecord
  belongs_to :hotel

  enum item_type: LaundryBatchItem.item_types

  validates :item_type, presence: true, uniqueness: { scope: :hotel_id }
  validates :price, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # 호텔에 대한 모든 가격 레코드 보장 (없으면 기본값으로 생성)
  def self.for_hotel(hotel)
    LaundryBatchItem.item_types.keys.each do |item_type|
      find_or_create_by(hotel: hotel, item_type: item_type) do |price|
        price.price = LaundryBatchItem::DEFAULT_PRICES[item_type.to_sym]
      end
    end
    where(hotel: hotel)
  end
end
```

### Hotel 모델 확장
```ruby
# app/models/hotel.rb 에 추가
class Hotel < ApplicationRecord
  # ... 기존 코드 ...

  has_many :laundry_batches, dependent: :destroy
  has_many :laundry_prices, dependent: :destroy
end
```

### 완료 기준
```bash
rails console
> hotel = Hotel.first
> batch = hotel.laundry_batches.build(batch_type: :pickup, date: Date.current)
> batch.items.build(item_type: :sheet, quantity: 10)
> batch.items.build(item_type: :duvet_cover, quantity: 5)
> batch.save!
> batch.total_items  # => 15
> batch.regular_laundry_day?  # => true/false
```

### Commit Message
```
feat: implement laundry models with item types and prices
```

---

## Step 7.3: Controller & CRUD
**Branch**: `feat/phase-7-step-3-controller`

### 작업 내용
- [ ] LaundryController 구현 (index, new, create, show, destroy)
- [ ] 비정기 세탁일 경고 로직
- [ ] 필터링 (기간, 타입)
- [ ] 라우팅 설정

### LaundryController
```ruby
# app/controllers/laundry_controller.rb
class LaundryController < ApplicationController
  before_action :require_admin_or_owner, except: [:index, :show]
  before_action :set_batch, only: [:show, :destroy]

  def index
    @batches = current_hotel.laundry_batches
                            .includes(:items)
                            .order(date: :desc)

    apply_filters
  end

  def new
    @batch = current_hotel.laundry_batches.build(date: Date.current)
    # 모든 품목 타입에 대해 빈 아이템 생성
    LaundryBatchItem.item_types.keys.each do |item_type|
      @batch.items.build(item_type: item_type, quantity: 0)
    end
  end

  def create
    @batch = current_hotel.laundry_batches.build(batch_params)

    # 비정기 세탁일 경고
    @irregular_warning = !@batch.regular_laundry_day?

    if @batch.save
      respond_to do |format|
        format.html { redirect_to laundry_index_path, notice: batch_created_message }
        format.json { render json: batch_json(@batch).merge(warning: irregular_warning_message), status: :created }
      end
    else
      # 폼 재렌더링을 위해 빈 아이템 채우기
      existing_types = @batch.items.map(&:item_type)
      LaundryBatchItem.item_types.keys.each do |item_type|
        unless existing_types.include?(item_type)
          @batch.items.build(item_type: item_type, quantity: 0)
        end
      end
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def destroy
    @batch.destroy
    redirect_to laundry_index_path, notice: "배치가 삭제되었습니다"
  end

  private

  def set_batch
    @batch = current_hotel.laundry_batches.find(params[:id])
  end

  def batch_params
    params.require(:laundry_batch).permit(
      :batch_type, :date, :note,
      items_attributes: [:id, :item_type, :quantity, :_destroy]
    )
  end

  def apply_filters
    if params[:start_date].present?
      start_d = Date.parse(params[:start_date]) rescue Date.current.beginning_of_month
      end_d = Date.parse(params[:end_date]) rescue Date.current.end_of_month
      @batches = @batches.where(date: start_d..end_d)
    end
    @batches = @batches.where(batch_type: params[:type]) if params[:type].present?
  end

  def batch_created_message
    msg = "배치가 생성되었습니다"
    msg += " (주의: 비정기 세탁일입니다)" if @irregular_warning
    msg
  end

  def irregular_warning_message
    return nil unless @irregular_warning
    "선택한 날짜(#{@batch.date})는 정기 세탁일(화, 금, 일)이 아닙니다"
  end

  def batch_json(batch)
    {
      id: batch.id,
      batch_type: batch.batch_type,
      date: batch.date,
      is_regular_day: batch.regular_laundry_day?,
      items: batch.items.map { |item|
        { item_type: item.item_type, label: item.label, quantity: item.quantity }
      },
      total_items: batch.total_items,
      total_cost: batch.total_cost
    }
  end
end
```

### 라우팅
```ruby
# config/routes.rb
Rails.application.routes.draw do
  resources :laundry, only: [:index, :new, :create, :show, :destroy] do
    collection do
      get :settlement
      get :prices
      patch :prices, to: 'laundry#update_prices'
    end
  end
end
```

### 완료 기준
- GET /laundry -> 배치 목록 렌더링
- GET /laundry/new -> 배치 생성 폼 렌더링
- POST /laundry -> 배치 생성 성공
- DELETE /laundry/:id -> 배치 삭제 성공

### Commit Message
```
feat: add laundry controller with CRUD operations
```

---

## Step 7.4: Views & Forms
**Branch**: `feat/phase-7-step-4-views`

### 작업 내용
- [ ] 배치 목록 뷰
- [ ] 배치 생성 폼 (품목별 수량 입력)
- [ ] 배치 상세 뷰
- [ ] 비정기 세탁일 경고 표시

### 배치 목록 뷰
```erb
<!-- app/views/laundry/index.html.erb -->
<div class="laundry-list">
  <header>
    <h1>세탁 관리</h1>
    <%= link_to "새 배치", new_laundry_path, class: "btn-primary" %>
    <%= link_to "월별 정산", laundry_settlement_path, class: "btn-secondary" %>
    <%= link_to "가격 설정", laundry_prices_path, class: "btn-secondary" %>
  </header>

  <div class="filters">
    <%= form_tag laundry_index_path, method: :get do %>
      <%= date_field_tag :start_date, params[:start_date], placeholder: "시작 날짜" %>
      ~
      <%= date_field_tag :end_date, params[:end_date], placeholder: "종료 날짜" %>
      <%= select_tag :type, options_for_select([['전체', ''], ['수거', 'pickup'], ['수령', 'delivery']], params[:type]) %>
      <%= submit_tag "조회", class: "btn-primary" %>
    <% end %>
  </div>

  <table class="data-table">
    <thead>
      <tr>
        <th>날짜</th>
        <th>유형</th>
        <th>품목</th>
        <th>총 수량</th>
        <th>비용</th>
        <th></th>
      </tr>
    </thead>
    <tbody>
      <% @batches.each do |batch| %>
        <tr class="<%= 'irregular' unless batch.regular_laundry_day? %>">
          <td>
            <%= batch.date.strftime("%m/%d (%a)") %>
            <% unless batch.regular_laundry_day? %>
              <span class="warning-badge">비정기</span>
            <% end %>
          </td>
          <td>
            <span class="type-badge type-<%= batch.batch_type %>">
              <%= batch.pickup? ? '수거' : '수령' %>
            </span>
          </td>
          <td>
            <% batch.items.select { |i| i.quantity > 0 }.each do |item| %>
              <span class="item-tag"><%= item.label %>: <%= item.quantity %></span>
            <% end %>
          </td>
          <td><%= batch.total_items %></td>
          <td><%= number_to_currency(batch.total_cost, unit: '원', precision: 0) %></td>
          <td>
            <%= link_to "상세", laundry_path(batch) %>
            <%= link_to "삭제", laundry_path(batch), method: :delete, data: { confirm: "삭제하시겠습니까?" } %>
          </td>
        </tr>
      <% end %>
    </tbody>
  </table>
</div>
```

### 배치 생성 폼
```erb
<!-- app/views/laundry/new.html.erb -->
<div class="laundry-form">
  <h1>새 배치 등록</h1>

  <%= form_with model: @batch, url: laundry_index_path do |f| %>
    <%= render 'shared/errors', object: @batch %>

    <div class="form-row">
      <%= f.label :date, "날짜" %>
      <%= f.date_field :date, required: true %>
      <p class="form-hint">정기 세탁일: 화, 금, 일</p>
    </div>

    <div class="form-row">
      <%= f.label :batch_type, "유형" %>
      <div class="radio-group">
        <%= f.radio_button :batch_type, "pickup", checked: true %> 수거
        <%= f.radio_button :batch_type, "delivery" %> 수령
      </div>
    </div>

    <div class="form-section">
      <h3>품목별 수량</h3>
      <p class="form-hint">수량이 0인 품목은 저장되지 않습니다.</p>

      <%= f.fields_for :items do |item_f| %>
        <div class="item-row">
          <%= item_f.hidden_field :item_type %>
          <label>
            <%= LaundryBatchItem::ITEM_LABELS[item_f.object.item_type.to_sym] %>
          </label>
          <%= item_f.number_field :quantity, min: 0, class: "quantity-input" %>
        </div>
      <% end %>
    </div>

    <div class="form-row">
      <%= f.label :note, "메모" %>
      <%= f.text_area :note, rows: 3 %>
    </div>

    <div class="form-actions">
      <%= f.submit "저장", class: "btn-primary" %>
      <%= link_to "취소", laundry_index_path, class: "btn-secondary" %>
    </div>
  <% end %>
</div>

<script>
  // 비정기 세탁일 경고
  document.querySelector('[name="laundry_batch[date]"]').addEventListener('change', function(e) {
    const date = new Date(e.target.value);
    const day = date.getDay();
    const regularDays = [0, 2, 5]; // Sunday, Tuesday, Friday

    const hint = document.querySelector('.form-hint');
    if (!regularDays.includes(day)) {
      hint.innerHTML = '<span class="warning">선택한 날짜는 비정기 세탁일입니다!</span>';
    } else {
      hint.textContent = '정기 세탁일: 화, 금, 일';
    }
  });
</script>
```

### 배치 상세 뷰
```erb
<!-- app/views/laundry/show.html.erb -->
<div class="laundry-detail">
  <header>
    <h1>배치 상세</h1>
    <%= link_to "목록으로", laundry_index_path, class: "btn-secondary" %>
  </header>

  <div class="batch-info">
    <dl>
      <dt>날짜</dt>
      <dd>
        <%= @batch.date.strftime("%Y-%m-%d (%a)") %>
        <% unless @batch.regular_laundry_day? %>
          <span class="warning-badge">비정기</span>
        <% end %>
      </dd>

      <dt>유형</dt>
      <dd><%= @batch.pickup? ? '수거' : '수령' %></dd>

      <dt>총 수량</dt>
      <dd><%= @batch.total_items %></dd>

      <dt>총 비용</dt>
      <dd><%= number_to_currency(@batch.total_cost, unit: '원', precision: 0) %></dd>
    </dl>
  </div>

  <h2>품목 내역</h2>
  <table class="data-table">
    <thead>
      <tr>
        <th>품목</th>
        <th>수량</th>
        <th>단가</th>
        <th>소계</th>
      </tr>
    </thead>
    <tbody>
      <% @batch.items.each do |item| %>
        <% price = current_hotel.laundry_prices.find_by(item_type: item.item_type)&.price || 0 %>
        <tr>
          <td><%= item.label %></td>
          <td><%= item.quantity %></td>
          <td><%= number_to_currency(price, unit: '원', precision: 0) %></td>
          <td><%= number_to_currency(price * item.quantity, unit: '원', precision: 0) %></td>
        </tr>
      <% end %>
    </tbody>
    <tfoot>
      <tr>
        <th colspan="3">합계</th>
        <th><%= number_to_currency(@batch.total_cost, unit: '원', precision: 0) %></th>
      </tr>
    </tfoot>
  </table>

  <% if @batch.note.present? %>
    <h2>메모</h2>
    <p class="batch-note"><%= @batch.note %></p>
  <% end %>
</div>
```

### 완료 기준
- 배치 목록에서 품목, 수량, 비용 확인 가능
- 배치 생성 시 품목별 수량 입력 가능
- 비정기 세탁일 경고 표시

### Commit Message
```
feat: add laundry views and forms
```

---

## Step 7.5: Settlement Report & Tests
**Branch**: `feat/phase-7-step-5-settlement`

### 작업 내용
- [ ] 월별 정산 리포트 (settlement)
- [ ] 가격 설정 기능 (prices, update_prices)
- [ ] 수거/수령 차이 알림
- [ ] 테스트 작성

### Settlement 액션 추가
```ruby
# app/controllers/laundry_controller.rb 에 추가
def settlement
  @year = params[:year]&.to_i || Date.current.year
  @month = params[:month]&.to_i || Date.current.month

  @settlement_data = calculate_settlement(@year, @month)
end

def prices
  @prices = LaundryPrice.for_hotel(current_hotel)
end

def update_prices
  params[:prices].each do |item_type, price|
    laundry_price = current_hotel.laundry_prices.find_or_initialize_by(item_type: item_type)
    laundry_price.update!(price: price.to_i)
  end

  redirect_to laundry_prices_path, notice: "가격이 수정되었습니다"
end

private

def calculate_settlement(year, month)
  batches = current_hotel.laundry_batches.for_month(year, month).includes(:items)
  prices = current_hotel.laundry_prices.index_by(&:item_type)

  pickups = batches.pickups
  deliveries = batches.deliveries

  by_item = LaundryBatchItem.item_types.keys.map do |item_type|
    pickup_qty = pickups.flat_map(&:items).select { |i| i.item_type == item_type }.sum(&:quantity)
    delivery_qty = deliveries.flat_map(&:items).select { |i| i.item_type == item_type }.sum(&:quantity)
    unit_price = prices[item_type]&.price || 0

    {
      item_type: item_type,
      label: LaundryBatchItem::ITEM_LABELS[item_type.to_sym],
      pickup_quantity: pickup_qty,
      delivery_quantity: delivery_qty,
      unit_price: unit_price,
      subtotal: pickup_qty * unit_price
    }
  end

  # 수거/수령 차이 알림 (2개 이상 차이나면)
  difference_alert = by_item.select do |item|
    diff = item[:pickup_quantity] - item[:delivery_quantity]
    diff.abs > 2
  end.map do |item|
    {
      item_type: item[:item_type],
      pickup: item[:pickup_quantity],
      delivery: item[:delivery_quantity],
      difference: item[:pickup_quantity] - item[:delivery_quantity],
      message: "분실/파손 가능성 확인 필요"
    }
  end

  {
    period: { year: year, month: month },
    summary: {
      total_pickups: pickups.count,
      total_deliveries: deliveries.count,
      total_cost: by_item.sum { |i| i[:subtotal] }
    },
    by_item: by_item,
    difference_alert: difference_alert
  }
end
```

### 월별 정산 뷰
```erb
<!-- app/views/laundry/settlement.html.erb -->
<div class="settlement-report">
  <header>
    <h1>월별 정산</h1>
    <%= link_to "목록으로", laundry_index_path, class: "btn-secondary" %>
  </header>

  <div class="period-selector">
    <%= form_tag laundry_settlement_path, method: :get do %>
      <%= select_tag :year, options_for_select((2024..2030).to_a, @year) %>년
      <%= select_tag :month, options_for_select((1..12).to_a, @month) %>월
      <%= submit_tag "조회", class: "btn-primary" %>
    <% end %>
  </div>

  <div class="summary-cards">
    <div class="card">
      <h3>총 수거 횟수</h3>
      <p class="value"><%= @settlement_data[:summary][:total_pickups] %>회</p>
    </div>
    <div class="card">
      <h3>총 수령 횟수</h3>
      <p class="value"><%= @settlement_data[:summary][:total_deliveries] %>회</p>
    </div>
    <div class="card highlight">
      <h3>총 비용</h3>
      <p class="value"><%= number_to_currency(@settlement_data[:summary][:total_cost], unit: '원', precision: 0) %></p>
    </div>
  </div>

  <% if @settlement_data[:difference_alert].any? %>
    <div class="alert alert-warning">
      <h4>수량 차이 알림</h4>
      <% @settlement_data[:difference_alert].each do |alert| %>
        <p>
          <strong><%= LaundryBatchItem::ITEM_LABELS[alert[:item_type].to_sym] %></strong>:
          수거 <%= alert[:pickup] %> / 수령 <%= alert[:delivery] %>
          (차이: <%= alert[:difference] %>) - <%= alert[:message] %>
        </p>
      <% end %>
    </div>
  <% end %>

  <h2>품목별 상세</h2>
  <table class="settlement-table">
    <thead>
      <tr>
        <th>품목</th>
        <th>수거 수량</th>
        <th>수령 수량</th>
        <th>단가</th>
        <th>소계</th>
      </tr>
    </thead>
    <tbody>
      <% @settlement_data[:by_item].each do |item| %>
        <tr class="<%= 'warning' if (item[:pickup_quantity] - item[:delivery_quantity]).abs > 2 %>">
          <td><%= item[:label] %></td>
          <td><%= item[:pickup_quantity] %></td>
          <td><%= item[:delivery_quantity] %></td>
          <td><%= number_to_currency(item[:unit_price], unit: '원', precision: 0) %></td>
          <td><%= number_to_currency(item[:subtotal], unit: '원', precision: 0) %></td>
        </tr>
      <% end %>
    </tbody>
    <tfoot>
      <tr>
        <td colspan="4"><strong>합계</strong></td>
        <td><strong><%= number_to_currency(@settlement_data[:summary][:total_cost], unit: '원', precision: 0) %></strong></td>
      </tr>
    </tfoot>
  </table>
</div>
```

### 가격 설정 뷰
```erb
<!-- app/views/laundry/prices.html.erb -->
<div class="laundry-prices">
  <header>
    <h1>세탁 가격 설정</h1>
    <%= link_to "목록으로", laundry_index_path, class: "btn-secondary" %>
  </header>

  <%= form_tag laundry_prices_path, method: :patch do %>
    <table class="data-table">
      <thead>
        <tr>
          <th>품목</th>
          <th>기본가</th>
          <th>현재 가격</th>
        </tr>
      </thead>
      <tbody>
        <% @prices.each do |price| %>
          <tr>
            <td><%= LaundryBatchItem::ITEM_LABELS[price.item_type.to_sym] %></td>
            <td><%= number_to_currency(LaundryBatchItem::DEFAULT_PRICES[price.item_type.to_sym], unit: '원', precision: 0) %></td>
            <td>
              <%= number_field_tag "prices[#{price.item_type}]", price.price, min: 0, step: 100, class: "price-input" %> 원
            </td>
          </tr>
        <% end %>
      </tbody>
    </table>

    <div class="form-actions">
      <%= submit_tag "저장", class: "btn-primary" %>
    </div>
  <% end %>
</div>
```

### 테스트
```ruby
# test/models/laundry_batch_test.rb
class LaundryBatchTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:main)
  end

  test "requires at least one item with quantity > 0" do
    batch = LaundryBatch.new(hotel: @hotel, batch_type: :pickup, date: Date.current)

    assert_not batch.valid?
    assert_includes batch.errors[:base], "최소 1개의 품목이 필요합니다"
  end

  test "identifies regular laundry days correctly" do
    # 화요일 (Tuesday = 2)
    tuesday_batch = LaundryBatch.new(date: Date.parse("2026-01-27"))
    assert tuesday_batch.regular_laundry_day?

    # 수요일 (Wednesday = 3)
    wednesday_batch = LaundryBatch.new(date: Date.parse("2026-01-28"))
    assert_not wednesday_batch.regular_laundry_day?

    # 금요일 (Friday = 5)
    friday_batch = LaundryBatch.new(date: Date.parse("2026-01-30"))
    assert friday_batch.regular_laundry_day?

    # 일요일 (Sunday = 0)
    sunday_batch = LaundryBatch.new(date: Date.parse("2026-01-25"))
    assert sunday_batch.regular_laundry_day?
  end

  test "calculates total cost correctly" do
    LaundryPrice.create!(hotel: @hotel, item_type: :sheet, price: 1500)
    LaundryPrice.create!(hotel: @hotel, item_type: :duvet_cover, price: 2500)

    batch = LaundryBatch.create!(
      hotel: @hotel,
      batch_type: :pickup,
      date: Date.current,
      items_attributes: [
        { item_type: :sheet, quantity: 10 },
        { item_type: :duvet_cover, quantity: 5 }
      ]
    )

    # 10 * 1500 + 5 * 2500 = 27500
    assert_equal 27500, batch.total_cost
  end

  test "calculates total items correctly" do
    batch = LaundryBatch.create!(
      hotel: @hotel,
      batch_type: :pickup,
      date: Date.current,
      items_attributes: [
        { item_type: :sheet, quantity: 10 },
        { item_type: :pillowcase, quantity: 8 }
      ]
    )

    assert_equal 18, batch.total_items
  end
end

# test/models/laundry_price_test.rb
class LaundryPriceTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:main)
  end

  test "for_hotel creates default prices if not exist" do
    # 기존 가격 삭제
    @hotel.laundry_prices.destroy_all

    prices = LaundryPrice.for_hotel(@hotel)

    assert_equal 6, prices.count  # 모든 품목 타입

    sheet_price = prices.find_by(item_type: :sheet)
    assert_equal 1500, sheet_price.price
  end

  test "ensures uniqueness per hotel and item_type" do
    LaundryPrice.create!(hotel: @hotel, item_type: :sheet, price: 1500)

    duplicate = LaundryPrice.new(hotel: @hotel, item_type: :sheet, price: 2000)
    assert_not duplicate.valid?
  end
end

# test/controllers/laundry_controller_test.rb
class LaundryControllerTest < ActionDispatch::IntegrationTest
  setup do
    @hotel = hotels(:main)
    @user = users(:admin)
    sign_in_as(@user)
  end

  test "creates batch with warning for irregular day" do
    # 수요일 (비정기)
    post laundry_index_path, params: {
      laundry_batch: {
        batch_type: 'pickup',
        date: '2026-01-28',  # Wednesday
        items_attributes: [
          { item_type: 'sheet', quantity: 10 }
        ]
      }
    }

    assert_response :redirect
    follow_redirect!
    assert_match /비정기/, flash[:notice]
  end

  test "settlement shows difference alert" do
    # 수거 배치
    LaundryBatch.create!(
      hotel: @hotel,
      batch_type: :pickup,
      date: Date.new(2026, 1, 27),
      items_attributes: [{ item_type: :sheet, quantity: 20 }]
    )

    # 수령 배치 (수량 차이 발생)
    LaundryBatch.create!(
      hotel: @hotel,
      batch_type: :delivery,
      date: Date.new(2026, 1, 29),
      items_attributes: [{ item_type: :sheet, quantity: 15 }]
    )

    get laundry_settlement_path(year: 2026, month: 1)

    assert_response :success
    assert_select '.alert-warning', /분실\/파손/
  end
end
```

### 완료 기준
```bash
rails test
# 모든 테스트 통과
```

### Commit Message
```
feat: complete phase 7 with settlement report and tests
```

---

## Phase 7 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 7.1 | Database Schema | ⬜ |
| 7.2 | Models | ⬜ |
| 7.3 | Controller | ⬜ |
| 7.4 | Views | ⬜ |
| 7.5 | Settlement & Tests | ⬜ |

## 다음 Phase 연결

Phase 7 완료 후:
- Phase 10에서 세탁 비용 리포트 대시보드에 통합
