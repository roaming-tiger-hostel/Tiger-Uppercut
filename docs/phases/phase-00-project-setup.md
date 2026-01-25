# Phase 0: Project Setup

> Rails 프로젝트 생성, 개발 환경, Claude Code 설정, CI/CD 구축

---

## Step 0.1: Rails 프로젝트 생성
**Branch**: `feat/phase-0-step-1-rails-init`

### 체크리스트
- [ ] docs 폴더 백업
- [ ] 기존 코드 삭제
- [ ] `rails new` 실행
- [ ] docs 폴더 복원
- [ ] 초기 커밋

### 명령어

```bash
# 1. 프로젝트 폴더로 이동
cd "/Users/oiojin831/Tiger Uppercut"

# 2. docs 백업
mv docs /tmp/tiger-uppercut-docs

# 3. 기존 파일 삭제 (.git 제외)
rm -rf app bin config db lib log public script storage tmp vendor .kamal .github
rm -f .dockerignore .gitattributes .gitignore .rubocop.yml .ruby-version
rm -f Dockerfile Gemfile Gemfile.lock README.md Rakefile config.ru
rm -f Tiger-Uppercut-PRD.md

# 4. Rails new
rails new . \
  --database=sqlite3 \
  --css=tailwind \
  --javascript=importmap \
  --skip-jbuilder \
  --skip-action-mailbox \
  --skip-action-text \
  --skip-active-storage

# 5. docs 복원
mv /tmp/tiger-uppercut-docs docs
```

### Rails 옵션 설명

| 옵션                       | 설명                                        |
| ------------------------ | ----------------------------------------- |
| `--database=sqlite3`     | SQLite (개발 단순화, 프로덕션에서 PostgreSQL로 전환 가능) |
| `--css=tailwind`         | Tailwind CSS                              |
| `--javascript=importmap` | Import maps (번들러 없이 빠름)                   |
| `--skip-jbuilder`        | JSON 빌더 불필요 (직접 render json 사용)           |
| `--skip-action-mailbox`  | 메일 수신 기능 불필요                              |
| `--skip-action-text`     | 리치 텍스트 에디터 불필요                            |
| `--skip-active-storage`  | 파일 업로드는 나중에 필요시 추가                        |

### 완료 기준

```bash
bin/rails db:create
bin/rails server
# http://localhost:3000 → Rails 기본 페이지 확인
```

### Commit

```bash
git add .
git commit -m "feat: initialize rails 8 project with sqlite and tailwind"
```

---

## Step 0.2: 개발 환경 설정
**Branch**: `feat/phase-0-step-2-dev-env`

### 체크리스트
- [ ] .ruby-version 확인
- [ ] Gemfile 개발 gem 추가
- [ ] .env 설정 (dotenv-rails)
- [ ] bin/setup 스크립트 확인/수정
- [ ] bin/dev 확인

### Gemfile 수정

```ruby
# Gemfile

# 기존 내용 유지하고 추가:

group :development, :test do
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"
  gem "dotenv-rails"
  gem "brakeman", require: false  # 보안 스캐너
  gem "rubocop-rails-omakase", require: false
end

group :development do
  gem "web-console"
  gem "error_highlight", ">= 0.4.0", platforms: [:ruby]
end

group :test do
  gem "capybara"
  gem "selenium-webdriver"
end
```

### .env.example 생성

```bash
# .env.example - 복사해서 .env로 사용
RAILS_ENV=development

# 프로덕션용 (로컬에선 불필요)
# DATABASE_URL=sqlite3:db/production.sqlite3
# RAILS_MASTER_KEY=xxx
```

### .gitignore 추가

```gitignore
# .gitignore에 추가
.env
.env.local
.env.*.local
```

### bin/setup 수정

```ruby
#!/usr/bin/env ruby
require "fileutils"

APP_ROOT = File.expand_path("..", __dir__)

def system!(*args)
  system(*args, exception: true)
end

FileUtils.chdir APP_ROOT do
  puts "== Installing dependencies =="
  system("bundle check") || system!("bundle install")

  puts "\n== Copying sample files =="
  unless File.exist?(".env")
    FileUtils.cp ".env.example", ".env"
    puts "Created .env from .env.example"
  end

  puts "\n== Preparing database =="
  system! "bin/rails db:prepare"

  puts "\n== Removing old logs and tempfiles =="
  system! "bin/rails log:clear tmp:clear"

  puts "\n== Done! Run 'bin/dev' to start the server =="
end
```

### 완료 기준

```bash
bundle install
bin/setup  # 에러 없이 완료
bin/dev    # 서버 시작 확인
```

### Commit

```bash
git add .
git commit -m "chore: configure development environment with dotenv"
```

---

## Step 0.3: Claude Code 설정
**Branch**: `feat/phase-0-step-3-claude-code`

### 체크리스트
- [ ] CLAUDE.md 생성 (프로젝트 컨텍스트)
- [ ] .claude/settings.json 설정
- [ ] Claude hooks 설정 (선택)
- [ ] MCP 서버 설정 (선택)

### CLAUDE.md 생성

```markdown
# CLAUDE.md

## 프로젝트 개요
Tiger Uppercut - 호스텔 PMS (Property Management System)

## 기술 스택
- Ruby 3.3+ / Rails 8
- SQLite (개발) / PostgreSQL (프로덕션)
- Tailwind CSS
- Hotwire (Turbo + Stimulus)
- Importmaps

## 코드 컨벤션

### Ruby/Rails
- 들여쓰기: 2 spaces
- 메서드: snake_case
- 클래스: PascalCase
- 상수: SCREAMING_SNAKE_CASE

### 커밋 메시지
- feat: 새 기능
- fix: 버그 수정
- refactor: 리팩토링
- chore: 설정, 의존성
- docs: 문서
- test: 테스트

### Git 브랜치
- main: 프로덕션
- feat/phase-X-step-Y-description: 기능 개발

## 디렉토리 구조
```
app/
├── controllers/    # 컨트롤러
├── models/         # 모델
├── views/          # 뷰 템플릿
├── services/       # 비즈니스 로직 서비스
├── javascript/     # Stimulus 컨트롤러
│   └── controllers/
└── assets/
    └── stylesheets/

config/
├── routes.rb       # 라우팅
└── database.yml    # DB 설정

db/
├── migrate/        # 마이그레이션
├── schema.rb       # 스키마
└── seeds.rb        # 시드 데이터

docs/
└── phases/         # 개발 Phase 문서

test/
├── models/         # 모델 테스트
├── controllers/    # 컨트롤러 테스트
└── system/         # 시스템 테스트
```

## 자주 사용하는 명령어
```bash
bin/dev                    # 개발 서버 시작
bin/rails db:migrate       # 마이그레이션 실행
bin/rails db:seed          # 시드 데이터 입력
bin/rails test             # 테스트 실행
bin/rails routes           # 라우트 확인
bin/rails console          # Rails 콘솔
```

## Phase 진행 상황
- [ ] Phase 0: Project Setup
- [ ] Phase 1: Authentication
- [ ] Phase 2: Hotel & Multitenancy
- [ ] Phase 3: Rooms & Beds
- [ ] Phase 4: Bookings (Basic)
- [ ] Phase 5: Bookings (Advanced)
- [ ] Phase 6: Cleaning
- [ ] Phase 7: Laundry
- [ ] Phase 8: Channex Integration
- [ ] Phase 9: Communication (Tiger Purr)
- [ ] Phase 10: Dashboard & Reports
```

### .claude/settings.json (프로젝트 설정)

```json
{
  "permissions": {
    "allow": [
      "Bash(bin/rails *)",
      "Bash(bin/dev)",
      "Bash(bundle *)",
      "Bash(git status)",
      "Bash(git diff *)",
      "Bash(git log *)",
      "Bash(git add *)",
      "Bash(git commit *)",
      "Bash(git push *)",
      "Bash(git checkout *)",
      "Bash(git branch *)"
    ],
    "deny": []
  }
}
```

### Claude Hooks 설정 (선택)

`.claude/hooks/` 폴더에 훅 스크립트 추가:

```bash
# .claude/hooks/pre-commit.sh
#!/bin/bash
# 커밋 전 테스트 실행

echo "Running tests before commit..."
bin/rails test

if [ $? -ne 0 ]; then
  echo "Tests failed! Please fix before committing."
  exit 1
fi
```

```json
// .claude/settings.json에 hooks 추가
{
  "hooks": {
    "pre-commit": ".claude/hooks/pre-commit.sh"
  }
}
```

### MCP 서버 설정 (선택)

프로젝트에서 유용한 MCP 서버:

```json
// ~/.claude/settings.json (글로벌) 또는 .claude/settings.json (프로젝트)
{
  "mcpServers": {
    "filesystem": {
      "command": "npx",
      "args": ["-y", "@anthropic/mcp-server-filesystem", "/Users/oiojin831/Tiger Uppercut"]
    },
    "github": {
      "command": "npx",
      "args": ["-y", "@anthropic/mcp-server-github"],
      "env": {
        "GITHUB_TOKEN": "your-github-token"
      }
    }
  }
}
```

### 완료 기준

```bash
# CLAUDE.md 존재 확인
cat CLAUDE.md

# Claude Code에서 프로젝트 열기
claude  # 프로젝트 컨텍스트 인식 확인
```

### Commit

```bash
git add .
git commit -m "chore: add claude code configuration (CLAUDE.md, settings)"
```

---

## Step 0.4: 테스트 환경 설정
**Branch**: `feat/phase-0-step-4-test`

### 체크리스트
- [ ] test_helper.rb 설정
- [ ] fixtures 디렉토리 구조
- [ ] 샘플 테스트 작성
- [ ] CI용 bin/ci 스크립트
- [ ] 프로덕션 테스트용 bin/test_production 스크립트
- [ ] docker-compose.test.yml 설정

### test/test_helper.rb

```ruby
ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

class ActiveSupport::TestCase
  # 병렬 테스트 실행
  parallelize(workers: :number_of_processors)

  # fixtures 자동 로드
  fixtures :all

  # 테스트 헬퍼 메서드 추가
  def sign_in(user)
    post sessions_path, params: {
      email_address: user.email_address,
      password: "password"
    }
  end
end

class ActionDispatch::IntegrationTest
  # 통합 테스트용 헬퍼
end
```

### test/application_system_test_case.rb

```ruby
require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 900]
end
```

### 샘플 테스트

```ruby
# test/models/application_record_test.rb
require "test_helper"

class ApplicationRecordTest < ActiveSupport::TestCase
  test "rails application is loaded" do
    assert Rails.application.present?
    assert_equal "tiger-uppercut", Rails.application.class.module_parent_name.underscore.dasherize
  end
end
```

### bin/ci 스크립트 생성

```bash
#!/usr/bin/env bash
set -e

echo "== Installing dependencies =="
bundle check || bundle install

echo "== Preparing database =="
bin/rails db:test:prepare

echo "== Running tests =="
bin/rails test

echo "== Running system tests =="
bin/rails test:system

echo "== Running security scan =="
bundle exec brakeman --no-pager

echo "== All checks passed! =="
```

```bash
chmod +x bin/ci
```

### bin/test_production 스크립트 생성

프로덕션 환경(Docker 이미지)에서 테스트를 실행하는 스크립트:

```bash
#!/usr/bin/env bash
set -e

echo "== Building production Docker image =="
docker build -t tiger-uppercut:test .

echo "== Running production tests in container =="
docker run --rm \
  -e RAILS_ENV=test \
  -e SECRET_KEY_BASE=test-secret-key-base-for-testing-only \
  tiger-uppercut:test \
  bin/rails test

echo "== Running smoke test =="
# 컨테이너 시작
CONTAINER_ID=$(docker run -d \
  -e RAILS_ENV=production \
  -e SECRET_KEY_BASE=test-secret-key-base-for-testing-only \
  -e RAILS_SERVE_STATIC_FILES=true \
  -p 3001:3000 \
  tiger-uppercut:test \
  bin/rails server -b 0.0.0.0)

# 서버 준비 대기
echo "Waiting for server to start..."
sleep 5

# Health check
if curl -sf http://localhost:3001/health > /dev/null; then
  echo "✓ Health check passed"
else
  echo "✗ Health check failed"
  docker logs $CONTAINER_ID
  docker stop $CONTAINER_ID
  exit 1
fi

# 정리
docker stop $CONTAINER_ID

echo "== Production test passed! =="
```

```bash
chmod +x bin/test_production
```

### docker-compose.test.yml 생성

프로덕션 동일 환경에서 테스트 실행:

```yaml
# docker-compose.test.yml
services:
  test:
    build:
      context: .
      dockerfile: Dockerfile
    environment:
      RAILS_ENV: test
      SECRET_KEY_BASE: test-secret-key-base-for-testing-only
    command: >
      bash -c "
        bin/rails db:reset &&
        bin/rails test &&
        bin/rails test:system
      "
    volumes:
      - .:/rails:cached
    depends_on:
      - chrome

  chrome:
    image: selenium/standalone-chrome:latest
    shm_size: 2gb
```

사용법:

```bash
# 프로덕션 이미지에서 전체 테스트 실행
docker compose -f docker-compose.test.yml run --rm test
```

### bin/ci 확장 (프로덕션 모드)

기존 `bin/ci` 스크립트를 확장하여 프로덕션 테스트 모드 추가:

```bash
#!/usr/bin/env bash
set -e

MODE=${1:-local}

run_local_tests() {
  echo "== Installing dependencies =="
  bundle check || bundle install

  echo "== Preparing database =="
  bin/rails db:test:prepare

  echo "== Running tests =="
  bin/rails test

  echo "== Running system tests =="
  bin/rails test:system

  echo "== Running security scan =="
  bundle exec brakeman --no-pager

  echo "== All checks passed! =="
}

run_production_tests() {
  echo "== Running production environment tests =="
  bin/test_production

  echo "== Production tests passed! =="
}

case $MODE in
  local)
    run_local_tests
    ;;
  production)
    run_production_tests
    ;;
  all)
    run_local_tests
    run_production_tests
    ;;
  *)
    echo "Usage: bin/ci [local|production|all]"
    echo "  local      - Run tests locally (default)"
    echo "  production - Run tests in production Docker image"
    echo "  all        - Run both local and production tests"
    exit 1
    ;;
esac
```

### 완료 기준

```bash
bin/rails test
# 0 failures, 0 errors

bin/ci
# All checks passed!

bin/ci production
# Production test passed!
```

### Commit

```bash
git add .
git commit -m "chore: configure test environment with helpers"
```

---

## Step 0.5: CI/CD 설정
**Branch**: `feat/phase-0-step-5-ci`

### 체크리스트
- [ ] GitHub Actions CI 워크플로우
- [ ] PR 자동 테스트
- [ ] Health check 엔드포인트 (`/health`)
- [ ] bin/deploy 스크립트 (배포 전 테스트 포함)
- [ ] Kamal 배포 설정 (선택)
- [ ] 배포 워크플로우 (선택)

### Health Check 엔드포인트

프로덕션 환경에서 서버 상태를 확인하기 위한 엔드포인트:

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # Health check for deployment and monitoring
  get "health", to: "health#show"

  # ... 기존 라우트
end
```

```ruby
# app/controllers/health_controller.rb
class HealthController < ApplicationController
  skip_before_action :authenticate, if: -> { respond_to?(:authenticate) }

  def show
    render json: {
      status: "ok",
      timestamp: Time.current.iso8601,
      version: Rails.application.config.version || "unknown"
    }
  end
end
```

```ruby
# config/application.rb (버전 설정 추가)
module TigerUppercut
  class Application < Rails::Application
    # ... 기존 설정

    # Application version (Git SHA or release tag)
    config.version = ENV.fetch("APP_VERSION") { `git rev-parse --short HEAD 2>/dev/null`.strip }
  end
end
```

테스트:

```ruby
# test/controllers/health_controller_test.rb
require "test_helper"

class HealthControllerTest < ActionDispatch::IntegrationTest
  test "returns health status" do
    get health_path

    assert_response :success
    json = JSON.parse(response.body)
    assert_equal "ok", json["status"]
    assert json["timestamp"].present?
  end
end
```

### bin/deploy 스크립트 생성

배포 전 프로덕션 테스트를 포함한 배포 스크립트:

```bash
#!/usr/bin/env bash
set -e

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# 환경 변수 확인
check_env() {
  log_info "Checking environment variables..."

  if [ -z "$RAILS_MASTER_KEY" ]; then
    log_error "RAILS_MASTER_KEY is not set"
    exit 1
  fi
}

# Pre-deploy: 프로덕션 환경 테스트
pre_deploy() {
  log_info "Running pre-deploy checks..."

  log_info "Running local tests..."
  bin/ci local

  log_info "Running production tests..."
  bin/ci production

  log_info "Pre-deploy checks passed!"
}

# Deploy: Kamal 배포
deploy() {
  log_info "Deploying with Kamal..."
  kamal deploy
  log_info "Deployment completed!"
}

# Post-deploy: Smoke test
post_deploy() {
  log_info "Running post-deploy smoke test..."

  # 배포된 서버의 URL (환경변수로 설정)
  DEPLOY_URL=${DEPLOY_URL:-"https://your-domain.com"}

  # Health check
  if curl -sf "$DEPLOY_URL/health" > /dev/null; then
    log_info "✓ Health check passed"
  else
    log_error "✗ Health check failed"
    exit 1
  fi

  log_info "Post-deploy smoke test passed!"
}

# 메인 실행
main() {
  MODE=${1:-all}

  case $MODE in
    pre)
      check_env
      pre_deploy
      ;;
    deploy)
      check_env
      deploy
      ;;
    post)
      post_deploy
      ;;
    all)
      check_env
      pre_deploy
      deploy
      post_deploy
      ;;
    *)
      echo "Usage: bin/deploy [pre|deploy|post|all]"
      echo "  pre    - Run pre-deploy tests only"
      echo "  deploy - Run kamal deploy only"
      echo "  post   - Run post-deploy smoke test only"
      echo "  all    - Run full deployment pipeline (default)"
      exit 1
      ;;
  esac

  log_info "🎉 Deployment successful!"
}

main "$@"
```

```bash
chmod +x bin/deploy
```

사용법:

```bash
# 전체 배포 파이프라인 실행
bin/deploy

# 단계별 실행
bin/deploy pre     # 테스트만
bin/deploy deploy  # 배포만
bin/deploy post    # 배포 후 확인만
```

### .github/workflows/ci.yml

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest

    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Set up Ruby
        uses: ruby/setup-ruby@v1
        with:
          ruby-version: .ruby-version
          bundler-cache: true

      - name: Setup database
        run: bin/rails db:create db:schema:load
        env:
          RAILS_ENV: test

      - name: Run tests
        run: bin/rails test
        env:
          RAILS_ENV: test

      - name: Run system tests
        run: bin/rails test:system
        env:
          RAILS_ENV: test

  security:
    runs-on: ubuntu-latest

    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Set up Ruby
        uses: ruby/setup-ruby@v1
        with:
          ruby-version: .ruby-version
          bundler-cache: true

      - name: Run Brakeman
        run: bundle exec brakeman --no-pager

  lint:
    runs-on: ubuntu-latest

    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Set up Ruby
        uses: ruby/setup-ruby@v1
        with:
          ruby-version: .ruby-version
          bundler-cache: true

      - name: Run Rubocop
        run: bundle exec rubocop --parallel
```

### config/deploy.yml (Kamal - 선택)

```yaml
service: tiger-uppercut

image: ghcr.io/your-username/tiger-uppercut

servers:
  web:
    hosts:
      - your-server-ip
    labels:
      traefik.http.routers.tiger-uppercut.rule: Host(`your-domain.com`)
      traefik.http.routers.tiger-uppercut.tls: true
      traefik.http.routers.tiger-uppercut.tls.certresolver: letsencrypt

registry:
  server: ghcr.io
  username: your-github-username
  password:
    - KAMAL_REGISTRY_PASSWORD

env:
  clear:
    RAILS_ENV: production
    RAILS_LOG_TO_STDOUT: true
  secret:
    - RAILS_MASTER_KEY
    - DATABASE_URL

builder:
  multiarch: false

traefik:
  options:
    publish:
      - "443:443"
    volume:
      - "/letsencrypt:/letsencrypt"
  args:
    entryPoints.web.address: ":80"
    entryPoints.websecure.address: ":443"
    certificatesResolvers.letsencrypt.acme.email: "your-email@example.com"
    certificatesResolvers.letsencrypt.acme.storage: "/letsencrypt/acme.json"
    certificatesResolvers.letsencrypt.acme.httpChallenge.entryPoint: "web"
```

### .github/workflows/deploy.yml (선택)

```yaml
name: Deploy

on:
  push:
    branches: [main]
  workflow_dispatch:

jobs:
  deploy:
    runs-on: ubuntu-latest
    if: github.ref == 'refs/heads/main'
    needs: [test]  # ci.yml의 test job 통과 후 실행

    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Set up Ruby
        uses: ruby/setup-ruby@v1
        with:
          ruby-version: .ruby-version
          bundler-cache: true

      - name: Set up Docker Buildx
        uses: docker/setup-buildx-action@v3

      - name: Deploy with Kamal
        run: |
          gem install kamal
          kamal deploy
        env:
          KAMAL_REGISTRY_PASSWORD: ${{ secrets.KAMAL_REGISTRY_PASSWORD }}
          RAILS_MASTER_KEY: ${{ secrets.RAILS_MASTER_KEY }}
```

### 완료 기준

```bash
# 로컬에서 CI 시뮬레이션
bin/ci

# GitHub에 푸시 후 Actions 탭에서 워크플로우 실행 확인
git push origin main
```

### Commit

```bash
git add .
git commit -m "ci: add github actions for test, security, and lint"
```

---

## Phase 0 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 0.1 | Rails 프로젝트 생성 | ⬜ |
| 0.2 | 개발 환경 설정 | ⬜ |
| 0.3 | Claude Code 설정 | ⬜ |
| 0.4 | 테스트 환경 설정 | ⬜ |
| 0.5 | CI/CD 설정 | ⬜ |

---

## 개발 플로우 요약

```
┌─────────────────────────────────────────────────────────────┐
│                      Local Development                       │
├─────────────────────────────────────────────────────────────┤
│  1. bin/dev                    # 개발 서버 시작              │
│  2. 코드 작성                                                │
│  3. bin/rails test             # 테스트                      │
│  4. git commit                 # 커밋                        │
└──────────────────────────┬──────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                        GitHub                                │
├─────────────────────────────────────────────────────────────┤
│  5. git push / PR 생성                                       │
│  6. GitHub Actions 자동 실행                                 │
│     - 테스트                                                 │
│     - 보안 스캔 (Brakeman)                                   │
│     - 린트 (Rubocop)                                         │
│  7. PR 리뷰 & Squash Merge                                   │
└──────────────────────────┬──────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│                      Production                              │
├─────────────────────────────────────────────────────────────┤
│  8. Kamal 배포 (수동 또는 자동)                              │
│     kamal deploy                                             │
└─────────────────────────────────────────────────────────────┘
```

---

## 다음 단계

Phase 0 완료 후 → [Phase 1: Authentication](./phase-01-authentication.md) 진행
