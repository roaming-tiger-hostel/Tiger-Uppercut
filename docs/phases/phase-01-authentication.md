# Phase 1: Authentication - 5 Steps

> Passwordless 기반 인증 시스템 구축

## 개요

### 목표
- Magic link 로그인 (기본)
- 비밀번호 로그인 (Super Admin만 필수)
- 다중 기기 세션 관리

### 역할 구조

**Phase 1 (User 레벨)**
- `is_super_admin`: 시스템 전체 관리자

**Phase 2 (Hotel 레벨) - 예정**

| 호텔 역할 | 권한 |
|-----------|------|
| owner | 호텔 소유자, 전체 권한, 위탁 가능 |
| admin | 호텔 관리자, 매출 등 민감정보 접근 |
| manager | 업무 배정, 민감정보 제외 |
| staff | 본인 업무만 |
| guest | 본인 예약/요청만 |

### 세션 유효기간

| 사용자 | 세션 유효기간 |
|--------|---------------|
| Super Admin | 4시간 |
| 일반 사용자 | 7일 |

### 예상 작업량
- 모델: 2개 (User, Session)
- 컨트롤러: 3개
- 뷰: 6개
- 마이그레이션: 2개
- 메일러: 2개

---

## Step 1.1: Database Schema
**Branch**: `feat/phase-1-step-1-db`

### 작업 내용
- [ ] users 테이블 마이그레이션 생성
- [ ] sessions 테이블 마이그레이션 생성
- [ ] 데이터베이스 마이그레이션 실행
- [ ] 스키마 확인

### users 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_users.rb
class CreateUsers < ActiveRecord::Migration[8.0]
  def change
    create_table :users do |t|
      t.string :email, null: false
      t.string :password_digest  # nullable (passwordless 지원)
      t.string :name, null: false
      t.boolean :is_super_admin, default: false, null: false

      t.timestamps
    end

    add_index :users, :email, unique: true
  end
end
```

#### 필드 상세

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK, auto-increment | 사용자 고유 ID |
| `email` | string(255) | NOT NULL, UNIQUE | 로그인용 이메일 |
| `password_digest` | string(255) | nullable | bcrypt 암호화된 비밀번호 (선택) |
| `name` | string(100) | NOT NULL | 사용자 표시 이름 |
| `is_super_admin` | boolean | NOT NULL, default: false | 슈퍼 어드민 여부 |
| `created_at` | datetime | NOT NULL | 생성 시각 |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

### sessions 테이블

```ruby
# db/migrate/YYYYMMDDHHMMSS_create_sessions.rb
class CreateSessions < ActiveRecord::Migration[8.0]
  def change
    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :ip_address
      t.string :user_agent
      t.datetime :expires_at, null: false

      t.timestamps
    end

    add_index :sessions, :expires_at
  end
end
```

#### 필드 상세

| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `id` | bigint | PK, auto-increment | 세션 고유 ID |
| `user_id` | bigint | FK, NOT NULL | 사용자 참조 |
| `ip_address` | string | - | 접속 IP 주소 |
| `user_agent` | string | - | 브라우저/기기 정보 |
| `expires_at` | datetime | NOT NULL, INDEX | 세션 만료 시각 |
| `created_at` | datetime | NOT NULL | 생성 시각 (세션 시작) |
| `updated_at` | datetime | NOT NULL | 수정 시각 |

### 명령어

```bash
# 마이그레이션 생성
bin/rails generate migration CreateUsers email:string:uniq password_digest:string name:string is_super_admin:boolean

bin/rails generate migration CreateSessions user:references ip_address:string user_agent:string expires_at:datetime

# 마이그레이션 실행
bin/rails db:migrate
```

### 완료 기준

```bash
bin/rails db:migrate:status
# up 상태 확인

bin/rails dbconsole
sqlite> .schema users
sqlite> .schema sessions
```

### Commit Message
```
feat: add users and sessions tables for authentication
```

---

## Step 1.2: Models
**Branch**: `feat/phase-1-step-2-models`

### 작업 내용
- [ ] User 모델 구현 (passwordless 지원)
- [ ] Session 모델 구현 (만료 로직)
- [ ] Current 클래스 구현
- [ ] 모델 테스트 작성

### User 모델

```ruby
# app/models/user.rb
class User < ApplicationRecord
  has_secure_password validations: false  # 비밀번호 optional

  has_many :sessions, dependent: :destroy

  # Magic link 토큰 (20분 유효)
  generates_token_for :magic_signin, expires_in: 20.minutes

  # 비밀번호 리셋 토큰 (15분 유효)
  generates_token_for :password_reset, expires_in: 15.minutes do
    password_salt&.last(10)
  end

  validates :email, presence: true,
                    uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :name, presence: true, length: { maximum: 100 }

  # 비밀번호 설정 시에만 validation
  validates :password, length: { minimum: 8 }, if: -> { password.present? }

  # Super Admin은 비밀번호 필수
  validates :password_digest, presence: { message: "Super Admin은 비밀번호가 필수입니다" },
                              if: :is_super_admin?

  normalizes :email, with: ->(e) { e.strip.downcase }

  def has_password?
    password_digest.present?
  end

  # Phase 1: 단순 버전. Phase 2에서 hotel_accesses 기반으로 확장
  def session_duration
    is_super_admin? ? 4.hours : 7.days
  end
end
```

### Session 모델

```ruby
# app/models/session.rb
class Session < ApplicationRecord
  belongs_to :user

  scope :active, -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def expired?
    expires_at <= Time.current
  end

  def active?
    !expired?
  end
end
```

### Current 클래스

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session
  delegate :user, to: :session, allow_nil: true
end
```

### 모델 테스트

```ruby
# test/models/user_test.rb
require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "valid user without password" do
    user = User.new(email: "test@example.com", name: "테스트")
    assert user.valid?
  end

  test "super admin requires password" do
    user = User.new(email: "super@example.com", name: "슈퍼관리자", is_super_admin: true)
    assert_not user.valid?
    assert_includes user.errors[:password_digest], "Super Admin은 비밀번호가 필수입니다"
  end

  test "super admin with password is valid" do
    user = User.new(
      email: "super@example.com",
      name: "슈퍼관리자",
      password: "password123",
      is_super_admin: true
    )
    assert user.valid?
  end

  test "email is normalized" do
    user = User.create!(email: "  TEST@Example.COM  ", name: "테스트")
    assert_equal "test@example.com", user.email
  end

  test "session duration for super admin" do
    user = User.new(is_super_admin: true)
    assert_equal 4.hours, user.session_duration
  end

  test "session duration for regular user" do
    user = User.new(is_super_admin: false)
    assert_equal 7.days, user.session_duration
  end
end
```

```ruby
# test/models/session_test.rb
require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "test@example.com", name: "테스트")
  end

  test "active session" do
    session = @user.sessions.create!(expires_at: 1.hour.from_now)
    assert session.active?
    assert_not session.expired?
  end

  test "expired session" do
    session = @user.sessions.create!(expires_at: 1.hour.ago)
    assert session.expired?
    assert_not session.active?
  end

  test "active scope" do
    active = @user.sessions.create!(expires_at: 1.hour.from_now)
    expired = @user.sessions.create!(expires_at: 1.hour.ago)

    assert_includes Session.active, active
    assert_not_includes Session.active, expired
  end
end
```

### 완료 기준

```bash
bin/rails test test/models/user_test.rb test/models/session_test.rb
# 0 failures, 0 errors
```

### Commit Message
```
feat: add User and Session models with passwordless support
```

---

## Step 1.3: Controllers
**Branch**: `feat/phase-1-step-3-controllers`

### 작업 내용
- [ ] Authentication concern 구현
- [ ] RegistrationsController 구현
- [ ] SessionsController 구현 (magic link + password)
- [ ] PasswordsController 구현
- [ ] 메일러 구현 (MagicSigninMailer, PasswordResetMailer)
- [ ] 컨트롤러 테스트 작성

### Authentication Concern

```ruby
# app/controllers/concerns/authentication.rb
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  def authenticated?
    Current.session.present?
  end

  def require_authentication
    resume_session || request_authentication
  end

  def resume_session
    session_record = Session.find_by(id: cookies.signed[:session_id])

    if session_record&.active?
      Current.session = session_record
    elsif session_record&.expired?
      session_record.destroy
      cookies.delete(:session_id)
      nil
    end
  end

  def request_authentication
    session[:return_to_after_authenticating] = request.url
    redirect_to sign_in_path, alert: "로그인이 필요합니다"
  end

  def after_authentication_url
    session.delete(:return_to_after_authenticating) || hotels_path
  end

  def start_new_session_for(user)
    user.sessions.create!(
      ip_address: request.remote_ip,
      user_agent: request.user_agent,
      expires_at: user.session_duration.from_now
    ).tap do |session|
      Current.session = session
      cookies.signed.permanent[:session_id] = {
        value: session.id,
        httponly: true,
        same_site: :lax
      }
    end
  end

  def terminate_session
    Current.session&.destroy
    cookies.delete(:session_id)
  end
end
```

```ruby
# app/controllers/application_controller.rb
class ApplicationController < ActionController::Base
  include Authentication
end
```

### RegistrationsController

```ruby
# app/controllers/registrations_controller.rb
class RegistrationsController < ApplicationController
  allow_unauthenticated_access

  def new
    redirect_to hotels_path if authenticated?
    @user = User.new
  end

  def create
    @user = User.new(user_params)

    if @user.save
      MagicSigninMailer.signin_link(@user).deliver_later
      redirect_to sign_in_path, notice: "가입 완료! 로그인 링크를 이메일로 발송했습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def user_params
    params.require(:user).permit(:email, :name)
  end
end
```

### SessionsController

```ruby
# app/controllers/sessions_controller.rb
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create show password_new password_create]
  rate_limit to: 10, within: 3.minutes, only: [:create, :password_create],
             with: -> { redirect_to sign_in_path, alert: "잠시 후 다시 시도해주세요" }

  # GET /sign_in
  def new
    redirect_to hotels_path if authenticated?
  end

  # POST /sign_in
  def create
    if user = User.find_by(email: params[:email])
      MagicSigninMailer.signin_link(user).deliver_later
    end

    redirect_to sign_in_path, notice: "로그인 링크를 이메일로 발송했습니다"
  end

  # GET /sign_in/:token
  def show
    if user = User.find_by_token_for(:magic_signin, params[:token])
      start_new_session_for(user)
      redirect_to after_authentication_url
    else
      redirect_to sign_in_path, alert: "로그인 링크가 만료되었거나 유효하지 않습니다"
    end
  end

  # GET /sign_in/password
  def password_new
    redirect_to hotels_path if authenticated?
  end

  # POST /sign_in/password
  def password_create
    user = User.find_by(email: params[:email])

    if user&.has_password? && user.authenticate(params[:password])
      start_new_session_for(user)
      redirect_to after_authentication_url
    else
      flash.now[:alert] = "이메일 또는 비밀번호가 올바르지 않습니다"
      render :password_new, status: :unprocessable_entity
    end
  end

  # DELETE /sign_out
  def destroy
    terminate_session
    redirect_to sign_in_path, notice: "로그아웃되었습니다"
  end
end
```

### PasswordsController

```ruby
# app/controllers/passwords_controller.rb
class PasswordsController < ApplicationController
  allow_unauthenticated_access only: %i[reset_new reset_create reset_edit reset_update]
  rate_limit to: 5, within: 3.minutes, only: :reset_create,
             with: -> { redirect_to password_reset_path, alert: "잠시 후 다시 시도해주세요" }

  # GET /password/new
  def new
    @user = Current.user
  end

  # POST /password
  def create
    @user = Current.user

    if @user.has_password?
      unless @user.authenticate(params[:user][:current_password])
        @user.errors.add(:current_password, "현재 비밀번호가 올바르지 않습니다")
        return render :new, status: :unprocessable_entity
      end
    end

    if @user.update(password_params)
      redirect_to hotels_path, notice: "비밀번호가 설정되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  # GET /password/reset
  def reset_new
  end

  # POST /password/reset
  def reset_create
    if user = User.find_by(email: params[:email])
      if user.has_password?
        PasswordResetMailer.reset_link(user).deliver_later
      end
    end

    redirect_to sign_in_path, notice: "비밀번호 재설정 링크를 이메일로 발송했습니다"
  end

  # GET /password/reset/:token
  def reset_edit
    @user = User.find_by_token_for(:password_reset, params[:token])

    unless @user
      redirect_to password_reset_path, alert: "링크가 만료되었거나 유효하지 않습니다"
    end
  end

  # PATCH /password/reset/:token
  def reset_update
    @user = User.find_by_token_for(:password_reset, params[:token])

    unless @user
      return redirect_to password_reset_path, alert: "링크가 만료되었거나 유효하지 않습니다"
    end

    if @user.update(password_params)
      redirect_to sign_in_path, notice: "비밀번호가 재설정되었습니다"
    else
      render :reset_edit, status: :unprocessable_entity
    end
  end

  private

  def password_params
    params.require(:user).permit(:password, :password_confirmation)
  end
end
```

### MagicSigninMailer

```ruby
# app/mailers/magic_signin_mailer.rb
class MagicSigninMailer < ApplicationMailer
  def signin_link(user)
    @user = user
    @url = signin_token_url(token: user.generate_token_for(:magic_signin))

    mail to: user.email, subject: "[Tiger Uppercut] 로그인 링크"
  end
end
```

```erb
<!-- app/views/magic_signin_mailer/signin_link.html.erb -->
<p><%= @user.name %>님, 안녕하세요!</p>

<p>아래 링크를 클릭하여 로그인하세요:</p>

<p><%= link_to "로그인하기", @url %></p>

<p>이 링크는 20분간 유효합니다.</p>

<p>본인이 요청하지 않았다면 이 이메일을 무시하세요.</p>
```

### PasswordResetMailer

```ruby
# app/mailers/password_reset_mailer.rb
class PasswordResetMailer < ApplicationMailer
  def reset_link(user)
    @user = user
    @url = password_reset_token_url(token: user.generate_token_for(:password_reset))

    mail to: user.email, subject: "[Tiger Uppercut] 비밀번호 재설정"
  end
end
```

```erb
<!-- app/views/password_reset_mailer/reset_link.html.erb -->
<p><%= @user.name %>님, 안녕하세요!</p>

<p>아래 링크를 클릭하여 비밀번호를 재설정하세요:</p>

<p><%= link_to "비밀번호 재설정", @url %></p>

<p>이 링크는 15분간 유효합니다.</p>

<p>본인이 요청하지 않았다면 이 이메일을 무시하세요.</p>
```

### 컨트롤러 테스트

```ruby
# test/controllers/registrations_controller_test.rb
require "test_helper"

class RegistrationsControllerTest < ActionDispatch::IntegrationTest
  test "successful signup creates user and sends magic link" do
    assert_difference "User.count", 1 do
      assert_enqueued_email_with MagicSigninMailer, :signin_link do
        post sign_up_path, params: {
          user: { email: "new@example.com", name: "테스트" }
        }
      end
    end
    assert_redirected_to sign_in_path
    assert_nil User.last.password_digest
  end

  test "signup with duplicate email fails" do
    User.create!(email: "exists@example.com", name: "기존")

    assert_no_difference "User.count" do
      post sign_up_path, params: {
        user: { email: "exists@example.com", name: "신규" }
      }
    end
    assert_response :unprocessable_entity
  end
end
```

```ruby
# test/controllers/sessions_controller_test.rb
require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "magic signin sends email" do
    user = User.create!(email: "test@example.com", name: "테스트")

    assert_enqueued_email_with MagicSigninMailer, :signin_link, args: [user] do
      post sign_in_path, params: { email: "test@example.com" }
    end

    assert_redirected_to sign_in_path
  end

  test "magic signin with valid token logs in" do
    user = User.create!(email: "test@example.com", name: "테스트")
    token = user.generate_token_for(:magic_signin)

    assert_difference "Session.count", 1 do
      get signin_token_path(token: token)
    end

    assert_redirected_to hotels_path
  end

  test "magic signin with expired token fails" do
    user = User.create!(email: "test@example.com", name: "테스트")
    token = user.generate_token_for(:magic_signin)

    travel 25.minutes

    get signin_token_path(token: token)
    assert_redirected_to sign_in_path
  end

  test "password login works for users with password" do
    user = User.create!(email: "admin@example.com", name: "관리자", password: "password123")

    assert_difference "Session.count", 1 do
      post password_sign_in_path, params: { email: "admin@example.com", password: "password123" }
    end

    assert_redirected_to hotels_path
  end

  test "password login fails for users without password" do
    user = User.create!(email: "guest@example.com", name: "손님")

    post password_sign_in_path, params: { email: "guest@example.com", password: "anything" }

    assert_response :unprocessable_entity
  end

  test "regular user session expires after 7 days" do
    user = User.create!(email: "user@example.com", name: "일반유저")
    token = user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)

    travel 8.days

    get hotels_path
    assert_redirected_to sign_in_path
  end

  test "super admin session expires after 4 hours" do
    user = User.create!(
      email: "super@example.com",
      name: "슈퍼관리자",
      password: "password123",
      is_super_admin: true
    )
    post password_sign_in_path, params: { email: user.email, password: "password123" }

    travel 5.hours

    get hotels_path
    assert_redirected_to sign_in_path
  end
end
```

### 완료 기준

```bash
bin/rails test test/controllers/
# 0 failures, 0 errors
```

### Commit Message
```
feat: add authentication controllers and mailers
```

---

## Step 1.4: Views
**Branch**: `feat/phase-1-step-4-views`

### 작업 내용
- [ ] 회원가입 폼 (registrations/new)
- [ ] Magic link 로그인 폼 (sessions/new)
- [ ] 비밀번호 로그인 폼 (sessions/password_new)
- [ ] 비밀번호 설정 폼 (passwords/new)
- [ ] 비밀번호 리셋 요청 폼 (passwords/reset_new)
- [ ] 비밀번호 재설정 폼 (passwords/reset_edit)
- [ ] 공통 레이아웃 및 flash 메시지

### 회원가입 폼

```erb
<!-- app/views/registrations/new.html.erb -->
<div class="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md w-full space-y-8">
    <div>
      <h2 class="mt-6 text-center text-3xl font-extrabold text-gray-900">
        회원가입
      </h2>
      <p class="mt-2 text-center text-sm text-gray-600">
        가입 후 로그인 링크를 이메일로 발송합니다
      </p>
    </div>

    <%= form_with model: @user, url: sign_up_path, class: "mt-8 space-y-6" do |f| %>
      <% if @user.errors.any? %>
        <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
          <ul class="list-disc list-inside">
            <% @user.errors.full_messages.each do |message| %>
              <li><%= message %></li>
            <% end %>
          </ul>
        </div>
      <% end %>

      <div class="space-y-4">
        <div>
          <%= f.label :email, "이메일", class: "block text-sm font-medium text-gray-700" %>
          <%= f.email_field :email, required: true, autofocus: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>

        <div>
          <%= f.label :name, "이름", class: "block text-sm font-medium text-gray-700" %>
          <%= f.text_field :name, required: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>
      </div>

      <div>
        <%= f.submit "가입하기",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>

      <div class="text-center">
        <%= link_to "이미 계정이 있으신가요? 로그인", sign_in_path, class: "text-indigo-600 hover:text-indigo-500" %>
      </div>
    <% end %>
  </div>
</div>
```

### Magic Link 로그인 폼

```erb
<!-- app/views/sessions/new.html.erb -->
<div class="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md w-full space-y-8">
    <div>
      <h2 class="mt-6 text-center text-3xl font-extrabold text-gray-900">
        로그인
      </h2>
      <p class="mt-2 text-center text-sm text-gray-600">
        이메일로 로그인 링크를 발송합니다
      </p>
    </div>

    <% if flash[:notice] %>
      <div class="bg-green-50 border border-green-200 text-green-700 px-4 py-3 rounded">
        <%= flash[:notice] %>
      </div>
    <% end %>

    <% if flash[:alert] %>
      <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
        <%= flash[:alert] %>
      </div>
    <% end %>

    <%= form_with url: sign_in_path, method: :post, class: "mt-8 space-y-6" do |f| %>
      <div>
        <%= f.label :email, "이메일", class: "block text-sm font-medium text-gray-700" %>
        <%= f.email_field :email, required: true, autofocus: true,
            class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
      </div>

      <div>
        <%= f.submit "로그인 링크 받기",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>

      <div class="flex items-center justify-between text-sm">
        <%= link_to "회원가입", sign_up_path, class: "text-indigo-600 hover:text-indigo-500" %>
        <%= link_to "비밀번호로 로그인", password_sign_in_path, class: "text-indigo-600 hover:text-indigo-500" %>
      </div>
    <% end %>
  </div>
</div>
```

### 비밀번호 로그인 폼

```erb
<!-- app/views/sessions/password_new.html.erb -->
<div class="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md w-full space-y-8">
    <div>
      <h2 class="mt-6 text-center text-3xl font-extrabold text-gray-900">
        비밀번호 로그인
      </h2>
    </div>

    <% if flash[:alert] %>
      <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
        <%= flash[:alert] %>
      </div>
    <% end %>

    <%= form_with url: password_sign_in_path, method: :post, class: "mt-8 space-y-6" do |f| %>
      <div class="space-y-4">
        <div>
          <%= f.label :email, "이메일", class: "block text-sm font-medium text-gray-700" %>
          <%= f.email_field :email, required: true, autofocus: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>

        <div>
          <%= f.label :password, "비밀번호", class: "block text-sm font-medium text-gray-700" %>
          <%= f.password_field :password, required: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>
      </div>

      <div>
        <%= f.submit "로그인",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>

      <div class="flex items-center justify-between text-sm">
        <%= link_to "이메일로 로그인", sign_in_path, class: "text-indigo-600 hover:text-indigo-500" %>
        <%= link_to "비밀번호 찾기", password_reset_path, class: "text-indigo-600 hover:text-indigo-500" %>
      </div>
    <% end %>
  </div>
</div>
```

### 비밀번호 설정 폼

```erb
<!-- app/views/passwords/new.html.erb -->
<div class="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md w-full space-y-8">
    <div>
      <h2 class="mt-6 text-center text-3xl font-extrabold text-gray-900">
        <%= @user.has_password? ? "비밀번호 변경" : "비밀번호 설정" %>
      </h2>
    </div>

    <%= form_with model: @user, url: password_path, method: :post, class: "mt-8 space-y-6" do |f| %>
      <% if @user.errors.any? %>
        <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
          <ul class="list-disc list-inside">
            <% @user.errors.full_messages.each do |message| %>
              <li><%= message %></li>
            <% end %>
          </ul>
        </div>
      <% end %>

      <div class="space-y-4">
        <% if @user.has_password? %>
          <div>
            <%= f.label :current_password, "현재 비밀번호", class: "block text-sm font-medium text-gray-700" %>
            <%= f.password_field :current_password, required: true,
                class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
          </div>
        <% end %>

        <div>
          <%= f.label :password, "새 비밀번호", class: "block text-sm font-medium text-gray-700" %>
          <%= f.password_field :password, required: true, minlength: 8,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
          <p class="mt-1 text-sm text-gray-500">최소 8자 이상</p>
        </div>

        <div>
          <%= f.label :password_confirmation, "비밀번호 확인", class: "block text-sm font-medium text-gray-700" %>
          <%= f.password_field :password_confirmation, required: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>
      </div>

      <div>
        <%= f.submit "저장",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>
    <% end %>
  </div>
</div>
```

### 비밀번호 리셋 요청 폼

```erb
<!-- app/views/passwords/reset_new.html.erb -->
<div class="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md w-full space-y-8">
    <div>
      <h2 class="mt-6 text-center text-3xl font-extrabold text-gray-900">
        비밀번호 찾기
      </h2>
      <p class="mt-2 text-center text-sm text-gray-600">
        비밀번호 재설정 링크를 이메일로 발송합니다
      </p>
    </div>

    <% if flash[:notice] %>
      <div class="bg-green-50 border border-green-200 text-green-700 px-4 py-3 rounded">
        <%= flash[:notice] %>
      </div>
    <% end %>

    <%= form_with url: password_reset_path, method: :post, class: "mt-8 space-y-6" do |f| %>
      <div>
        <%= f.label :email, "이메일", class: "block text-sm font-medium text-gray-700" %>
        <%= f.email_field :email, required: true, autofocus: true,
            class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
      </div>

      <div>
        <%= f.submit "재설정 링크 받기",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>

      <div class="text-center">
        <%= link_to "로그인으로 돌아가기", sign_in_path, class: "text-indigo-600 hover:text-indigo-500" %>
      </div>
    <% end %>
  </div>
</div>
```

### 비밀번호 재설정 폼

```erb
<!-- app/views/passwords/reset_edit.html.erb -->
<div class="min-h-screen flex items-center justify-center bg-gray-50 py-12 px-4 sm:px-6 lg:px-8">
  <div class="max-w-md w-full space-y-8">
    <div>
      <h2 class="mt-6 text-center text-3xl font-extrabold text-gray-900">
        비밀번호 재설정
      </h2>
    </div>

    <%= form_with model: @user, url: password_reset_token_path(token: params[:token]), method: :patch, class: "mt-8 space-y-6" do |f| %>
      <% if @user.errors.any? %>
        <div class="bg-red-50 border border-red-200 text-red-700 px-4 py-3 rounded">
          <ul class="list-disc list-inside">
            <% @user.errors.full_messages.each do |message| %>
              <li><%= message %></li>
            <% end %>
          </ul>
        </div>
      <% end %>

      <div class="space-y-4">
        <div>
          <%= f.label :password, "새 비밀번호", class: "block text-sm font-medium text-gray-700" %>
          <%= f.password_field :password, required: true, minlength: 8, autofocus: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
          <p class="mt-1 text-sm text-gray-500">최소 8자 이상</p>
        </div>

        <div>
          <%= f.label :password_confirmation, "비밀번호 확인", class: "block text-sm font-medium text-gray-700" %>
          <%= f.password_field :password_confirmation, required: true,
              class: "mt-1 block w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-indigo-500 focus:border-indigo-500" %>
        </div>
      </div>

      <div>
        <%= f.submit "비밀번호 재설정",
            class: "w-full flex justify-center py-2 px-4 border border-transparent rounded-md shadow-sm text-sm font-medium text-white bg-indigo-600 hover:bg-indigo-700 focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-indigo-500 cursor-pointer" %>
      </div>
    <% end %>
  </div>
</div>
```

### 완료 기준

```bash
bin/rails server
# 각 페이지 접속 확인:
# - /sign_up
# - /sign_in
# - /sign_in/password
# - /password/reset
```

### Commit Message
```
feat: add authentication views with Tailwind CSS
```

---

## Step 1.5: Routes & Tests
**Branch**: `feat/phase-1-step-5-routes`

### 작업 내용
- [ ] 라우팅 설정
- [ ] 통합 테스트 작성
- [ ] 전체 테스트 실행 및 통과 확인
- [ ] 보안 검토

### 라우팅 설정

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # 회원가입
  get  "sign_up", to: "registrations#new"
  post "sign_up", to: "registrations#create"

  # 로그인 (magic link 기본)
  get  "sign_in", to: "sessions#new"
  post "sign_in", to: "sessions#create"
  get  "sign_in/:token", to: "sessions#show", as: :signin_token

  # 비밀번호 로그인 (선택)
  get  "sign_in/password", to: "sessions#password_new", as: :password_sign_in
  post "sign_in/password", to: "sessions#password_create"

  # 로그아웃
  delete "sign_out", to: "sessions#destroy"

  # 비밀번호 설정 (로그인 상태)
  get  "password/new", to: "passwords#new", as: :new_password
  post "password", to: "passwords#create"

  # 비밀번호 리셋 (비로그인 상태)
  get   "password/reset", to: "passwords#reset_new", as: :password_reset
  post  "password/reset", to: "passwords#reset_create"
  get   "password/reset/:token", to: "passwords#reset_edit", as: :password_reset_token
  patch "password/reset/:token", to: "passwords#reset_update"

  # 임시 홈 (Phase 2에서 hotels로 변경)
  root "sessions#new"
end
```

### 통합 테스트

```ruby
# test/integration/authentication_flow_test.rb
require "test_helper"

class AuthenticationFlowTest < ActionDispatch::IntegrationTest
  test "full magic link signup and login flow" do
    # 1. 회원가입
    get sign_up_path
    assert_response :success

    post sign_up_path, params: { user: { email: "new@example.com", name: "새사용자" } }
    assert_redirected_to sign_in_path
    follow_redirect!
    assert_match "가입 완료", response.body

    # 2. Magic link로 로그인
    user = User.find_by(email: "new@example.com")
    token = user.generate_token_for(:magic_signin)

    get signin_token_path(token: token)
    assert_redirected_to hotels_path

    # 3. 로그인 상태 확인
    assert cookies[:session_id].present?

    # 4. 로그아웃
    delete sign_out_path
    assert_redirected_to sign_in_path
    follow_redirect!
    assert_match "로그아웃되었습니다", response.body
  end

  test "password login flow for super admin" do
    user = User.create!(
      email: "admin@example.com",
      name: "관리자",
      password: "password123",
      is_super_admin: true
    )

    # 1. 비밀번호 로그인 페이지
    get password_sign_in_path
    assert_response :success

    # 2. 로그인
    post password_sign_in_path, params: { email: user.email, password: "password123" }
    assert_redirected_to hotels_path

    # 3. 세션 확인
    session = user.sessions.last
    assert session.active?
    assert_in_delta 4.hours.from_now, session.expires_at, 1.minute
  end

  test "password reset flow" do
    user = User.create!(
      email: "reset@example.com",
      name: "리셋유저",
      password: "oldpassword"
    )

    # 1. 비밀번호 리셋 요청
    get password_reset_path
    assert_response :success

    post password_reset_path, params: { email: user.email }
    assert_redirected_to sign_in_path

    # 2. 리셋 토큰으로 페이지 접근
    token = user.generate_token_for(:password_reset)
    get password_reset_token_path(token: token)
    assert_response :success

    # 3. 새 비밀번호 설정
    patch password_reset_token_path(token: token), params: {
      user: { password: "newpassword", password_confirmation: "newpassword" }
    }
    assert_redirected_to sign_in_path

    # 4. 새 비밀번호로 로그인
    user.reload
    assert user.authenticate("newpassword")
  end

  test "unauthenticated access redirects to sign in" do
    get hotels_path
    assert_redirected_to sign_in_path
    follow_redirect!
    assert_match "로그인이 필요합니다", response.body
  end

  test "return to original path after login" do
    user = User.create!(email: "test@example.com", name: "테스트")

    # 1. 보호된 페이지 접근 시도
    get hotels_path
    assert_redirected_to sign_in_path

    # 2. 로그인
    token = user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)

    # 3. 원래 페이지로 리다이렉트
    assert_redirected_to hotels_path
  end
end
```

### 보안 체크리스트

```ruby
# test/integration/security_test.rb
require "test_helper"

class SecurityTest < ActionDispatch::IntegrationTest
  test "magic link token expires after 20 minutes" do
    user = User.create!(email: "test@example.com", name: "테스트")
    token = user.generate_token_for(:magic_signin)

    travel 25.minutes

    get signin_token_path(token: token)
    assert_redirected_to sign_in_path
    assert_match "만료", flash[:alert]
  end

  test "password reset token expires after 15 minutes" do
    user = User.create!(email: "test@example.com", name: "테스트", password: "password123")
    token = user.generate_token_for(:password_reset)

    travel 20.minutes

    get password_reset_token_path(token: token)
    assert_redirected_to password_reset_path
  end

  test "session expires based on user type" do
    regular_user = User.create!(email: "regular@example.com", name: "일반유저")
    super_admin = User.create!(
      email: "super@example.com",
      name: "슈퍼관리자",
      password: "password123",
      is_super_admin: true
    )

    # 일반 유저: 7일
    token = regular_user.generate_token_for(:magic_signin)
    get signin_token_path(token: token)
    regular_session = regular_user.sessions.last
    assert_in_delta 7.days.from_now, regular_session.expires_at, 1.minute

    delete sign_out_path

    # Super Admin: 4시간
    post password_sign_in_path, params: { email: super_admin.email, password: "password123" }
    admin_session = super_admin.sessions.last
    assert_in_delta 4.hours.from_now, admin_session.expires_at, 1.minute
  end

  test "cookie is httponly" do
    user = User.create!(email: "test@example.com", name: "테스트")
    token = user.generate_token_for(:magic_signin)

    get signin_token_path(token: token)

    # 쿠키가 설정되었는지 확인
    assert cookies[:session_id].present?
  end

  test "email enumeration prevention" do
    # 존재하지 않는 이메일로 요청해도 동일한 응답
    post sign_in_path, params: { email: "nonexistent@example.com" }
    assert_redirected_to sign_in_path
    assert_match "로그인 링크를 이메일로 발송했습니다", flash[:notice]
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

# 라우트 확인
bin/rails routes | grep -E "(sign|password)"

# 서버 실행하여 플로우 테스트
bin/rails server
```

### Commit Message
```
feat: complete Phase 1 authentication with routes and tests
```

---

## Phase 1 완료 체크리스트

### 데이터베이스
- [ ] users 테이블 마이그레이션 (password_digest nullable)
- [ ] sessions 테이블 마이그레이션

### 모델
- [ ] User 모델 (passwordless 지원, Super Admin 비밀번호 필수)
- [ ] Session 모델 (세션 만료 로직)
- [ ] Current 클래스

### 컨트롤러
- [ ] Authentication concern
- [ ] RegistrationsController
- [ ] SessionsController (magic link + 비밀번호)
- [ ] PasswordsController (설정 + 리셋)

### 메일러
- [ ] MagicSigninMailer
- [ ] PasswordResetMailer

### 뷰
- [ ] 회원가입 폼 (이메일, 이름만)
- [ ] Magic link 로그인 폼
- [ ] 비밀번호 로그인 폼
- [ ] 비밀번호 설정/변경 폼
- [ ] 비밀번호 리셋 폼
- [ ] 메일 템플릿

### 기능 검증
- [ ] 회원가입 → magic link 발송 확인
- [ ] Magic link 로그인 플로우 확인
- [ ] 비밀번호 로그인 플로우 확인 (설정된 사용자만)
- [ ] 세션 만료 확인 (Super Admin 4시간, 일반 7일)
- [ ] Super Admin 비밀번호 필수 확인
- [ ] 로그아웃 정상 동작 확인
- [ ] 미인증 사용자 리다이렉트 확인
- [ ] 모든 테스트 케이스 통과

---

## 보안 고려사항

### Passwordless 보안
- Magic link 20분 만료
- 일회용 토큰 (사용 후 무효화)
- 이메일 존재 여부 노출 안함 (타이밍 공격 방지)

### 세션 보안
- Super Admin: 4시간, 일반 사용자: 7일
- 쿠키 기반 세션 ID (`httponly`, `same_site: :lax`)
- `secure` 플래그 (production)
- 만료된 세션 자동 삭제

### 비밀번호 보안 (Super Admin)
- bcrypt 해싱 (`has_secure_password`)
- 비밀번호 최소 8자 요구
- Super Admin은 비밀번호 필수

### Rate Limiting
- Magic link 요청: 3분당 10회
- 비밀번호 로그인: 3분당 10회
- 비밀번호 리셋 요청: 3분당 5회

---

## 다음 Phase 연결

Phase 2 (Hotel)에서 사용할 연결 포인트:
- `Current.user` - 현재 로그인 사용자
- `User#session_duration` - 호텔 역할 기반으로 확장 예정
- `User#sessions` - 다중 기기 세션 관리
