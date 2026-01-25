# Tiger Uppercut

Roaming Tiger Hostel 내부 운영 시스템

## Rails Development

### 프로젝트 Setup
- 새 프로젝트 또는 clone 후: `bin/setup` 사용 (db:prepare 포함)
- DB만 리셋: `bin/rails db:reset`

### 자주 사용하는 명령어
- `bin/dev` - 개발 서버 시작 (foreman)
- `bin/rails db:migrate` - 마이그레이션 실행
- `bin/rails test` - 테스트 실행

### Commit 전 필수 체크
- `bin/rubocop` - lint 통과 확인
- `bin/rails test` - 테스트 통과 확인
