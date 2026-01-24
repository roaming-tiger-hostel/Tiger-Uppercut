# Phase 2: Hotel (호텔 관리)

## 1. 개요

### 1.1 목표
호텔 및 호텔 그룹 관리 시스템 구축.
- 호텔 생성/수정/삭제
- 호텔 그룹 (체인) 관리
- 호텔별 역할 및 접근 권한
- 위탁 관리
- 역할 기반 세션 만료

### 1.2 역할 구조

| 역할 | 권한 | 세션 유효기간 |
|------|------|--------------|
| admin | 호텔 전체 권한, 매출/민감정보 접근, 멤버 관리 | 8시간 |
| manager | 업무 배정, 민감정보 제외 | 8시간 |
| staff | 본인 업무만 | 12시간 |
| guest | 본인 예약/요청만 | 7일 |

**소유권**: Hotel.owner_id로 별도 관리 (역할과 분리)

### 1.3 의존성
- Phase 1: Authentication (User, Session, Current)

### 1.4 예상 작업량
- 모델: 3개 (Hotel, HotelGroup, HotelAccess)
- 컨트롤러: 4개
- 뷰: 10개
- 마이그레이션: 3개

---

## 2. 데이터 모델

### 2.1 hotel_groups 테이블

```ruby
# db/migrate/xxx_create_hotel_groups.rb
class CreateHotelGroups < ActiveRecord::Migration[8.0]
  def change
    create_table :hotel_groups do |t|
      t.string :name, null: false
      t.references :owner, null: false, foreign_key: { to_table: :users }

      t.timestamps
    end
  end
end
```

### 2.2 hotels 테이블

```ruby
# db/migrate/xxx_create_hotels.rb
class CreateHotels < ActiveRecord::Migration[8.0]
  def change
    create_table :hotels do |t|
      t.string :name, null: false
      t.string :address
      t.string :phone
      t.references :owner, null: false, foreign_key: { to_table: :users }
      t.references :hotel_group, foreign_key: true  # optional

      t.timestamps
    end
  end
end
```

### 2.3 hotel_accesses 테이블

```ruby
# db/migrate/xxx_create_hotel_accesses.rb
class CreateHotelAccesses < ActiveRecord::Migration[8.0]
  def change
    create_table :hotel_accesses do |t|
      t.references :user, null: false, foreign_key: true
      t.references :hotel, null: false, foreign_key: true
      t.integer :role, null: false, default: 0  # enum
      t.references :delegated_by, foreign_key: { to_table: :users }  # 위탁한 사람

      t.timestamps
    end

    add_index :hotel_accesses, [:user_id, :hotel_id], unique: true
  end
end
```

### 2.4 필드 상세

#### hotel_groups 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK | 그룹 고유 ID |
| `name` | string | NOT NULL | 그룹명 |
| `owner_id` | bigint | FK, NOT NULL | 그룹 소유자 |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

#### hotels 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK | 호텔 고유 ID |
| `name` | string | NOT NULL | 호텔명 |
| `address` | string | - | 주소 |
| `phone` | string | - | 연락처 |
| `owner_id` | bigint | FK, NOT NULL | 호텔 소유자 |
| `hotel_group_id` | bigint | FK | 소속 그룹 (optional) |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

#### hotel_accesses 테이블

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK | 접근 권한 고유 ID |
| `user_id` | bigint | FK, NOT NULL | 사용자 |
| `hotel_id` | bigint | FK, NOT NULL | 호텔 |
| `role` | integer | NOT NULL, default: 0 | 역할 (enum) |
| `delegated_by_id` | bigint | FK | 위탁한 사람 |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

---

## 3. 모델 구현

### 3.1 HotelGroup 모델

```ruby
# app/models/hotel_group.rb
class HotelGroup < ApplicationRecord
  belongs_to :owner, class_name: "User"
  has_many :hotels, dependent: :nullify

  validates :name, presence: true
end
```

### 3.2 Hotel 모델

```ruby
# app/models/hotel.rb
class Hotel < ApplicationRecord
  belongs_to :owner, class_name: "User"
  belongs_to :hotel_group, optional: true
  has_many :hotel_accesses, dependent: :destroy
  has_many :users, through: :hotel_accesses

  validates :name, presence: true

  # 소유자인지 확인
  def owned_by?(user)
    owner_id == user.id
  end

  # 위탁하기
  def delegate_to(user, delegated_by:)
    hotel_accesses.create!(
      user: user,
      role: :admin,
      delegated_by: delegated_by
    )
  end

  # 위탁 취소
  def revoke_delegation(user)
    hotel_accesses.where(user: user).where.not(delegated_by: nil).destroy_all
  end
end
```

### 3.3 HotelAccess 모델

```ruby
# app/models/hotel_access.rb
class HotelAccess < ApplicationRecord
  belongs_to :user
  belongs_to :hotel
  belongs_to :delegated_by, class_name: "User", optional: true

  enum :role, {
    guest: 0,
    staff: 1,
    manager: 2,
    admin: 3
  }

  validates :user_id, uniqueness: { scope: :hotel_id }
  validates :role, presence: true

  # 위탁받은 권한인지
  def delegated?
    delegated_by_id.present?
  end
end
```

### 3.4 User 모델 확장

```ruby
# app/models/user.rb
class User < ApplicationRecord
  # 기존 코드 유지...

  has_many :hotel_accesses, dependent: :destroy
  has_many :accessible_hotels, through: :hotel_accesses, source: :hotel
  has_many :owned_hotels, class_name: "Hotel", foreign_key: :owner_id, dependent: :destroy
  has_many :owned_hotel_groups, class_name: "HotelGroup", foreign_key: :owner_id, dependent: :destroy

  # Phase 2: 호텔 역할 기반 세션 만료
  def session_duration
    return 4.hours if is_super_admin?

    highest_role = hotel_accesses.maximum(:role)
    case highest_role
    when "admin" then 8.hours
    when "manager" then 8.hours
    when "staff" then 12.hours
    else 7.days
    end
  end

  # 특정 호텔에서의 역할
  def role_in(hotel)
    return :owner if hotel.owned_by?(self)
    hotel_accesses.find_by(hotel: hotel)&.role
  end

  # 특정 호텔 접근 가능 여부
  def can_access?(hotel)
    is_super_admin? || hotel.owned_by?(self) || hotel_accesses.exists?(hotel: hotel)
  end
end
```

---

## 4. Current 클래스 확장

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session
  attribute :hotel  # 현재 선택된 호텔

  delegate :user, to: :session, allow_nil: true

  def hotel_access
    return nil unless user && hotel
    @hotel_access ||= user.hotel_accesses.find_by(hotel: hotel)
  end

  def role
    return :super_admin if user&.is_super_admin?
    return :owner if hotel&.owned_by?(user)
    hotel_access&.role&.to_sym
  end
end
```

---

## 5. API 엔드포인트

### 5.1 호텔 관리

#### GET /hotels
내가 접근 가능한 호텔 목록

**Response**:
```json
{
  "owned_hotels": [...],
  "accessible_hotels": [...]
}
```

---

#### POST /hotels
호텔 생성

**Request Body**:
```json
{
  "hotel": {
    "name": "서울 호텔",
    "address": "서울시 강남구",
    "phone": "02-1234-5678",
    "hotel_group_id": 1
  }
}
```

**Success Response (302 Redirect)**:
- 호텔 상세 페이지로 리다이렉트

---

#### GET /hotels/:id
호텔 상세 (대시보드)

**Response**: HTML (호텔 대시보드)

---

#### PATCH /hotels/:id
호텔 정보 수정 (소유자/admin만)

---

#### DELETE /hotels/:id
호텔 삭제 (소유자만)

---

### 5.2 호텔 멤버 관리

#### GET /hotels/:hotel_id/members
호텔 멤버 목록 (admin만)

---

#### POST /hotels/:hotel_id/members
멤버 초대 (admin만)

**Request Body**:
```json
{
  "member": {
    "email": "staff@example.com",
    "role": "staff"
  }
}
```

**동작**:
1. 이메일로 사용자 조회
2. 없으면 User 생성 + magic link 발송
3. HotelAccess 생성

---

#### PATCH /hotels/:hotel_id/members/:id
멤버 역할 변경 (admin만)

---

#### DELETE /hotels/:hotel_id/members/:id
멤버 제거 (admin만)

---

### 5.3 위탁 관리

#### POST /hotels/:hotel_id/delegate
호텔 위탁 (소유자만)

**Request Body**:
```json
{
  "delegation": {
    "email": "manager@example.com"
  }
}
```

**동작**:
1. 이메일로 사용자 조회 (없으면 생성)
2. HotelAccess(role: admin, delegated_by: current_user) 생성
3. 알림 이메일 발송

---

#### DELETE /hotels/:hotel_id/delegate/:user_id
위탁 취소 (소유자만)

---

### 5.4 호텔 그룹 관리

#### GET /hotel_groups
내 호텔 그룹 목록

---

#### POST /hotel_groups
호텔 그룹 생성

**Request Body**:
```json
{
  "hotel_group": {
    "name": "OO 호텔 체인"
  }
}
```

---

#### PATCH /hotel_groups/:id
그룹 정보 수정

---

#### DELETE /hotel_groups/:id
그룹 삭제 (소속 호텔은 그룹에서 분리)

---

### 5.5 호텔 선택

#### POST /hotels/:id/select
현재 세션에서 사용할 호텔 선택

**동작**:
1. 접근 권한 확인
2. `session[:current_hotel_id]` 설정
3. 호텔 대시보드로 리다이렉트

---

## 6. 컨트롤러 구현

### 6.1 HotelsController

```ruby
# app/controllers/hotels_controller.rb
class HotelsController < ApplicationController
  before_action :set_hotel, only: [:show, :edit, :update, :destroy, :select]
  before_action :authorize_owner!, only: [:destroy]
  before_action :authorize_admin!, only: [:edit, :update]

  def index
    @owned_hotels = Current.user.owned_hotels
    @accessible_hotels = Current.user.accessible_hotels
  end

  def show
    set_current_hotel
  end

  def new
    @hotel = Hotel.new
  end

  def create
    @hotel = Current.user.owned_hotels.build(hotel_params)

    if @hotel.save
      # 소유자에게 admin 권한도 부여
      @hotel.hotel_accesses.create!(user: Current.user, role: :admin)
      redirect_to @hotel
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @hotel.update(hotel_params)
      redirect_to @hotel, notice: "호텔 정보가 수정되었습니다"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @hotel.destroy
    redirect_to hotels_path, notice: "호텔이 삭제되었습니다"
  end

  def select
    set_current_hotel
    redirect_to hotel_path(@hotel)
  end

  private

  def set_hotel
    @hotel = Hotel.find(params[:id])
    authorize_access!
  end

  def hotel_params
    params.require(:hotel).permit(:name, :address, :phone, :hotel_group_id)
  end

  def authorize_access!
    unless Current.user.can_access?(@hotel)
      redirect_to hotels_path, alert: "접근 권한이 없습니다"
    end
  end

  def authorize_owner!
    unless @hotel.owned_by?(Current.user) || Current.user.is_super_admin?
      redirect_to hotels_path, alert: "소유자만 가능합니다"
    end
  end

  def authorize_admin!
    role = Current.user.role_in(@hotel)
    unless [:owner, :admin].include?(role) || Current.user.is_super_admin?
      redirect_to hotels_path, alert: "관리자만 가능합니다"
    end
  end

  def set_current_hotel
    session[:current_hotel_id] = @hotel.id
    Current.hotel = @hotel
  end
end
```

### 6.2 Hotel::MembersController

```ruby
# app/controllers/hotel/members_controller.rb
class Hotel::MembersController < ApplicationController
  before_action :set_hotel
  before_action :authorize_admin!
  before_action :set_member, only: [:update, :destroy]

  def index
    @members = @hotel.hotel_accesses.includes(:user)
    @owner = @hotel.owner
  end

  def create
    user = User.find_or_initialize_by(email: member_params[:email])

    if user.new_record?
      user.name = member_params[:email].split("@").first
      user.save!
      MagicSigninMailer.signin_link(user).deliver_later
    end

    @access = @hotel.hotel_accesses.build(
      user: user,
      role: member_params[:role]
    )

    if @access.save
      redirect_to hotel_members_path(@hotel), notice: "멤버가 추가되었습니다"
    else
      @members = @hotel.hotel_accesses.includes(:user)
      render :index, status: :unprocessable_entity
    end
  end

  def update
    if @member.update(role: member_params[:role])
      redirect_to hotel_members_path(@hotel), notice: "역할이 변경되었습니다"
    else
      render :index, status: :unprocessable_entity
    end
  end

  def destroy
    @member.destroy
    redirect_to hotel_members_path(@hotel), notice: "멤버가 제거되었습니다"
  end

  private

  def set_hotel
    @hotel = Hotel.find(params[:hotel_id])
  end

  def set_member
    @member = @hotel.hotel_accesses.find(params[:id])
  end

  def member_params
    params.require(:member).permit(:email, :role)
  end

  def authorize_admin!
    role = Current.user.role_in(@hotel)
    unless [:owner, :admin].include?(role) || Current.user.is_super_admin?
      redirect_to hotels_path, alert: "관리자만 가능합니다"
    end
  end
end
```

### 6.3 Hotel::DelegationsController

```ruby
# app/controllers/hotel/delegations_controller.rb
class Hotel::DelegationsController < ApplicationController
  before_action :set_hotel
  before_action :authorize_owner!

  def create
    user = User.find_or_initialize_by(email: delegation_params[:email])

    if user.new_record?
      user.name = delegation_params[:email].split("@").first
      user.save!
    end

    @hotel.delegate_to(user, delegated_by: Current.user)
    # TODO: 위탁 알림 이메일 발송

    redirect_to hotel_members_path(@hotel), notice: "위탁이 완료되었습니다"
  rescue ActiveRecord::RecordInvalid
    redirect_to hotel_members_path(@hotel), alert: "이미 접근 권한이 있는 사용자입니다"
  end

  def destroy
    user = User.find(params[:id])
    @hotel.revoke_delegation(user)
    redirect_to hotel_members_path(@hotel), notice: "위탁이 취소되었습니다"
  end

  private

  def set_hotel
    @hotel = Hotel.find(params[:hotel_id])
  end

  def delegation_params
    params.require(:delegation).permit(:email)
  end

  def authorize_owner!
    unless @hotel.owned_by?(Current.user)
      redirect_to hotels_path, alert: "소유자만 가능합니다"
    end
  end
end
```

### 6.4 HotelGroupsController

```ruby
# app/controllers/hotel_groups_controller.rb
class HotelGroupsController < ApplicationController
  before_action :set_hotel_group, only: [:show, :edit, :update, :destroy]
  before_action :authorize_owner!, only: [:edit, :update, :destroy]

  def index
    @hotel_groups = Current.user.owned_hotel_groups
  end

  def show
    @hotels = @hotel_group.hotels
  end

  def new
    @hotel_group = HotelGroup.new
  end

  def create
    @hotel_group = Current.user.owned_hotel_groups.build(hotel_group_params)

    if @hotel_group.save
      redirect_to @hotel_group, notice: "호텔 그룹이 생성되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @hotel_group.update(hotel_group_params)
      redirect_to @hotel_group, notice: "그룹 정보가 수정되었습니다"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @hotel_group.destroy
    redirect_to hotel_groups_path, notice: "그룹이 삭제되었습니다"
  end

  private

  def set_hotel_group
    @hotel_group = HotelGroup.find(params[:id])
  end

  def hotel_group_params
    params.require(:hotel_group).permit(:name)
  end

  def authorize_owner!
    unless @hotel_group.owner == Current.user || Current.user.is_super_admin?
      redirect_to hotel_groups_path, alert: "소유자만 가능합니다"
    end
  end
end
```

### 6.5 ApplicationController 확장

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  include Authentication

  before_action :set_current_hotel

  private

  def set_current_hotel
    if session[:current_hotel_id]
      Current.hotel = Hotel.find_by(id: session[:current_hotel_id])
    end
  end
end
```

---

## 7. 라우팅

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Phase 1 라우팅 유지...

  # 호텔
  resources :hotels do
    post :select, on: :member

    # 멤버 관리
    resources :members, controller: "hotel/members", only: [:index, :create, :update, :destroy]

    # 위탁 관리
    resources :delegations, controller: "hotel/delegations", only: [:create, :destroy]
  end

  # 호텔 그룹
  resources :hotel_groups
end
```

---

## 8. 뷰 컴포넌트

### 8.1 호텔 목록 (hotels/index.html.erb)

**섹션**:
- 내 소유 호텔 목록
- 접근 가능한 호텔 목록 (초대/위탁받은)
- 호텔 생성 버튼

### 8.2 호텔 생성/수정 폼

**필드**:
- 호텔명 input (required)
- 주소 input
- 연락처 input
- 호텔 그룹 select (optional)

### 8.3 호텔 대시보드 (hotels/show.html.erb)

**정보**:
- 호텔 기본 정보
- 현재 사용자 역할 표시
- 소유자/위탁자 정보

**네비게이션** (역할에 따라):
- 객실 관리 (Phase 3)
- 예약 관리 (Phase 4)
- 청소 관리 (Phase 5)
- 멤버 관리 (admin)
- 호텔 설정 (admin)

### 8.4 멤버 관리 (hotel/members/index.html.erb)

**표시**:
- 소유자 (수정 불가)
- 위탁받은 관리자 (위탁 표시)
- 일반 멤버 목록

**기능**:
- 멤버 초대 폼
- 역할 변경
- 멤버 제거
- 위탁하기 (소유자만)
- 위탁 취소 (소유자만)

### 8.5 호텔 그룹 관리

- 그룹 목록
- 그룹 생성/수정 폼
- 그룹 상세 (소속 호텔 목록)

---

## 9. 테스트 시나리오

### 9.1 호텔 CRUD 테스트

```ruby
# test/controllers/hotels_controller_test.rb

test "owner can create hotel" do
  sign_in_as(users(:owner))

  assert_difference "Hotel.count", 1 do
    post hotels_path, params: {
      hotel: { name: "새 호텔", address: "서울" }
    }
  end

  hotel = Hotel.last
  assert_equal users(:owner), hotel.owner
  assert hotel.hotel_accesses.exists?(user: users(:owner), role: "admin")
end

test "owner can delete hotel" do
  sign_in_as(users(:owner))
  hotel = hotels(:owned_hotel)

  assert_difference "Hotel.count", -1 do
    delete hotel_path(hotel)
  end
end

test "admin cannot delete hotel" do
  sign_in_as(users(:admin))
  hotel = hotels(:owned_hotel)

  assert_no_difference "Hotel.count" do
    delete hotel_path(hotel)
  end
  assert_redirected_to hotels_path
end
```

### 9.2 역할 기반 접근 테스트

```ruby
test "staff cannot access member management" do
  sign_in_as(users(:staff))
  hotel = hotels(:test_hotel)

  get hotel_members_path(hotel)
  assert_redirected_to hotels_path
end

test "admin can access member management" do
  sign_in_as(users(:admin))
  hotel = hotels(:test_hotel)

  get hotel_members_path(hotel)
  assert_response :success
end
```

### 9.3 위탁 테스트

```ruby
test "owner can delegate hotel" do
  sign_in_as(users(:owner))
  hotel = hotels(:owned_hotel)

  assert_difference "HotelAccess.count", 1 do
    post hotel_delegations_path(hotel), params: {
      delegation: { email: "newmanager@example.com" }
    }
  end

  access = HotelAccess.last
  assert_equal "admin", access.role
  assert_equal users(:owner), access.delegated_by
end

test "owner can revoke delegation" do
  sign_in_as(users(:owner))
  hotel = hotels(:owned_hotel)
  delegated_user = users(:delegated_admin)

  assert_difference "HotelAccess.count", -1 do
    delete hotel_delegation_path(hotel, delegated_user)
  end
end

test "non-owner cannot delegate" do
  sign_in_as(users(:admin))
  hotel = hotels(:test_hotel)

  assert_no_difference "HotelAccess.count" do
    post hotel_delegations_path(hotel), params: {
      delegation: { email: "someone@example.com" }
    }
  end
  assert_redirected_to hotels_path
end
```

### 9.4 세션 만료 테스트

```ruby
test "admin session expires after 8 hours" do
  user = users(:admin)
  sign_in_as(user)

  travel 9.hours

  get hotels_path
  assert_redirected_to sign_in_path
end

test "staff session expires after 12 hours" do
  user = users(:staff)
  sign_in_as(user)

  travel 13.hours

  get hotels_path
  assert_redirected_to sign_in_path
end
```

---

## 10. 보안 고려사항

### 10.1 접근 제어
- 모든 호텔 관련 액션에서 접근 권한 확인
- 역할별 기능 제한 (owner > admin > manager > staff > guest)
- Super Admin은 모든 호텔 접근 가능

### 10.2 소유권 보호
- 호텔 삭제는 소유자만 가능
- 위탁/위탁 취소는 소유자만 가능
- 소유권 이전은 별도 프로세스 (Phase 2에서는 미구현)

### 10.3 위탁 보안
- 위탁 시 알림 이메일 발송
- 위탁받은 사람 명확히 표시
- 위탁 히스토리 추적 가능

### 10.4 역할 기반 세션
- 높은 권한일수록 짧은 세션
- 세션 만료 시 자동 로그아웃

---

## 11. 완료 조건 (Checklist)

### 데이터베이스
- [ ] hotel_groups 테이블 마이그레이션
- [ ] hotels 테이블 마이그레이션
- [ ] hotel_accesses 테이블 마이그레이션

### 모델
- [ ] HotelGroup 모델
- [ ] Hotel 모델
- [ ] HotelAccess 모델 (enum role)
- [ ] User 모델 확장 (session_duration, role_in, can_access?)
- [ ] Current 클래스 확장 (hotel, hotel_access, role)

### 컨트롤러
- [ ] HotelsController
- [ ] Hotel::MembersController
- [ ] Hotel::DelegationsController
- [ ] HotelGroupsController

### 뷰
- [ ] 호텔 목록
- [ ] 호텔 생성/수정 폼
- [ ] 호텔 대시보드
- [ ] 멤버 관리
- [ ] 호텔 그룹 관리

### 기능 검증
- [ ] 호텔 CRUD 동작 확인
- [ ] 호텔 그룹 CRUD 동작 확인
- [ ] 멤버 초대/역할 변경/제거 확인
- [ ] 위탁/위탁 취소 확인
- [ ] 역할별 접근 제어 확인
- [ ] 역할별 세션 만료 확인
- [ ] 모든 테스트 케이스 통과

---

## 12. 다음 Phase 연결

Phase 3 (Room)에서 사용할 연결 포인트:
- `Current.hotel` - 현재 선택된 호텔
- `Current.role` - 현재 사용자의 역할
- `Hotel#hotel_accesses` - 호텔 멤버 조회
