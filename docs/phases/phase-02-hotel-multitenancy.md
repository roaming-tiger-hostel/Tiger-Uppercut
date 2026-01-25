# Phase 2: Hotel & Multi-tenancy - 5 Steps

> 멀티테넌트 구조 구축: 호텔 생성, 팀 멤버 관리, 역할 기반 권한 시스템

## 개요

### 목표
- 호텔 CRUD 및 컨텍스트 전환
- 팀 멤버 관리 (초대, 역할 변경, 제거)
- 역할 기반 권한 시스템 (Owner, Admin, Staff)

### 역할별 권한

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

### 의존성
- Phase 1 (인증) - `users` 테이블 필요

### 예상 작업량
- 모델: 2개 (Hotel, HotelMember)
- 컨트롤러: 2개 (Hotels, HotelMembers)
- 뷰: 6개
- 마이그레이션: 2개

---

## Step 2.1: Database Schema
**Branch**: `feat/phase-2-step-1-db`

### 작업 내용
- [ ] hotels 테이블 마이그레이션 생성
- [ ] hotel_members 테이블 마이그레이션 생성
- [ ] 데이터베이스 마이그레이션 실행
- [ ] UUID 지원 활성화

### UUID 활성화 (SQLite용)

SQLite에서는 UUID를 문자열로 저장합니다. PostgreSQL로 전환 시 `pgcrypto` 확장을 사용합니다.

```ruby
# config/initializers/generators.rb
Rails.application.config.generators do |g|
  g.orm :active_record, primary_key_type: :uuid
end
```

### hotels 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_hotels.rb
class CreateHotels < ActiveRecord::Migration[8.0]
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

#### 필드 상세

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | uuid | PK | 호텔 고유 ID (UUID) |
| `name` | string(255) | NOT NULL | 호텔 표시 이름 |
| `slug` | string(100) | NOT NULL, UNIQUE | URL용 슬러그 |
| `timezone` | string(50) | NOT NULL, default: 'Asia/Seoul' | 타임존 |
| `currency` | string(3) | NOT NULL, default: 'KRW' | 통화 코드 |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

### hotel_members 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_hotel_members.rb
class CreateHotelMembers < ActiveRecord::Migration[8.0]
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

#### 필드 상세

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK, auto-increment | 멤버십 ID |
| `hotel_id` | uuid | FK(hotels), NOT NULL | 호텔 FK |
| `user_id` | bigint | FK(users), NOT NULL | 사용자 FK |
| `role` | integer(enum) | NOT NULL, default: 0 | 역할 (0=staff, 1=admin, 2=owner) |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

### 명령어

```bash
# 마이그레이션 생성
bin/rails generate migration CreateHotels name:string slug:string:uniq timezone:string currency:string

bin/rails generate migration CreateHotelMembers hotel:references user:references role:integer

# 마이그레이션 실행
bin/rails db:migrate
```

### 완료 기준

```bash
bin/rails db:migrate:status
# up 상태 확인

bin/rails dbconsole
sqlite> .schema hotels
sqlite> .schema hotel_members
```

### Commit Message
```
feat: add hotels and hotel_members tables for multitenancy
```

---

## Step 2.2: Models
**Branch**: `feat/phase-2-step-2-models`

### 작업 내용
- [ ] Hotel 모델 구현 (validation 포함)
- [ ] HotelMember 모델 구현 (enum, validation)
- [ ] User 모델 확장 (호텔 관계)
- [ ] 모델 테스트 작성

### Hotel 모델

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

### HotelMember 모델

```ruby
# app/models/hotel_member.rb
class HotelMember < ApplicationRecord
  belongs_to :hotel
  belongs_to :user

  enum :role, { staff: 0, admin: 1, owner: 2 }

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

### User 모델 확장

```ruby
# app/models/user.rb (추가)
class User < ApplicationRecord
  # ... 기존 코드 ...

  has_many :hotel_members, dependent: :destroy
  has_many :hotels, through: :hotel_members

  def role_at(hotel)
    hotel_members.find_by(hotel: hotel)&.role
  end

  def owner_of?(hotel)
    role_at(hotel) == 'owner'
  end

  def admin_of?(hotel)
    %w[owner admin].include?(role_at(hotel))
  end

  def member_of?(hotel)
    hotel_members.exists?(hotel: hotel)
  end
end
```

### 모델 테스트

```ruby
# test/models/hotel_test.rb
require "test_helper"

class HotelTest < ActiveSupport::TestCase
  test "valid hotel" do
    hotel = Hotel.new(name: "테스트 호텔", slug: "test-hotel", timezone: "Asia/Seoul", currency: "KRW")
    assert hotel.valid?
  end

  test "requires name" do
    hotel = Hotel.new(slug: "test", timezone: "Asia/Seoul", currency: "KRW")
    assert_not hotel.valid?
    assert_includes hotel.errors[:name], "can't be blank"
  end

  test "requires unique slug" do
    Hotel.create!(name: "호텔1", slug: "same-slug", timezone: "Asia/Seoul", currency: "KRW")
    hotel2 = Hotel.new(name: "호텔2", slug: "same-slug", timezone: "Asia/Seoul", currency: "KRW")
    assert_not hotel2.valid?
  end

  test "validates slug format" do
    hotel = Hotel.new(name: "테스트", slug: "Invalid Slug!", timezone: "Asia/Seoul", currency: "KRW")
    assert_not hotel.valid?
    assert_includes hotel.errors[:slug], "영문 소문자, 숫자, 하이픈만 사용 가능합니다"
  end

  test "validates timezone inclusion" do
    hotel = Hotel.new(name: "테스트", slug: "test", timezone: "Invalid/Zone", currency: "KRW")
    assert_not hotel.valid?
  end

  test "validates currency inclusion" do
    hotel = Hotel.new(name: "테스트", slug: "test", timezone: "Asia/Seoul", currency: "XXX")
    assert_not hotel.valid?
  end
end
```

```ruby
# test/models/hotel_member_test.rb
require "test_helper"

class HotelMemberTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "test@example.com", name: "테스트")
    @hotel = Hotel.create!(name: "테스트 호텔", slug: "test-hotel", timezone: "Asia/Seoul", currency: "KRW")
  end

  test "valid membership" do
    member = HotelMember.new(hotel: @hotel, user: @user, role: :staff)
    assert member.valid?
  end

  test "prevents duplicate membership" do
    HotelMember.create!(hotel: @hotel, user: @user, role: :staff)
    duplicate = HotelMember.new(hotel: @hotel, user: @user, role: :admin)
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:user_id], "이미 이 호텔의 멤버입니다"
  end

  test "prevents last owner role change" do
    member = HotelMember.create!(hotel: @hotel, user: @user, role: :owner)
    member.role = :admin
    assert_not member.valid?
    assert_includes member.errors[:role], "호텔에는 최소 1명의 Owner가 필요합니다"
  end

  test "allows role change when other owner exists" do
    owner1 = HotelMember.create!(hotel: @hotel, user: @user, role: :owner)
    user2 = User.create!(email: "owner2@example.com", name: "오너2")
    HotelMember.create!(hotel: @hotel, user: user2, role: :owner)

    owner1.role = :admin
    assert owner1.valid?
  end
end
```

### 완료 기준

```bash
bin/rails test test/models/hotel_test.rb test/models/hotel_member_test.rb
# 0 failures, 0 errors
```

### Commit Message
```
feat: add Hotel and HotelMember models with role-based access
```

---

## Step 2.3: Controllers
**Branch**: `feat/phase-2-step-3-controllers`

### 작업 내용
- [ ] HotelAuthorization concern 구현
- [ ] HotelsController 구현
- [ ] HotelMembersController 구현
- [ ] ApplicationController 확장
- [ ] 라우팅 설정

### HotelAuthorization Concern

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
    @current_membership ||= Current.user&.hotel_members&.find_by(hotel: current_hotel)
  end

  def set_current_hotel!
    return if skip_hotel_context?

    unless current_hotel
      redirect_to hotels_path, alert: "호텔을 선택해주세요"
    end
  end

  def skip_hotel_context?
    # 호텔 선택 화면, 로그인/로그아웃은 호텔 컨텍스트 불필요
    controller_name.in?(%w[hotels sessions registrations passwords])
  end

  def authorize_hotel_access!
    return if skip_hotel_context?
    return if Current.user&.is_super_admin?
    return if current_membership

    redirect_to hotels_path, alert: "접근 권한이 없습니다"
  end

  def require_role(*roles)
    return if Current.user&.is_super_admin?

    unless roles.map(&:to_s).include?(current_membership&.role)
      redirect_to hotels_path, alert: "이 작업을 수행할 권한이 없습니다"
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

### ApplicationController 확장

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  include Authentication
  include HotelAuthorization

  before_action :set_current_hotel!
  before_action :authorize_hotel_access!
end
```

### HotelsController

```ruby
# app/controllers/hotels_controller.rb
class HotelsController < ApplicationController
  allow_unauthenticated_access only: []
  before_action :set_hotel, only: [:edit, :update, :destroy, :select]
  before_action :authorize_hotel_modification!, only: [:edit, :update, :destroy]

  def index
    @hotels = if Current.user.is_super_admin?
                Hotel.all.order(:name)
              else
                Current.user.hotels.order(:name)
              end
  end

  def new
    @hotel = Hotel.new
  end

  def create
    @hotel = Hotel.new(hotel_params)

    if @hotel.save
      # 생성자를 Owner로 등록
      @hotel.hotel_members.create!(user: Current.user, role: :owner)
      redirect_to hotels_path, notice: "호텔이 생성되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def select
    membership = Current.user.hotel_members.find_by(hotel: @hotel)

    unless membership || Current.user.is_super_admin?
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

  def authorize_hotel_modification!
    return if Current.user.is_super_admin?

    membership = Current.user.hotel_members.find_by(hotel: @hotel)
    unless membership&.owner?
      redirect_to hotels_path, alert: "이 작업을 수행할 권한이 없습니다"
    end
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

### HotelMembersController

```ruby
# app/controllers/hotel_members_controller.rb
class HotelMembersController < ApplicationController
  before_action :set_hotel
  before_action :set_member, only: [:update, :destroy]
  before_action :require_owner_for_modifications, except: [:index]

  def index
    @members = @hotel.hotel_members.includes(:user).order(role: :desc, created_at: :asc)
    @new_member = HotelMember.new
  end

  def create
    email = params[:hotel_member][:email]&.strip&.downcase
    user = User.find_by(email: email)

    if user.nil?
      flash[:alert] = "해당 이메일(#{email})로 등록된 사용자가 없습니다. 먼저 회원가입이 필요합니다."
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
    if @member.owner? && @hotel.hotel_members.where(role: :owner).count == 1
      flash[:alert] = "마지막 Owner는 제거할 수 없습니다"
      return redirect_to hotel_members_path(@hotel)
    end

    user_name = @member.user.name
    @member.destroy
    redirect_to hotel_members_path(@hotel), notice: "#{user_name}님이 제거되었습니다"
  end

  private

  def set_hotel
    @hotel = Hotel.find(params[:hotel_id])
  end

  def set_member
    @member = @hotel.hotel_members.find(params[:id])
  end

  def require_owner_for_modifications
    return if Current.user.is_super_admin?

    membership = Current.user.hotel_members.find_by(hotel: @hotel)
    unless membership&.owner?
      redirect_to hotel_members_path(@hotel), alert: "이 작업을 수행할 권한이 없습니다"
    end
  end

  def member_params
    params.require(:hotel_member).permit(:role)
  end
end
```

### 임시 DashboardController

```ruby
# app/controllers/dashboard_controller.rb
class DashboardController < ApplicationController
  def index
    # Phase 10에서 구현
    # 임시로 빈 대시보드 표시
  end
end
```

### 라우팅 설정

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Phase 1 라우트 (회원가입, 로그인, 비밀번호)
  # ... 기존 라우트 유지 ...

  # Hotels
  resources :hotels do
    post :select, on: :member
    resources :members, controller: 'hotel_members', only: [:index, :create, :update, :destroy]
  end

  # Dashboard (Phase 10에서 구현, 임시 라우트)
  get 'dashboard', to: 'dashboard#index'

  # 인증 후 기본 경로를 hotels로 변경
  # root "sessions#new" -> 로그인 시 hotels_path로 리다이렉트
end
```

### 완료 기준

```bash
bin/rails routes | grep hotel
# 라우트 확인
```

### Commit Message
```
feat: add hotels and members controllers with authorization
```

---

## Step 2.4: Views
**Branch**: `feat/phase-2-step-4-views`

### 작업 내용
- [ ] 호텔 목록 (선택 화면) 뷰
- [ ] 호텔 생성 폼
- [ ] 호텔 설정 폼
- [ ] 팀 멤버 관리 뷰
- [ ] 임시 대시보드 뷰

### 호텔 목록 (hotels/index.html.erb)

```erb
<!-- app/views/hotels/index.html.erb -->
<div class="min-h-screen bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-4xl mx-auto">
    <div class="flex justify-between items-center mb-8">
      <h1 class="text-3xl font-bold text-gray-900">내 호텔</h1>
      <%= link_to "새 호텔 만들기", new_hotel_path,
          class: "px-4 py-2 bg-indigo-600 text-white rounded-md hover:bg-indigo-700" %>
    </div>

    <% if flash[:notice] %>
      <div class="mb-4 bg-green-50 border border-green-200 text-green-700 px-4 py-3 rounded">
        <%= flash[:notice] %>
      </div>
    <% end %>

    <% if flash[:alert] %>
      <div class="mb-4 bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
        <%= flash[:alert] %>
      </div>
    <% end %>

    <% if @hotels.empty? %>
      <div class="text-center py-12 bg-white rounded-lg shadow">
        <p class="text-gray-500 mb-4">아직 소속된 호텔이 없습니다.</p>
        <%= link_to "첫 호텔 만들기", new_hotel_path,
            class: "text-indigo-600 hover:text-indigo-500" %>
      </div>
    <% else %>
      <div class="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
        <% @hotels.each do |hotel| %>
          <div class="bg-white rounded-lg shadow p-6 hover:shadow-lg transition-shadow">
            <h3 class="text-xl font-semibold text-gray-900 mb-2">
              <%= hotel.name %>
            </h3>
            <p class="text-sm text-gray-500 mb-4">
              <%= hotel.slug %>
            </p>

            <% membership = hotel.hotel_members.find_by(user: Current.user) %>
            <% if membership %>
              <span class="inline-block px-2 py-1 text-xs font-medium rounded-full mb-4
                <%= case membership.role
                    when 'owner' then 'bg-purple-100 text-purple-800'
                    when 'admin' then 'bg-blue-100 text-blue-800'
                    else 'bg-gray-100 text-gray-800'
                    end %>">
                <%= membership.role.capitalize %>
              </span>
            <% elsif Current.user.is_super_admin? %>
              <span class="inline-block px-2 py-1 text-xs font-medium rounded-full mb-4 bg-red-100 text-red-800">
                Super Admin
              </span>
            <% end %>

            <div class="flex space-x-2">
              <%= button_to "선택", select_hotel_path(hotel), method: :post,
                  class: "flex-1 px-4 py-2 bg-indigo-600 text-white text-center rounded-md hover:bg-indigo-700" %>

              <% if membership&.owner? || Current.user.is_super_admin? %>
                <%= link_to "설정", edit_hotel_path(hotel),
                    class: "px-4 py-2 border border-gray-300 rounded-md hover:bg-gray-50" %>
              <% end %>
            </div>
          </div>
        <% end %>
      </div>
    <% end %>

    <div class="mt-8 text-center">
      <%= button_to "로그아웃", sign_out_path, method: :delete,
          class: "text-gray-500 hover:text-gray-700" %>
    </div>
  </div>
</div>
```

### 호텔 생성 폼 (hotels/new.html.erb)

```erb
<!-- app/views/hotels/new.html.erb -->
<div class="min-h-screen bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md mx-auto">
    <div class="mb-8">
      <%= link_to "← 돌아가기", hotels_path, class: "text-gray-500 hover:text-gray-700" %>
    </div>

    <h1 class="text-3xl font-bold text-gray-900 mb-8">새 호텔 만들기</h1>

    <%= form_with model: @hotel, url: hotels_path, class: "space-y-6" do |f| %>
      <% if @hotel.errors.any? %>
        <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
          <ul class="list-disc list-inside">
            <% @hotel.errors.full_messages.each do |message| %>
              <li><%= message %></li>
            <% end %>
          </ul>
        </div>
      <% end %>

      <div>
        <%= f.label :name, "호텔 이름", class: "block text-sm font-medium text-gray-700" %>
        <%= f.text_field :name, required: true, autofocus: true,
            class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
      </div>

      <div>
        <%= f.label :slug, "슬러그 (URL)", class: "block text-sm font-medium text-gray-700" %>
        <%= f.text_field :slug, required: true, pattern: "[a-z0-9\\-]+",
            placeholder: "my-hotel",
            class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        <p class="mt-1 text-sm text-gray-500">영문 소문자, 숫자, 하이픈만 사용 가능</p>
      </div>

      <div>
        <%= f.label :timezone, "타임존", class: "block text-sm font-medium text-gray-700" %>
        <%= f.select :timezone, Hotel::SUPPORTED_TIMEZONES,
            { selected: "Asia/Seoul" },
            class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
      </div>

      <div>
        <%= f.label :currency, "통화", class: "block text-sm font-medium text-gray-700" %>
        <%= f.select :currency, Hotel::SUPPORTED_CURRENCIES,
            { selected: "KRW" },
            class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
      </div>

      <div>
        <%= f.submit "호텔 생성",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>
    <% end %>
  </div>
</div>
```

### 호텔 설정 폼 (hotels/edit.html.erb)

```erb
<!-- app/views/hotels/edit.html.erb -->
<div class="min-h-screen bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-2xl mx-auto">
    <div class="mb-8">
      <%= link_to "← 호텔 목록", hotels_path, class: "text-gray-500 hover:text-gray-700" %>
    </div>

    <h1 class="text-3xl font-bold text-gray-900 mb-8">호텔 설정</h1>

    <% if flash[:notice] %>
      <div class="mb-4 bg-green-50 border border-green-200 text-green-700 px-4 py-3 rounded">
        <%= flash[:notice] %>
      </div>
    <% end %>

    <div class="bg-white rounded-lg shadow p-6 mb-6">
      <h2 class="text-lg font-medium text-gray-900 mb-4">기본 정보</h2>

      <%= form_with model: @hotel, url: hotel_path(@hotel), method: :patch, class: "space-y-4" do |f| %>
        <% if @hotel.errors.any? %>
          <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
            <ul class="list-disc list-inside">
              <% @hotel.errors.full_messages.each do |message| %>
                <li><%= message %></li>
              <% end %>
            </ul>
          </div>
        <% end %>

        <div>
          <%= f.label :name, "호텔 이름", class: "block text-sm font-medium text-gray-700" %>
          <%= f.text_field :name, required: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>

        <div>
          <label class="block text-sm font-medium text-gray-700">슬러그 (URL)</label>
          <p class="mt-1 text-sm text-gray-500"><%= @hotel.slug %> (변경 불가)</p>
        </div>

        <div>
          <%= f.label :timezone, "타임존", class: "block text-sm font-medium text-gray-700" %>
          <%= f.select :timezone, Hotel::SUPPORTED_TIMEZONES,
              {},
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>

        <div>
          <%= f.label :currency, "통화", class: "block text-sm font-medium text-gray-700" %>
          <%= f.select :currency, Hotel::SUPPORTED_CURRENCIES,
              {},
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>

        <div>
          <%= f.submit "저장",
              class: "px-4 py-2 bg-indigo-600 text-white rounded-md hover:bg-indigo-700 cursor-pointer" %>
        </div>
      <% end %>
    </div>

    <div class="bg-white rounded-lg shadow p-6 mb-6">
      <h2 class="text-lg font-medium text-gray-900 mb-4">팀 관리</h2>
      <%= link_to "멤버 관리 →", hotel_members_path(@hotel),
          class: "text-indigo-600 hover:text-indigo-500" %>
    </div>

    <div class="bg-red-50 rounded-lg shadow p-6">
      <h2 class="text-lg font-medium text-red-900 mb-4">위험 구역</h2>
      <p class="text-sm text-red-700 mb-4">
        호텔을 삭제하면 모든 객실, 예약, 팀 멤버 정보가 함께 삭제됩니다.
        이 작업은 되돌릴 수 없습니다.
      </p>
      <%= button_to "호텔 삭제", hotel_path(@hotel), method: :delete,
          data: { turbo_confirm: "정말로 이 호텔을 삭제하시겠습니까? 이 작업은 되돌릴 수 없습니다." },
          class: "px-4 py-2 bg-red-600 text-white rounded-md hover:bg-red-700" %>
    </div>
  </div>
</div>
```

### 팀 멤버 관리 (hotel_members/index.html.erb)

```erb
<!-- app/views/hotel_members/index.html.erb -->
<div class="min-h-screen bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-4xl mx-auto">
    <div class="mb-8">
      <%= link_to "← 호텔 설정", edit_hotel_path(@hotel), class: "text-gray-500 hover:text-gray-700" %>
    </div>

    <h1 class="text-3xl font-bold text-gray-900 mb-2"><%= @hotel.name %></h1>
    <h2 class="text-xl text-gray-600 mb-8">팀 멤버 관리</h2>

    <% if flash[:notice] %>
      <div class="mb-4 bg-green-50 border border-green-200 text-green-700 px-4 py-3 rounded">
        <%= flash[:notice] %>
      </div>
    <% end %>

    <% if flash[:alert] %>
      <div class="mb-4 bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
        <%= flash[:alert] %>
      </div>
    <% end %>

    <!-- 멤버 추가 폼 (Owner만) -->
    <% if Current.user.owner_of?(@hotel) || Current.user.is_super_admin? %>
      <div class="bg-white rounded-lg shadow p-6 mb-6">
        <h3 class="text-lg font-medium text-gray-900 mb-4">멤버 추가</h3>

        <%= form_with model: @new_member, url: hotel_members_path(@hotel), class: "flex space-x-4" do |f| %>
          <div class="flex-1">
            <%= f.email_field :email, placeholder: "이메일 주소", required: true,
                class: "w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
          </div>
          <div class="w-32">
            <%= f.select :role, [["Staff", "staff"], ["Admin", "admin"], ["Owner", "owner"]],
                { selected: "staff" },
                class: "w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
          </div>
          <div>
            <%= f.submit "추가",
                class: "px-4 py-2 bg-indigo-600 text-white rounded-md hover:bg-indigo-700 cursor-pointer" %>
          </div>
        <% end %>
      </div>
    <% end %>

    <!-- 멤버 목록 -->
    <div class="bg-white rounded-lg shadow overflow-hidden">
      <table class="min-w-full divide-y divide-gray-200">
        <thead class="bg-gray-50">
          <tr>
            <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">이름</th>
            <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">이메일</th>
            <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">역할</th>
            <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">추가일</th>
            <th class="px-6 py-3 text-right text-xs font-medium text-gray-500 uppercase tracking-wider">액션</th>
          </tr>
        </thead>
        <tbody class="bg-white divide-y divide-gray-200">
          <% @members.each do |member| %>
            <tr>
              <td class="px-6 py-4 whitespace-nowrap">
                <div class="text-sm font-medium text-gray-900"><%= member.user.name %></div>
              </td>
              <td class="px-6 py-4 whitespace-nowrap">
                <div class="text-sm text-gray-500"><%= member.user.email %></div>
              </td>
              <td class="px-6 py-4 whitespace-nowrap">
                <% if (Current.user.owner_of?(@hotel) || Current.user.is_super_admin?) && member.user != Current.user %>
                  <%= form_with model: member, url: hotel_member_path(@hotel, member), method: :patch, local: true do |f| %>
                    <%= f.select :role, [["Staff", "staff"], ["Admin", "admin"], ["Owner", "owner"]],
                        {},
                        class: "text-sm border-gray-300 rounded-md",
                        onchange: "this.form.submit()" %>
                  <% end %>
                <% else %>
                  <span class="inline-block px-2 py-1 text-xs font-medium rounded-full
                    <%= case member.role
                        when 'owner' then 'bg-purple-100 text-purple-800'
                        when 'admin' then 'bg-blue-100 text-blue-800'
                        else 'bg-gray-100 text-gray-800'
                        end %>">
                    <%= member.role.capitalize %>
                  </span>
                <% end %>
              </td>
              <td class="px-6 py-4 whitespace-nowrap text-sm text-gray-500">
                <%= member.created_at.strftime("%Y-%m-%d") %>
              </td>
              <td class="px-6 py-4 whitespace-nowrap text-right text-sm font-medium">
                <% if (Current.user.owner_of?(@hotel) || Current.user.is_super_admin?) && member.user != Current.user %>
                  <%= button_to "제거", hotel_member_path(@hotel, member), method: :delete,
                      data: { turbo_confirm: "#{member.user.name}님을 제거하시겠습니까?" },
                      class: "text-red-600 hover:text-red-900" %>
                <% end %>
              </td>
            </tr>
          <% end %>
        </tbody>
      </table>
    </div>
  </div>
</div>
```

### 임시 대시보드 (dashboard/index.html.erb)

```erb
<!-- app/views/dashboard/index.html.erb -->
<div class="min-h-screen bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-4xl mx-auto">
    <div class="flex justify-between items-center mb-8">
      <div>
        <h1 class="text-3xl font-bold text-gray-900"><%= current_hotel.name %></h1>
        <p class="text-gray-500">대시보드</p>
      </div>
      <div class="flex space-x-4">
        <%= link_to "호텔 변경", hotels_path, class: "text-indigo-600 hover:text-indigo-500" %>
        <%= button_to "로그아웃", sign_out_path, method: :delete,
            class: "text-gray-500 hover:text-gray-700" %>
      </div>
    </div>

    <div class="bg-white rounded-lg shadow p-12 text-center">
      <p class="text-gray-500 text-lg">
        대시보드는 Phase 10에서 구현됩니다.
      </p>
      <p class="text-gray-400 mt-2">
        현재 호텔: <%= current_hotel.name %> (<%= current_membership&.role || 'Super Admin' %>)
      </p>
    </div>
  </div>
</div>
```

### 완료 기준

```bash
bin/rails server
# 각 페이지 접속 확인:
# - /hotels (호텔 목록)
# - /hotels/new (호텔 생성)
# - /hotels/:id/edit (호텔 설정)
# - /hotels/:id/members (멤버 관리)
# - /dashboard (대시보드)
```

### Commit Message
```
feat: add hotel and member management views
```

---

## Step 2.5: Authorization & Tests
**Branch**: `feat/phase-2-step-5-auth`

### 작업 내용
- [ ] 컨트롤러 테스트 작성
- [ ] 통합 테스트 작성
- [ ] 권한 테스트 작성
- [ ] 전체 테스트 실행

### 컨트롤러 테스트

```ruby
# test/controllers/hotels_controller_test.rb
require "test_helper"

class HotelsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "test@example.com", name: "테스트")
  end

  test "creates hotel and assigns creator as owner" do
    sign_in_as(@user)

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
    member = hotel.hotel_members.find_by(user: @user)
    assert_equal "owner", member.role
    assert_redirected_to hotels_path
  end

  test "rejects duplicate slug" do
    sign_in_as(@user)
    Hotel.create!(name: "기존 호텔", slug: "existing-slug", timezone: "Asia/Seoul", currency: "KRW")

    assert_no_difference "Hotel.count" do
      post hotels_path, params: {
        hotel: { name: "새 호텔", slug: "existing-slug", timezone: "Asia/Seoul", currency: "KRW" }
      }
    end
    assert_response :unprocessable_entity
  end

  test "rejects invalid slug format" do
    sign_in_as(@user)

    assert_no_difference "Hotel.count" do
      post hotels_path, params: {
        hotel: { name: "새 호텔", slug: "Invalid Slug!", timezone: "Asia/Seoul", currency: "KRW" }
      }
    end
    assert_response :unprocessable_entity
  end

  test "select hotel sets session" do
    sign_in_as(@user)
    hotel = create_hotel_with_member(@user, :staff)

    post select_hotel_path(hotel)

    assert_equal hotel.id, session[:current_hotel_id]
    assert_redirected_to dashboard_path
  end

  test "cannot select hotel without membership" do
    sign_in_as(@user)
    other_hotel = Hotel.create!(name: "다른 호텔", slug: "other", timezone: "Asia/Seoul", currency: "KRW")

    post select_hotel_path(other_hotel)

    assert_nil session[:current_hotel_id]
    assert_redirected_to hotels_path
  end

  test "super admin can select any hotel" do
    @user.update!(is_super_admin: true)
    sign_in_as(@user)
    any_hotel = Hotel.create!(name: "아무 호텔", slug: "any-hotel", timezone: "Asia/Seoul", currency: "KRW")

    post select_hotel_path(any_hotel)

    assert_equal any_hotel.id, session[:current_hotel_id]
  end

  test "only owner can delete hotel" do
    sign_in_as(@user)
    hotel = create_hotel_with_member(@user, :admin)
    select_hotel(hotel)

    delete hotel_path(hotel)

    assert_redirected_to hotels_path
    assert Hotel.exists?(hotel.id)
  end

  test "owner can delete hotel" do
    sign_in_as(@user)
    hotel = create_hotel_with_member(@user, :owner)
    select_hotel(hotel)

    assert_difference "Hotel.count", -1 do
      delete hotel_path(hotel)
    end
  end

  private

  def sign_in_as(user)
    token = user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)
  end

  def create_hotel_with_member(user, role)
    hotel = Hotel.create!(name: "테스트 호텔", slug: "test-#{SecureRandom.hex(4)}", timezone: "Asia/Seoul", currency: "KRW")
    hotel.hotel_members.create!(user: user, role: role)
    hotel
  end

  def select_hotel(hotel)
    session[:current_hotel_id] = hotel.id
  end
end
```

```ruby
# test/controllers/hotel_members_controller_test.rb
require "test_helper"

class HotelMembersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = User.create!(email: "owner@example.com", name: "오너")
    @staff = User.create!(email: "staff@example.com", name: "스태프")
    @hotel = Hotel.create!(name: "테스트 호텔", slug: "test-hotel", timezone: "Asia/Seoul", currency: "KRW")
    @owner_membership = @hotel.hotel_members.create!(user: @owner, role: :owner)
    @staff_membership = @hotel.hotel_members.create!(user: @staff, role: :staff)
  end

  test "owner can add member" do
    sign_in_as(@owner)
    select_hotel(@hotel)
    new_user = User.create!(email: "new@example.com", name: "신규")

    assert_difference "HotelMember.count", 1 do
      post hotel_members_path(@hotel), params: {
        hotel_member: { email: "new@example.com", role: "staff" }
      }
    end
  end

  test "staff cannot add member" do
    sign_in_as(@staff)
    select_hotel(@hotel)

    assert_no_difference "HotelMember.count" do
      post hotel_members_path(@hotel), params: {
        hotel_member: { email: "new@example.com", role: "staff" }
      }
    end
    assert_redirected_to hotel_members_path(@hotel)
  end

  test "cannot add non-existent user" do
    sign_in_as(@owner)
    select_hotel(@hotel)

    assert_no_difference "HotelMember.count" do
      post hotel_members_path(@hotel), params: {
        hotel_member: { email: "nonexistent@example.com", role: "staff" }
      }
    end
    assert_match "등록된 사용자가 없습니다", flash[:alert]
  end

  test "cannot remove last owner" do
    sign_in_as(@owner)
    select_hotel(@hotel)

    delete hotel_member_path(@hotel, @owner_membership)

    assert @owner_membership.reload.persisted?
    assert_match "마지막 Owner는 제거할 수 없습니다", flash[:alert]
  end

  test "owner can change role" do
    sign_in_as(@owner)
    select_hotel(@hotel)

    patch hotel_member_path(@hotel, @staff_membership), params: {
      hotel_member: { role: "admin" }
    }

    assert_equal "admin", @staff_membership.reload.role
  end

  private

  def sign_in_as(user)
    token = user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)
  end

  def select_hotel(hotel)
    post select_hotel_path(hotel)
  end
end
```

### 통합 테스트

```ruby
# test/integration/hotel_flow_test.rb
require "test_helper"

class HotelFlowTest < ActionDispatch::IntegrationTest
  test "complete hotel creation and team management flow" do
    # 1. 사용자 생성 및 로그인
    user = User.create!(email: "owner@example.com", name: "오너")
    sign_in_as(user)

    # 2. 호텔 생성
    post hotels_path, params: {
      hotel: {
        name: "테스트 호스텔",
        slug: "test-hostel",
        timezone: "Asia/Seoul",
        currency: "KRW"
      }
    }
    assert_redirected_to hotels_path

    hotel = Hotel.last
    assert_equal "테스트 호스텔", hotel.name
    assert user.owner_of?(hotel)

    # 3. 호텔 선택
    post select_hotel_path(hotel)
    assert_redirected_to dashboard_path
    assert_equal hotel.id, session[:current_hotel_id]

    # 4. 팀 멤버 추가
    staff_user = User.create!(email: "staff@example.com", name: "스태프")
    post hotel_members_path(hotel), params: {
      hotel_member: { email: "staff@example.com", role: "staff" }
    }
    assert_redirected_to hotel_members_path(hotel)
    assert staff_user.member_of?(hotel)

    # 5. 역할 변경
    member = hotel.hotel_members.find_by(user: staff_user)
    patch hotel_member_path(hotel, member), params: {
      hotel_member: { role: "admin" }
    }
    assert_equal "admin", member.reload.role

    # 6. 멤버 제거
    delete hotel_member_path(hotel, member)
    assert_not staff_user.member_of?(hotel)
  end

  test "authorization prevents unauthorized access" do
    owner = User.create!(email: "owner@example.com", name: "오너")
    other_user = User.create!(email: "other@example.com", name: "다른사람")

    hotel = Hotel.create!(name: "비밀 호텔", slug: "secret", timezone: "Asia/Seoul", currency: "KRW")
    hotel.hotel_members.create!(user: owner, role: :owner)

    # 다른 사용자가 호텔 선택 시도
    sign_in_as(other_user)
    post select_hotel_path(hotel)
    assert_redirected_to hotels_path
    assert_match "접근 권한이 없습니다", flash[:alert]
  end

  private

  def sign_in_as(user)
    token = user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)
  end
end
```

### 테스트 헬퍼

```ruby
# test/test_helper.rb (추가)
class ActiveSupport::TestCase
  # ...

  def sign_in_as(user)
    token = user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)
  end

  def create_hotel_with_member(user, role = :owner)
    hotel = Hotel.create!(
      name: "테스트 호텔",
      slug: "test-#{SecureRandom.hex(4)}",
      timezone: "Asia/Seoul",
      currency: "KRW"
    )
    hotel.hotel_members.create!(user: user, role: role)
    hotel
  end
end
```

### 전체 테스트 실행

```bash
bin/rails test

# 예상 결과:
# Running X tests in X threads
# 0 failures, 0 errors
```

### 완료 기준

```bash
# 전체 테스트 통과
bin/rails test

# 서버 실행하여 플로우 테스트
bin/rails server
# 1. 로그인
# 2. 호텔 생성
# 3. 호텔 선택
# 4. 멤버 추가/수정/삭제
# 5. 권한 별 접근 테스트
```

### Commit Message
```
feat: complete Phase 2 with authorization tests
```

---

## Phase 2 완료 체크리스트

### 데이터베이스
- [ ] hotels 테이블 마이그레이션 생성 및 적용
- [ ] hotel_members 테이블 마이그레이션 생성 및 적용

### 모델
- [ ] Hotel 모델 구현 (validation 포함)
- [ ] HotelMember 모델 구현 (enum, validation 포함)
- [ ] User 모델 확장 (호텔 관계)

### 컨트롤러
- [ ] HotelAuthorization concern 구현
- [ ] HotelsController 구현
- [ ] HotelMembersController 구현
- [ ] DashboardController (임시)

### 뷰
- [ ] 호텔 선택 화면 구현
- [ ] 호텔 생성/수정 폼 구현
- [ ] 팀 멤버 관리 UI 구현
- [ ] 임시 대시보드

### 기능 검증
- [ ] 호텔 생성 → 생성자 Owner 등록 확인
- [ ] 호텔 선택 → session 저장 확인
- [ ] 미소속 호텔 접근 차단 확인
- [ ] Owner만 멤버 관리 가능 확인
- [ ] 마지막 Owner 보호 확인
- [ ] Super Admin 전체 접근 확인
- [ ] 모든 테스트 케이스 통과

---

## 에러 처리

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

## 다음 Phase 연결

Phase 2 완료 후:
- Phase 3에서 `rooms` 테이블이 `hotels.id`를 FK로 참조
- `current_hotel`, `current_membership` 헬퍼가 전체 시스템에서 사용됨
- 모든 데이터 쿼리에 `hotel_id` 스코핑 적용
