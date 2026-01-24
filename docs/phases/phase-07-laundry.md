# Phase 7: Laundry (세탁 관리)

## 1. 개요

### 1.1 목표
세탁물 수거/수령 배치 관리, 월별 정산 시스템 구현.

### 1.2 의존성
- Phase 6 (청소 관리) - 시트 수거와 연계

### 1.3 예상 작업량
- 모델: 3개 (LaundryBatch, LaundryBatchItem, LaundryPrice)
- 컨트롤러: 1개 (Laundry)
- 뷰: 5개
- 마이그레이션: 3개

---

## 2. 데이터 모델

### 2.1 laundry_batches 테이블

```ruby
# db/migrate/xxx_create_laundry_batches.rb
class CreateLaundryBatches < ActiveRecord::Migration[7.1]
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

### 2.2 laundry_batch_items 테이블

```ruby
# db/migrate/xxx_create_laundry_batch_items.rb
class CreateLaundryBatchItems < ActiveRecord::Migration[7.1]
  def change
    create_table :laundry_batch_items do |t|
      t.references :laundry_batch, null: false, foreign_key: true
      t.integer :item_type, null: false  # enum
      t.integer :quantity, null: false

      t.timestamps
    end

    add_index :laundry_batch_items, [:laundry_batch_id, :item_type], unique: true
  end
end
```

### 2.3 laundry_prices 테이블

```ruby
# db/migrate/xxx_create_laundry_prices.rb
class CreateLaundryPrices < ActiveRecord::Migration[7.1]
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

---

## 3. Model 구현

### 3.1 LaundryBatch Model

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
    if items.reject(&:marked_for_destruction?).empty?
      errors.add(:base, "최소 1개의 품목이 필요합니다")
    end
  end
end
```

### 3.2 LaundryBatchItem Model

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

### 3.3 LaundryPrice Model

```ruby
# app/models/laundry_price.rb
class LaundryPrice < ApplicationRecord
  belongs_to :hotel

  enum item_type: LaundryBatchItem.item_types

  validates :item_type, presence: true, uniqueness: { scope: :hotel_id }
  validates :price, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def self.for_hotel(hotel)
    # 모든 품목에 대해 가격 레코드 보장
    LaundryBatchItem.item_types.keys.each do |item_type|
      find_or_create_by(hotel: hotel, item_type: item_type) do |price|
        price.price = LaundryBatchItem::DEFAULT_PRICES[item_type.to_sym]
      end
    end
    where(hotel: hotel)
  end
end
```

---

## 4. 품목 및 기본 단가

| 코드 | 한글명 | 기본 단가 |
|------|--------|-----------|
| `sheet` | 고무줄 시트 | 1,500원 |
| `duvet_cover` | 이불 커버 | 2,500원 |
| `duvet` | 이불 | 3,000원 |
| `pillowcase` | 베개피 | 1,000원 |
| `towel` | 수건 | 1,000원 |
| `pad` | 패드 | 2,000원 |

---

## 5. API 엔드포인트

### 5.1 배치 CRUD

#### GET /laundry
배치 목록

**Query Parameters**:
- `start_date`: 시작 날짜
- `end_date`: 종료 날짜
- `type`: pickup/delivery

**Response**:
```json
{
  "batches": [
    {
      "id": 1,
      "batch_type": "pickup",
      "date": "2026-01-22",
      "is_regular_day": true,
      "items": [
        { "item_type": "sheet", "label": "고무줄 시트", "quantity": 20 },
        { "item_type": "duvet_cover", "label": "이불 커버", "quantity": 10 }
      ],
      "total_items": 30,
      "total_cost": 55000
    }
  ]
}
```

---

#### GET /laundry/new
배치 생성 폼

---

#### POST /laundry
배치 생성

**Request Body**:
```json
{
  "laundry_batch": {
    "batch_type": "pickup",
    "date": "2026-01-22",
    "note": "특별 세탁 요청",
    "items_attributes": [
      { "item_type": "sheet", "quantity": 20 },
      { "item_type": "duvet_cover", "quantity": 10 },
      { "item_type": "pillowcase", "quantity": 15 }
    ]
  }
}
```

**Success Response (302 or 201)**:
- 배치 생성 완료

**Validation**:
- 최소 1개 품목 필수
- 수량 > 0

**Warning** (비정기 세탁일):
```json
{
  "warning": "선택한 날짜(2026-01-22)는 정기 세탁일(화, 금, 일)이 아닙니다"
}
```

---

#### GET /laundry/:id
배치 상세

---

#### DELETE /laundry/:id
배치 삭제

---

### 5.2 월별 정산

#### GET /laundry/settlement
월별 정산 리포트

**Query Parameters**:
- `year`: 연도 (default: 현재년)
- `month`: 월 (default: 현재월)

**Response**:
```json
{
  "period": {
    "year": 2026,
    "month": 1
  },
  "summary": {
    "total_pickups": 12,
    "total_deliveries": 10,
    "total_cost": 450000
  },
  "by_item": [
    {
      "item_type": "sheet",
      "label": "고무줄 시트",
      "pickup_quantity": 200,
      "delivery_quantity": 195,
      "unit_price": 1500,
      "subtotal": 300000
    },
    {
      "item_type": "duvet_cover",
      "label": "이불 커버",
      "pickup_quantity": 60,
      "delivery_quantity": 58,
      "unit_price": 2500,
      "subtotal": 150000
    }
  ],
  "difference_alert": [
    {
      "item_type": "sheet",
      "pickup": 200,
      "delivery": 195,
      "difference": 5,
      "message": "분실/파손 가능성 확인 필요"
    }
  ]
}
```

---

### 5.3 가격 설정

#### GET /laundry/prices
가격 설정 조회

**Response**:
```json
{
  "prices": [
    { "item_type": "sheet", "label": "고무줄 시트", "price": 1500 },
    { "item_type": "duvet_cover", "label": "이불 커버", "price": 2500 },
    { "item_type": "duvet", "label": "이불", "price": 3000 },
    { "item_type": "pillowcase", "label": "베개피", "price": 1000 },
    { "item_type": "towel", "label": "수건", "price": 1000 },
    { "item_type": "pad", "label": "패드", "price": 2000 }
  ]
}
```

---

#### PATCH /laundry/prices
가격 수정

**Request Body**:
```json
{
  "prices": {
    "sheet": 1600,
    "duvet_cover": 2600
  }
}
```

---

## 6. 컨트롤러 구현

```ruby
# app/controllers/laundry_controller.rb
class LaundryController < ApplicationController
  before_action :require_admin_or_owner, except: [:index, :show]
  before_action :set_batch, only: [:show, :destroy]

  def index
    @batches = current_hotel.laundry_batches
                            .includes(:items)
                            .order(date: :desc)

    @batches = @batches.where(date: start_date..end_date) if params[:start_date]
    @batches = @batches.where(batch_type: params[:type]) if params[:type]
  end

  def new
    @batch = current_hotel.laundry_batches.build(date: Date.current)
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
        format.html { redirect_to laundry_path, notice: batch_created_message }
        format.json { render json: batch_json(@batch).merge(warning: irregular_warning_message), status: :created }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def destroy
    @batch.destroy
    redirect_to laundry_path, notice: "배치가 삭제되었습니다"
  end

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

  def set_batch
    @batch = current_hotel.laundry_batches.find(params[:id])
  end

  def batch_params
    params.require(:laundry_batch).permit(
      :batch_type, :date, :note,
      items_attributes: [:id, :item_type, :quantity, :_destroy]
    )
  end

  def start_date
    Date.parse(params[:start_date]) rescue Date.current.beginning_of_month
  end

  def end_date
    Date.parse(params[:end_date]) rescue Date.current.end_of_month
  end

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

    # 수거/수령 차이 알림
    difference_alert = by_item.select do |item|
      diff = item[:pickup_quantity] - item[:delivery_quantity]
      diff.abs > 2  # 2개 이상 차이나면 알림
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

  def batch_created_message
    msg = "배치가 생성되었습니다"
    msg += " (주의: 비정기 세탁일입니다)" if @irregular_warning
    msg
  end

  def irregular_warning_message
    return nil unless @irregular_warning
    "선택한 날짜(#{@batch.date})는 정기 세탁일(화, 금, 일)이 아닙니다"
  end
end
```

---

## 7. 라우팅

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

---

## 8. 뷰 컴포넌트

### 8.1 배치 목록

```erb
<!-- app/views/laundry/index.html.erb -->
<div class="laundry-list">
  <header>
    <h1>세탁 관리</h1>
    <%= link_to "새 배치", new_laundry_path, class: "btn-primary" %>
  </header>

  <div class="filters">
    <%= form_tag laundry_index_path, method: :get do %>
      <%= date_field_tag :start_date, params[:start_date] %>
      ~
      <%= date_field_tag :end_date, params[:end_date] %>
      <%= select_tag :type, options_for_select([['전체', ''], ['수거', 'pickup'], ['수령', 'delivery']], params[:type]) %>
      <%= submit_tag "조회" %>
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
            <% batch.items.each do |item| %>
              <span class="item-tag"><%= item.label %>: <%= item.quantity %></span>
            <% end %>
          </td>
          <td><%= batch.total_items %></td>
          <td><%= number_to_currency(batch.total_cost, unit: '원') %></td>
          <td>
            <%= link_to "삭제", laundry_path(batch), method: :delete, data: { confirm: "삭제하시겠습니까?" } %>
          </td>
        </tr>
      <% end %>
    </tbody>
  </table>
</div>
```

### 8.2 배치 생성 폼

```erb
<!-- app/views/laundry/new.html.erb -->
<div class="laundry-form">
  <h1>새 배치 등록</h1>

  <%= form_with model: @batch, url: laundry_index_path do |f| %>
    <%= render 'shared/errors', object: @batch %>

    <div class="form-row">
      <%= f.label :date, "날짜" %>
      <%= f.date_field :date, required: true %>
    </div>

    <div class="form-row">
      <%= f.label :batch_type, "유형" %>
      <div class="radio-group">
        <%= f.radio_button :batch_type, "pickup" %> 수거
        <%= f.radio_button :batch_type, "delivery" %> 수령
      </div>
    </div>

    <div class="form-section">
      <h3>품목별 수량</h3>
      <%= f.fields_for :items do |item_f| %>
        <div class="item-row">
          <%= item_f.hidden_field :item_type %>
          <%= item_f.label :quantity, LaundryBatchItem::ITEM_LABELS[item_f.object.item_type.to_sym] %>
          <%= item_f.number_field :quantity, min: 0, class: "quantity-input" %>
        </div>
      <% end %>
    </div>

    <div class="form-row">
      <%= f.label :note, "메모" %>
      <%= f.text_area :note, rows: 3 %>
    </div>

    <div class="form-actions">
      <%= f.submit "저장" %>
      <%= link_to "취소", laundry_index_path %>
    </div>
  <% end %>
</div>
```

### 8.3 월별 정산 테이블

```erb
<!-- app/views/laundry/settlement.html.erb -->
<div class="settlement-report">
  <h1>월별 정산</h1>

  <div class="period-selector">
    <%= form_tag laundry_settlement_path, method: :get do %>
      <%= select_tag :year, options_for_select((2024..2030).to_a, @year) %>년
      <%= select_tag :month, options_for_select((1..12).to_a, @month) %>월
      <%= submit_tag "조회" %>
    <% end %>
  </div>

  <div class="summary-cards">
    <div class="card">
      <h3>총 수거 횟수</h3>
      <p><%= @settlement_data[:summary][:total_pickups] %>회</p>
    </div>
    <div class="card">
      <h3>총 수령 횟수</h3>
      <p><%= @settlement_data[:summary][:total_deliveries] %>회</p>
    </div>
    <div class="card highlight">
      <h3>총 비용</h3>
      <p><%= number_to_currency(@settlement_data[:summary][:total_cost], unit: '원') %></p>
    </div>
  </div>

  <% if @settlement_data[:difference_alert].any? %>
    <div class="alert alert-warning">
      <h4>수량 차이 알림</h4>
      <% @settlement_data[:difference_alert].each do |alert| %>
        <p>
          <strong><%= LaundryBatchItem::ITEM_LABELS[alert[:item_type].to_sym] %></strong>:
          수거 <%= alert[:pickup] %> / 수령 <%= alert[:delivery] %>
          (차이: <%= alert[:difference] %>)
        </p>
      <% end %>
    </div>
  <% end %>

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
        <tr>
          <td><%= item[:label] %></td>
          <td><%= item[:pickup_quantity] %></td>
          <td><%= item[:delivery_quantity] %></td>
          <td><%= number_to_currency(item[:unit_price], unit: '원') %></td>
          <td><%= number_to_currency(item[:subtotal], unit: '원') %></td>
        </tr>
      <% end %>
    </tbody>
    <tfoot>
      <tr>
        <td colspan="4"><strong>합계</strong></td>
        <td><strong><%= number_to_currency(@settlement_data[:summary][:total_cost], unit: '원') %></strong></td>
      </tr>
    </tfoot>
  </table>
</div>
```

---

## 9. 테스트 시나리오

```ruby
# test/models/laundry_batch_test.rb

test "requires at least one item" do
  batch = LaundryBatch.new(hotel: @hotel, batch_type: :pickup, date: Date.current)
  assert_not batch.valid?
  assert_includes batch.errors[:base], "최소 1개의 품목이 필요합니다"
end

test "identifies regular laundry days" do
  # 화요일
  tuesday_batch = LaundryBatch.new(date: Date.parse("2026-01-27"))  # Tuesday
  assert tuesday_batch.regular_laundry_day?

  # 수요일
  wednesday_batch = LaundryBatch.new(date: Date.parse("2026-01-28"))  # Wednesday
  assert_not wednesday_batch.regular_laundry_day?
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
```

---

## 10. 완료 조건 (Checklist)

- [ ] laundry_batches 테이블 마이그레이션
- [ ] laundry_batch_items 테이블 마이그레이션
- [ ] laundry_prices 테이블 마이그레이션
- [ ] LaundryBatch 모델 구현
- [ ] LaundryBatchItem 모델 구현
- [ ] LaundryPrice 모델 구현
- [ ] LaundryController 구현
- [ ] 라우팅 설정
- [ ] 배치 목록 뷰 구현
- [ ] 배치 생성 폼 구현
- [ ] 월별 정산 뷰 구현
- [ ] 가격 설정 뷰 구현
- [ ] 수거/수령 배치 CRUD 동작 확인
- [ ] 품목별 수량 입력 동작 확인
- [ ] 월별 정산 비용 계산 정확성 확인
- [ ] 비정기 세탁일 경고 표시 확인
- [ ] 가격 설정 수정 동작 확인
- [ ] 모든 테스트 케이스 통과

---

## 11. 다음 Phase 연결

Phase 7 완료 후:
- Phase 10에서 세탁 비용 리포트 대시보드에 통합
