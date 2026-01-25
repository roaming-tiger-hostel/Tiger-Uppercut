# CLAUDE.md

## 프로젝트 개요
Tiger Uppercut - 호스텔 PMS (Property Management System)
Roaming Tiger Hostel 내부 운영 시스템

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

## Git 워크플로우

### 새 작업 시작 전 필수 규칙
**중요: 모든 새 작업은 반드시 main 브랜치의 최신 상태에서 시작해야 합니다.**

```bash
git checkout main
git pull origin main
git checkout -b feat/새-브랜치-이름
```

### PR/Merge
- PR 전에 `git rebase main`으로 최신화
- Squash merge 사용 (PR당 1개 commit)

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
bin/setup                  # 프로젝트 초기 설정 (clone 후)
bin/rails db:migrate       # 마이그레이션 실행
bin/rails db:seed          # 시드 데이터 입력
bin/rails test             # 테스트 실행
bin/rails routes           # 라우트 확인
bin/rails console          # Rails 콘솔
```

## Phase 진행 상황
- [x] Phase 0: Project Setup (진행 중)
  - [x] Step 0.1: Rails 프로젝트 생성
  - [x] Step 0.2: 개발 환경 설정
  - [x] Step 0.3: Claude Code 설정
  - [ ] Step 0.4: 테스트 환경 설정
  - [ ] Step 0.5: CI/CD 설정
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
