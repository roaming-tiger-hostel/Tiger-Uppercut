# Phase 2: Hotel & Multi-tenancy (호텔 & 멀티테넌트)

## 1. 개요

### 1.1 목표
멀티테넌트 구조 구축. 호텔 생성, 팀 멤버 관리, 역할 기반 권한 시스템 구현.

### 1.2 의존성
- Phase 1 (인증) - `users` 테이블 필요

### 1.3 예상 작업량
- 모델: 2개 (Hotel, HotelMember)
- 컨트롤러: 2개 (Hotels, HotelMembers)
- 뷰: 6개
- 마이그레이션: 2개

---

## 2. 데이터 모델

### 2.1 hotels 테이블

```ruby
# db/migrate/xxx_create_hotels.rb
class CreateHotels < ActiveRecord::Migration[7.1]
  def change
    create_table :hotels, id: :uuid do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :timezone, null: false, default: 'Asia/Seoul'
      t.string :currency, null: false, default: 'KRW'

      t.timestamps
    end

    add_index :hotels, :slug, unique: true
  end
end
```

### 2.2 hotel_members 테이블

```ruby
# db/migrate/xxx_create_hotel_members.rb
class CreateHotelMembers < ActiveRecord::Migration[7.1]
  def change
    create_table :hotel_members do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :user, null: false, foreign_key: true
      t.integer :role, null: false, default: 0

      t.timestamps
    end

    add_index :hotel_members, [:hotel_id, :user_id], unique: true
  end
end
```

### 2.3 필드 상세

#### hotels 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | uuid | PK | 호텔 고유 ID (UUID) |
| `name` | string(255) | NOT NULL | 호텔 표시 이름 |
| `slug` | string(100) | NOT NULL, UNIQUE | URL용 슬러그 (영문소문자, 숫자, 하이픈) |
| `timezone` | string(50) | NOT NULL, default: 'Asia/Seoul' | 타임존 |
| `currency` | string(3) | NOT NULL, default: 'KRW' | 통화 코드 |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

#### hotel_members 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK, auto-increment | 멤버십 ID |
| `hotel_id` | uuid | FK(hotels), NOT NULL | 호텔 FK |
| `user_id` | bigint | FK(users), NOT NULL | 사용자 FK |
| `role` | integer(enum) | NOT NULL, default: 0 | 역할 (0=staff, 1=admin, 2=owner) |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

### 2.4 Model 구현

```ruby
# app/models/hotel.rb
class Hotel < ApplicationRecord
  has_many :hotel_members, dependent: :destroy
  has_many :users, through: :hotel_members
  has_many :rooms, dependent: :destroy
  has_many :bookings, dependent: :destroy

  validates :name, presence: true, length: { maximum: 255 }
  validates :slug, presence: true,
                   uniqueness: true,
                   length: { maximum: 100 },
                   format: { with: /\A[a-z0-9\-]+\z/, message: "영문 소문자, 숫자, 하이픈만 사용 가능합니다" }
  validates :timezone, presence: true
  validates :currency, presence: true, length: { is: 3 }

  SUPPORTED_TIMEZONES = [
    'Asia/Seoul',
    'Asia/Tokyo',
    'Asia/Bangkok',
    'Europe/London',
    'America/New_York'
  ].freeze

  SUPPORTED_CURRENCIES = %w[KRW USD JPY EUR THB].freeze

  validates :timezone, inclusion: { in: SUPPORTED_TIMEZONES }
  validates :currency, inclusion: { in: SUPPORTED_CURRENCIES }

  def owners
    users.joins(:hotel_members).where(hotel_members: { role: :owner })
  end

  def admins
    users.joins(:hotel_members).where(hotel_members: { role: [:owner, :admin] })
  end
end
```

```ruby
# app/models/hotel_member.rb
class HotelMember < ApplicationRecord
  belongs_to :hotel
  belongs_to :user

  enum role: { staff: 0, admin: 1, owner: 2 }

  validates :user_id, uniqueness: { scope: :hotel_id, message: "이미 이 호텔의 멤버입니다" }

  validate :at_least_one_owner, on: :update

  private

  def at_least_one_owner
    return unless role_changed? && role_was == 'owner'

    if hotel.hotel_members.where(role: :owner).where.not(id: id).count.zero?
      errors.add(:role, "호텔에는 최소 1명의 Owner가 필요합니다")
    end
  end
end
```

---

## 3. 역할 및 권한 매트릭스

### 3.1 역할별 권한

| 기능 | Owner | Admin | Staff |
|------|-------|-------|-------|
| 예약 조회 | O | O | O |
| 예약 생성/수정 | O | O | X |
| 예약 삭제 | O | O | X |
| 청소 작업 | O | O | O |
| 세탁 관리 | O | O | 조회만 |
| 팀 멤버 추가/제거 | O | X | X |
| 역할 변경 | O | X | X |
| 호텔 설정 변경 | O | 일부 | X |
| 호텔 삭제 | O | X | X |

### 3.2 권한 체크 헬퍼

```ruby
# app/controllers/concerns/hotel_authorization.rb
module HotelAuthorization
  extend ActiveSupport::Concern

  included do
    helper_method :current_hotel, :current_membership
  end

  private

  def current_hotel
    @current_hotel ||= Hotel.find(session[:current_hotel_id]) if session[:current_hotel_id]
  end

  def current_membership
    @current_membership ||= current_user&.hotel_members&.find_by(hotel: current_hotel)
  end

  def set_current_hotel!
    unless current_hotel
      redirect_to hotels_path, alert: "호텔을 선택해주세요"
    end
  end

  def authorize_hotel_access!
    return if current_user&.is_super_admin?
    return if current_membership

    redirect_to hotels_path, alert: "접근 권한이 없습니다"
  end

  def require_role(*roles)
    return if current_user&.is_super_admin?

    unless roles.map(&:to_s).include?(current_membership&.role)
      redirect_to root_path, alert: "이 작업을 수행할 권한이 없습니다"
    end
  end

  def require_owner
    require_role(:owner)
  end

  def require_admin_or_owner
    require_role(:owner, :admin)
  end
end
```

---

## 4. API 엔드포인트

### 4.1 호텔 CRUD

#### GET /hotels
소속 호텔 목록 (호텔 선택 화면)

**Response**: HTML
```erb
<!-- 사용자가 소속된 호텔 목록 표시 -->
<!-- Super Admin인 경우 모든 호텔 표시 -->
```

**데이터**:
```ruby
if current_user.is_super_admin?
  @hotels = Hotel.all
else
  @hotels = current_user.hotels
end
```

---

#### GET /hotels/new
호텔 생성 폼

---

#### POST /hotels
호텔 생성

**Request Body**:
```json
{
  "hotel": {
    "name": "서울 게스트하우스",
    "slug": "seoul-guesthouse",
    "timezone": "Asia/Seoul",
    "currency": "KRW"
  }
}
```

**Success Response (302 Redirect)**:
- 생성자를 Owner로 등록
- `/hotels`로 리다이렉트

**Validation Rules**:
- `name`: 필수
- `slug`: 필수, 유니크, 영문소문자/숫자/하이픈만
- `timezone`: 지원 목록 내 값
- `currency`: 지원 목록 내 값

---

#### POST /hotels/:id/select
호텔 선택 (컨텍스트 전환)

**Success Response (302 Redirect)**:
- `session[:current_hotel_id]` 설정
- `/dashboard`로 리다이렉트

**Error Response (403 Forbidden)**:
- 소속되지 않은 호텔 선택 시도

---

#### GET /hotels/:id/edit
호텔 설정 페이지 (Owner 전용)

---

#### PATCH /hotels/:id
호텔 정보 수정

**Request Body**:
```json
{
  "hotel": {
    "name": "새로운 이름",
    "timezone": "Asia/Tokyo"
  }
}
```

**Note**: `slug`는 수정 불가 (URL 안정성)

---

#### DELETE /hotels/:id
호텔 삭제 (Owner 또는 Super Admin 전용)

**Cascade 삭제 대상**:
- hotel_members
- rooms → beds
- bookings
- 기타 관련 데이터

---

### 4.2 팀 멤버 관리

#### GET /hotels/:hotel_id/members
멤버 목록 조회

**Response**: HTML 또는 JSON
```json
{
  "members": [
    {
      "id": 1,
      "user": {
        "id": 10,
        "email": "owner@example.com",
        "name": "관리자"
      },
      "role": "owner",
      "created_at": "2026-01-01T00:00:00Z"
    }
  ]
}
```

---

#### POST /hotels/:hotel_id/members
멤버 추가 (Owner 전용)

**Request Body**:
```json
{
  "hotel_member": {
    "email": "staff@example.com",
    "role": "staff"
  }
}
```

**처리 플로우**:
```ruby
def create
  user = User.find_by(email: params[:hotel_member][:email]&.downcase)

  if user.nil?
    flash[:alert] = "해당 이메일로 등록된 사용자가 없습니다. 먼저 회원가입이 필요합니다."
    return redirect_to hotel_members_path(@hotel)
  end

  @member = @hotel.hotel_members.build(user: user, role: params[:hotel_member][:role])

  if @member.save
    redirect_to hotel_members_path(@hotel), notice: "멤버가 추가되었습니다"
  else
    render :index, status: :unprocessable_entity
  end
end
```

---

#### PATCH /hotels/:hotel_id/members/:id
역할 변경 (Owner 전용)

**Request Body**:
```json
{
  "hotel_member": {
    "role": "admin"
  }
}
```

**Validation**:
- 마지막 Owner의 역할 변경 불가
- Owner만 변경 가능

---

#### DELETE /hotels/:hotel_id/members/:id
멤버 제거 (Owner 전용)

**Validation**:
- 마지막 Owner는 제거 불가
- 자기 자신 제거 가능 (탈퇴)

---

## 5. 컨트롤러 구현

### 5.1 HotelsController

```ruby
# app/controllers/hotels_controller.rb
class HotelsController < ApplicationController
  include HotelAuthorization

  skip_before_action :set_current_hotel!, only: [:index, :new, :create, :select]
  before_action :set_hotel, only: [:edit, :update, :destroy, :select]
  before_action :require_owner, only: [:edit, :update, :destroy]

  def index
    @hotels = if current_user.is_super_admin?
                Hotel.all.order(:name)
              else
                current_user.hotels.order(:name)
              end
  end

  def new
    @hotel = Hotel.new
  end

  def create
    @hotel = Hotel.new(hotel_params)

    if @hotel.save
      # 생성자를 Owner로 등록
      @hotel.hotel_members.create!(user: current_user, role: :owner)
      redirect_to hotels_path, notice: "호텔이 생성되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def select
    membership = current_user.hotel_members.find_by(hotel: @hotel)

    unless membership || current_user.is_super_admin?
      return redirect_to hotels_path, alert: "접근 권한이 없습니다"
    end

    session[:current_hotel_id] = @hotel.id
    redirect_to dashboard_path
  end

  def edit
  end

  def update
    if @hotel.update(hotel_update_params)
      redirect_to edit_hotel_path(@hotel), notice: "호텔 정보가 수정되었습니다"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @hotel.destroy
    session.delete(:current_hotel_id) if session[:current_hotel_id] == @hotel.id
    redirect_to hotels_path, notice: "호텔이 삭제되었습니다"
  end

  private

  def set_hotel
    @hotel = Hotel.find(params[:id])
  end

  def hotel_params
    params.require(:hotel).permit(:name, :slug, :timezone, :currency)
  end

  def hotel_update_params
    # slug는 수정 불가
    params.require(:hotel).permit(:name, :timezone, :currency)
  end
end
```

### 5.2 HotelMembersController

```ruby
# app/controllers/hotel_members_controller.rb
class HotelMembersController < ApplicationController
  include HotelAuthorization

  before_action :set_hotel
  before_action :set_member, only: [:update, :destroy]
  before_action :require_owner, except: [:index]

  def index
    @members = @hotel.hotel_members.includes(:user).order(role: :desc, created_at: :asc)
  end

  def create
    email = params[:hotel_member][:email]&.downcase
    user = User.find_by(email: email)

    if user.nil?
      flash[:alert] = "해당 이메일(#{email})로 등록된 사용자가 없습니다"
      return redirect_to hotel_members_path(@hotel)
    end

    @member = @hotel.hotel_members.build(user: user, role: params[:hotel_member][:role])

    if @member.save
      redirect_to hotel_members_path(@hotel), notice: "#{user.name}님이 추가되었습니다"
    else
      flash[:alert] = @member.errors.full_messages.join(', ')
      redirect_to hotel_members_path(@hotel)
    end
  end

  def update
    if @member.update(member_params)
      redirect_to hotel_members_path(@hotel), notice: "역할이 변경되었습니다"
    else
      flash[:alert] = @member.errors.full_messages.join(', ')
      redirect_to hotel_members_path(@hotel)
    end
  end

  def destroy
    if @member.role == 'owner' && @hotel.hotel_members.where(role: :owner).count == 1
      flash[:alert] = "마지막 Owner는 제거할 수 없습니다"
      return redirect_to hotel_members_path(@hotel)
    end

    @member.destroy
    redirect_to hotel_members_path(@hotel), notice: "멤버가 제거되었습니다"
  end

  private

  def set_hotel
    @hotel = Hotel.find(params[:hotel_id])
  end

  def set_member
    @member = @hotel.hotel_members.find(params[:id])
  end

  def member_params
    params.require(:hotel_member).permit(:role)
  end
end
```

---

## 6. 라우팅

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Hotels
  resources :hotels do
    post :select, on: :member
    resources :members, controller: 'hotel_members', only: [:index, :create, :update, :destroy]
  end

  # Dashboard (Phase 10에서 구현, 임시 라우트)
  get 'dashboard', to: 'dashboard#index'
end
```

---

## 7. 뷰 컴포넌트

### 7.1 호텔 선택 화면 (hotels/index.html.erb)

**레이아웃**:
- 호텔 카드 그리드
- 각 카드: 호텔명, 역할 뱃지, 선택 버튼
- "새 호텔 만들기" 버튼

**UI 요소**:
```erb
<div class="hotel-grid">
  <% @hotels.each do |hotel| %>
    <div class="hotel-card">
      <h3><%= hotel.name %></h3>
      <span class="role-badge"><%= hotel.hotel_members.find_by(user: current_user)&.role %></span>
      <%= button_to "선택", select_hotel_path(hotel), method: :post, class: "btn-primary" %>
    </div>
  <% end %>

  <div class="hotel-card hotel-card--new">
    <%= link_to "새 호텔 만들기", new_hotel_path, class: "btn-secondary" %>
  </div>
</div>
```

### 7.2 호텔 생성 폼 (hotels/new.html.erb)

**필드**:
- 호텔명 (text, required)
- 슬러그 (text, required, pattern: [a-z0-9\-]+)
- 타임존 (select)
- 통화 (select)

### 7.3 팀 멤버 관리 (hotel_members/index.html.erb)

**레이아웃**:
- 멤버 테이블
- 멤버 추가 폼 (Owner만 표시)

**테이블 컬럼**:
- 이름
- 이메일
- 역할 (select로 변경 가능)
- 추가일
- 액션 (제거 버튼)

---

## 8. ApplicationController 확장

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  include HotelAuthorization

  before_action :authenticate_user!
  before_action :set_current_hotel!
  before_action :authorize_hotel_access!

  # ... Phase 1의 인증 메서드들 ...

  private

  def set_current_hotel!
    return if controller_name == 'hotels' || controller_name == 'sessions' || controller_name == 'users'

    unless current_hotel
      redirect_to hotels_path, alert: "호텔을 선택해주세요"
    end
  end
end
```

---

## 9. 테스트 시나리오

### 9.1 호텔 생성 테스트

```ruby
# test/controllers/hotels_controller_test.rb

test "creates hotel and assigns creator as owner" do
  sign_in(@user)

  assert_difference "Hotel.count", 1 do
    assert_difference "HotelMember.count", 1 do
      post hotels_path, params: {
        hotel: {
          name: "테스트 호텔",
          slug: "test-hotel",
          timezone: "Asia/Seoul",
          currency: "KRW"
        }
      }
    end
  end

  hotel = Hotel.last
  assert_equal @user, hotel.hotel_members.find_by(role: :owner).user
end

test "rejects duplicate slug" do
  sign_in(@user)
  Hotel.create!(name: "기존 호텔", slug: "existing-slug")

  assert_no_difference "Hotel.count" do
    post hotels_path, params: {
      hotel: { name: "새 호텔", slug: "existing-slug" }
    }
  end
  assert_response :unprocessable_entity
end

test "rejects invalid slug format" do
  sign_in(@user)

  assert_no_difference "Hotel.count" do
    post hotels_path, params: {
      hotel: { name: "새 호텔", slug: "Invalid Slug!" }
    }
  end
  assert_response :unprocessable_entity
end
```

### 9.2 호텔 선택 테스트

```ruby
test "select hotel sets session" do
  sign_in(@user)
  hotel = create_hotel_with_member(@user, :staff)

  post select_hotel_path(hotel)

  assert_equal hotel.id, session[:current_hotel_id]
  assert_redirected_to dashboard_path
end

test "cannot select hotel without membership" do
  sign_in(@user)
  other_hotel = Hotel.create!(name: "다른 호텔", slug: "other")

  post select_hotel_path(other_hotel)

  assert_nil session[:current_hotel_id]
  assert_redirected_to hotels_path
end

test "super admin can select any hotel" do
  @user.update!(is_super_admin: true)
  sign_in(@user)
  any_hotel = Hotel.create!(name: "아무 호텔", slug: "any-hotel")

  post select_hotel_path(any_hotel)

  assert_equal any_hotel.id, session[:current_hotel_id]
end
```

### 9.3 멤버 관리 테스트

```ruby
test "owner can add member" do
  sign_in(@owner)
  new_user = User.create!(email: "new@example.com", password: "password", name: "신규")

  assert_difference "HotelMember.count", 1 do
    post hotel_members_path(@hotel), params: {
      hotel_member: { email: "new@example.com", role: "staff" }
    }
  end
end

test "staff cannot add member" do
  sign_in(@staff)

  assert_no_difference "HotelMember.count" do
    post hotel_members_path(@hotel), params: {
      hotel_member: { email: "new@example.com", role: "staff" }
    }
  end
  assert_redirected_to root_path
end

test "cannot remove last owner" do
  sign_in(@owner)
  # @owner가 유일한 owner인 상태

  delete hotel_member_path(@hotel, @owner_membership)

  assert @owner_membership.reload.persisted?
end

test "owner can change role" do
  sign_in(@owner)
  staff_member = @hotel.hotel_members.create!(user: create(:user), role: :staff)

  patch hotel_member_path(@hotel, staff_member), params: {
    hotel_member: { role: "admin" }
  }

  assert_equal "admin", staff_member.reload.role
end
```

### 9.4 권한 테스트

```ruby
test "staff cannot access hotel settings" do
  sign_in(@staff)
  select_hotel(@hotel)

  get edit_hotel_path(@hotel)

  assert_redirected_to root_path
end

test "admin cannot delete hotel" do
  sign_in(@admin)
  select_hotel(@hotel)

  delete hotel_path(@hotel)

  assert_redirected_to root_path
  assert Hotel.exists?(@hotel.id)
end
```

---

## 10. 에러 처리

| 에러 상황 | HTTP Status | 메시지 |
|----------|-------------|--------|
| slug 중복 | 422 | "이미 사용 중인 슬러그입니다" |
| slug 형식 오류 | 422 | "영문 소문자, 숫자, 하이픈만 사용 가능합니다" |
| 호텔 접근 권한 없음 | 403 | "접근 권한이 없습니다" |
| 역할 권한 부족 | 403 | "이 작업을 수행할 권한이 없습니다" |
| 사용자 미존재 | 404 | "해당 이메일로 등록된 사용자가 없습니다" |
| 이미 멤버임 | 422 | "이미 이 호텔의 멤버입니다" |
| 마지막 Owner | 422 | "호텔에는 최소 1명의 Owner가 필요합니다" |

---

## 11. 완료 조건 (Checklist)

- [ ] hotels 테이블 마이그레이션 생성 및 적용
- [ ] hotel_members 테이블 마이그레이션 생성 및 적용
- [ ] Hotel 모델 구현 (validation 포함)
- [ ] HotelMember 모델 구현 (enum, validation 포함)
- [ ] HotelsController 구현
- [ ] HotelMembersController 구현
- [ ] HotelAuthorization concern 구현
- [ ] 라우팅 설정
- [ ] 호텔 선택 화면 구현
- [ ] 호텔 생성/수정 폼 구현
- [ ] 팀 멤버 관리 UI 구현
- [ ] 호텔 생성 → 생성자 Owner 등록 확인
- [ ] 호텔 선택 → session 저장 확인
- [ ] 미소속 호텔 접근 차단 확인
- [ ] Owner만 멤버 관리 가능 확인
- [ ] Staff 권한으로 예약 수정 차단 확인
- [ ] 마지막 Owner 보호 확인
- [ ] Super Admin 전체 접근 확인
- [ ] 모든 테스트 케이스 통과

---

## 12. 다음 Phase 연결

Phase 2 완료 후:
- Phase 3에서 `rooms` 테이블이 `hotels.id`를 FK로 참조
- `current_hotel`, `current_membership` 헬퍼가 전체 시스템에서 사용됨
- 모든 데이터 쿼리에 `hotel_id` 스코핑 적용
