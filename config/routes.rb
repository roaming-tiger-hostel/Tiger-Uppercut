# config/routes.rb
Rails.application.routes.draw do
  # 회원가입
  get  "sign_up", to: "registrations#new"
  post "sign_up", to: "registrations#create"

  # 로그인 (magic link 기본)
  get  "sign_in", to: "sessions#new"
  post "sign_in", to: "sessions#create"

  # 비밀번호 로그인 (선택) - :token 라우트보다 먼저 정의
  get  "sign_in/password", to: "sessions#password_new", as: :password_sign_in
  post "sign_in/password", to: "sessions#password_create"

  # Magic link 토큰 처리
  get  "sign_in/:token", to: "sessions#show", as: :signin_token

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

  # 호텔 (Phase 2 예정, 현재 placeholder)
  resources :hotels, only: [ :index ]

  # Root path
  root "sessions#new"

  # Health check
  get "up" => "rails/health#show", as: :rails_health_check
end
