# Phase 1: Authentication (인증)

## 1. 개요

### 1.1 목표
Passwordless 기반 인증 시스템 구축.
- Magic link 로그인 (기본)
- 비밀번호 로그인 (Super Admin만 필수)
- 다중 기기 세션 관리

### 1.2 역할 구조

**Phase 1 (User 레벨)**
- `is_super_admin`: 시스템 전체 관리자

**Phase 2 (Hotel 레벨) - 예정**

| 호텔 역할 | 권한                              |
| --------- | --------------------------------- |
| owner     | 호텔 소유자, 전체 권한, 위탁 가능 |
| admin     | 호텔 관리자, 매출 등 민감정보 접근 |
| manager   | 업무 배정, 민감정보 제외          |
| staff     | 본인 업무만                       |
| guest     | 본인 예약/요청만                  |

### 1.3 세션 유효기간

**Phase 1**

| 사용자      | 세션 유효기간 |
| ----------- | ------------- |
| Super Admin | 4시간         |
| 일반 사용자 | 7일           |

**Phase 2 이후** (호텔 역할 기반)

| 호텔 역할    | 세션 유효기간 |
| ------------ | ------------- |
| owner, admin | 8시간         |
| manager      | 8시간         |
| staff        | 12시간        |
| guest        | 7일           |

### 1.4 의존성
- 없음 (기반 Phase)

### 1.5 예상 작업량
- 모델: 2개 (User, Session)
- 컨트롤러: 3개
- 뷰: 6개
- 마이그레이션: 2개
- 메일러: 2개

---

## 2. 데이터 모델

### 2.1 users 테이블

```ruby
# db/migrate/xxx_create_users.rb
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

### 2.2 sessions 테이블

```ruby
# db/migrate/xxx_create_sessions.rb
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

### 2.3 필드 상세

#### users 테이블

| 필드                | 타입          | 제약조건                     | 설명                    |
| ----------------- | ----------- | ------------------------ | --------------------- |
| `id`              | bigint      | PK, auto-increment       | 사용자 고유 ID             |
| `email`           | string(255) | NOT NULL, UNIQUE         | 로그인용 이메일              |
| `password_digest` | string(255) | nullable                 | bcrypt 암호화된 비밀번호 (선택) |
| `name`            | string(100) | NOT NULL                 | 사용자 표시 이름             |
| `is_super_admin`  | boolean     | NOT NULL, default: false | 슈퍼 어드민 여부             |
| `created_at`      | datetime    | NOT NULL                 | 생성 시각                 |
| `updated_at`      | datetime    | NOT NULL                 | 수정 시각                 |

#### sessions 테이블

| 필드         | 타입     | 제약조건           | 설명                  |
| ------------ | -------- | ------------------ | --------------------- |
| `id`         | bigint   | PK, auto-increment | 세션 고유 ID          |
| `user_id`    | bigint   | FK, NOT NULL       | 사용자 참조           |
| `ip_address` | string   | -                  | 접속 IP 주소          |
| `user_agent` | string   | -                  | 브라우저/기기 정보    |
| `expires_at` | datetime | NOT NULL, INDEX    | 세션 만료 시각        |
| `created_at` | datetime | NOT NULL           | 생성 시각 (세션 시작) |
| `updated_at` | datetime | NOT NULL           | 수정 시각             |

### 2.4 User 모델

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

### 2.5 Session 모델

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

---

## 3. Current 클래스

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session
  delegate :user, to: :session, allow_nil: true
end
```

---

## 4. API 엔드포인트

### 4.1 회원가입

#### GET /sign_up
회원가입 폼 렌더링

**Response**: HTML (회원가입 폼 - 이메일, 이름만 필수)

---

#### POST /sign_up
회원 생성 후 magic link 발송

**Request Body**:
```json
{
  "user": {
    "email": "guest@example.com",
    "name": "홍길동"
  }
}
```

**Success Response (302 Redirect)**:
- flash[:notice] = "가입 완료! 로그인 링크를 이메일로 발송했습니다"
- `/sign_in`으로 리다이렉트

**Error Response (422 Unprocessable Entity)**:
```json
{
  "errors": {
    "email": ["이미 사용 중인 이메일입니다"]
  }
}
```

---

### 4.2 Magic Link 로그인 (기본)

#### GET /sign_in
로그인 폼 렌더링

**Response**: HTML (이메일 입력 폼 + 비밀번호 로그인 링크)

---

#### POST /sign_in
Magic link 이메일 발송

**Request Body**:
```json
{
  "email": "guest@example.com"
}
```

**Success Response (302 Redirect)**:
- flash[:notice] = "로그인 링크를 이메일로 발송했습니다"
- 같은 페이지로 리다이렉트

**Note**: 존재하지 않는 이메일도 동일한 응답 (타이밍 공격 방지)

---

#### GET /sign_in/:token
Magic link 클릭 시 처리

**Success Response (302 Redirect)**:
- 세션 생성 후 `/hotels`로 리다이렉트

**Error Response (302 Redirect)**:
- flash[:alert] = "로그인 링크가 만료되었거나 유효하지 않습니다"
- `/sign_in`으로 리다이렉트

---

### 4.3 비밀번호 로그인 (Super Admin용)

#### GET /sign_in/password
비밀번호 로그인 폼 렌더링

**Response**: HTML (이메일 + 비밀번호 입력 폼)

---

#### POST /sign_in/password
비밀번호 로그인 처리

**Request Body**:
```json
{
  "email": "admin@example.com",
  "password": "password123"
}
```

**Success Response (302 Redirect)**:
- 세션 생성 후 `/hotels`로 리다이렉트

**Error Response (422 Unprocessable Entity)**:
```json
{
  "error": "이메일 또는 비밀번호가 올바르지 않습니다"
}
```

---

### 4.4 비밀번호 설정/리셋

#### GET /password/new
비밀번호 설정 요청 폼 (로그인 상태에서)

**Response**: HTML (현재 비밀번호 없으면 새 비밀번호만, 있으면 현재+새 비밀번호)

---

#### POST /password
비밀번호 설정/변경

**Request Body** (신규 설정):
```json
{
  "user": {
    "password": "newpassword123",
    "password_confirmation": "newpassword123"
  }
}
```

**Request Body** (변경):
```json
{
  "user": {
    "current_password": "oldpassword",
    "password": "newpassword123",
    "password_confirmation": "newpassword123"
  }
}
```

---

#### GET /password/reset
비밀번호 리셋 요청 폼 (비로그인 상태)

**Response**: HTML (이메일 입력 폼)

---

#### POST /password/reset
비밀번호 리셋 이메일 발송

**Request Body**:
```json
{
  "email": "admin@example.com"
}
```

**Success Response (302 Redirect)**:
- flash[:notice] = "비밀번호 재설정 링크를 이메일로 발송했습니다"

---

#### GET /password/reset/:token
비밀번호 재설정 폼 렌더링

**Response**: HTML (새 비밀번호 입력 폼)

---

#### PATCH /password/reset/:token
비밀번호 재설정 처리

**Request Body**:
```json
{
  "user": {
    "password": "newpassword123",
    "password_confirmation": "newpassword123"
  }
}
```

---

### 4.5 로그아웃

#### DELETE /sign_out
로그아웃 처리

**Success Response (302 Redirect)**:
- 현재 세션 삭제 후 `/sign_in`으로 리다이렉트

---

## 5. 컨트롤러 구현

### 5.1 RegistrationsController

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

### 5.2 SessionsController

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

### 5.3 PasswordsController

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

### 5.4 Authentication Concern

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

---

## 6. 메일러

### 6.1 MagicSigninMailer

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

### 6.2 PasswordResetMailer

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

---

## 7. 라우팅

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
end
```

---

## 8. 뷰 컴포넌트

### 8.1 회원가입 폼 (registrations/new.html.erb)

**필드**:
- 이메일 input (type: email, required)
- 이름 input (type: text, required)
- 제출 버튼

**UI 요소**:
- 에러 메시지 표시 영역
- 로그인 페이지 링크
- 안내 문구: "가입 후 로그인 링크를 이메일로 발송합니다"

### 8.2 로그인 폼 - Magic Link (sessions/new.html.erb)

**필드**:
- 이메일 input (type: email, required)
- 제출 버튼: "로그인 링크 받기"

**UI 요소**:
- 에러 메시지/성공 메시지 표시 영역
- 회원가입 페이지 링크
- 비밀번호 로그인 링크: "비밀번호로 로그인"

### 8.3 로그인 폼 - 비밀번호 (sessions/password_new.html.erb)

**필드**:
- 이메일 input (type: email, required)
- 비밀번호 input (type: password, required)
- 제출 버튼

**UI 요소**:
- 에러 메시지 표시 영역
- Magic link 로그인 링크: "이메일로 로그인"
- 비밀번호 찾기 링크

### 8.4 비밀번호 설정 폼 (passwords/new.html.erb)

**필드** (신규 설정):
- 새 비밀번호 input (type: password, required, minlength: 8)
- 비밀번호 확인 input (type: password, required)
- 제출 버튼

**필드** (변경):
- 현재 비밀번호 input (type: password, required)
- 새 비밀번호 input (type: password, required, minlength: 8)
- 비밀번호 확인 input (type: password, required)
- 제출 버튼

### 8.5 비밀번호 리셋 요청 폼 (passwords/reset_new.html.erb)

**필드**:
- 이메일 input (type: email, required)
- 제출 버튼

### 8.6 비밀번호 재설정 폼 (passwords/reset_edit.html.erb)

**필드**:
- 새 비밀번호 input (type: password, required, minlength: 8)
- 비밀번호 확인 input (type: password, required)
- 제출 버튼

---

## 9. 테스트 시나리오

### 9.1 회원가입 테스트

```ruby
# test/controllers/registrations_controller_test.rb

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
```

### 9.2 Magic Link 로그인 테스트

```ruby
# test/controllers/sessions_controller_test.rb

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
```

### 9.3 비밀번호 로그인 테스트

```ruby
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
```

### 9.4 세션 만료 테스트

```ruby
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
```

### 9.5 Super Admin 비밀번호 필수 테스트

```ruby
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
```

---

## 10. 보안 고려사항

### 10.1 Passwordless 보안
- Magic link 20분 만료
- 일회용 토큰 (사용 후 무효화)
- 이메일 존재 여부 노출 안함 (타이밍 공격 방지)

### 10.2 세션 보안
- Super Admin: 4시간, 일반 사용자: 7일
- Phase 2에서 호텔 역할 기반 세션 유효기간 적용
- 쿠키 기반 세션 ID (`httponly`, `same_site: :lax`)
- `secure` 플래그 (production)
- 만료된 세션 자동 삭제

### 10.3 비밀번호 보안 (Super Admin)
- bcrypt 해싱 (`has_secure_password`)
- 비밀번호 최소 8자 요구
- Super Admin은 비밀번호 필수

### 10.4 Rate Limiting
- Magic link 요청: 3분당 10회
- 비밀번호 로그인: 3분당 10회
- 비밀번호 리셋 요청: 3분당 5회

### 10.5 CSRF 방지
- Rails 기본 CSRF 토큰 사용

---

## 11. 완료 조건 (Checklist)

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

## 12. 다음 Phase 연결

Phase 2 (Hotel)에서 사용할 연결 포인트:
- `Current.user` - 현재 로그인 사용자
- `User#session_duration` - 호텔 역할 기반으로 확장 예정
- `User#sessions` - 다중 기기 세션 관리
