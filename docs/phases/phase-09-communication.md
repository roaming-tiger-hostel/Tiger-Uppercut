# Phase 9: Communication Module (Tiger Purr)

## 1. 개요

### 1.1 목표
AI 기반 게스트/직원 커뮤니케이션 자동화. 컨설팅 루프 방식의 HITL(Human-in-the-Loop) 시스템 구현.

### 1.2 의존성
- Phase 4 (예약 기본)
- Phase 5 (예약 고급)

### 1.3 핵심 차별점
HITL 진입 시 호스트가 직접 답변을 작성하지 않고, **AI와 함께 답변을 설계**
- 호스트는 문장을 쓰지 않고 의사결정만
- AI가 컨텍스트를 파악하고 최소한의 입력으로 방향만 제시
- 호스트 스타일이 자연스럽게 학습됨

---

## 2. 데이터 모델

### 2.1 conversations 테이블

```ruby
# db/migrate/xxx_create_conversations.rb
class CreateConversations < ActiveRecord::Migration[7.1]
  def change
    create_table :conversations do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.references :booking, foreign_key: true
      t.string :guest_identifier, null: false  # 이메일 또는 전화번호
      t.integer :channel, null: false, default: 0  # enum
      t.integer :status, null: false, default: 0   # enum

      t.timestamps
    end

    add_index :conversations, [:hotel_id, :guest_identifier]
    add_index :conversations, :status
  end
end
```

### 2.2 messages 테이블

```ruby
# db/migrate/xxx_create_messages.rb
class CreateMessages < ActiveRecord::Migration[7.1]
  def change
    create_table :messages do |t|
      t.references :conversation, null: false, foreign_key: true
      t.integer :role, null: false  # enum: guest/host/system
      t.text :content, null: false
      t.datetime :sent_at, null: false
      t.boolean :is_auto_reply, null: false, default: false

      t.timestamps
    end

    add_index :messages, [:conversation_id, :sent_at]
  end
end
```

### 2.3 qa_examples 테이블

```ruby
# db/migrate/xxx_create_qa_examples.rb
class CreateQaExamples < ActiveRecord::Migration[7.1]
  def change
    create_table :qa_examples do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.string :category, null: false  # checkin, facility, nearby, etc.
      t.text :question, null: false
      t.text :answer, null: false
      t.json :directions  # 호스트 지시 이력
      t.integer :source, null: false, default: 0  # enum: approved/edited/auto

      t.timestamps
    end

    add_index :qa_examples, [:hotel_id, :category]
  end
end
```

### 2.4 hostel_info 테이블

```ruby
# db/migrate/xxx_create_hostel_info.rb
class CreateHostelInfo < ActiveRecord::Migration[7.1]
  def change
    create_table :hostel_info do |t|
      t.references :hotel, null: false, foreign_key: true, type: :uuid
      t.string :info_type, null: false  # basic, nearby, policy, style
      t.json :content, null: false

      t.timestamps
    end

    add_index :hostel_info, [:hotel_id, :info_type], unique: true
  end
end
```

### 2.5 consulting_sessions 테이블

```ruby
# db/migrate/xxx_create_consulting_sessions.rb
class CreateConsultingSessions < ActiveRecord::Migration[7.1]
  def change
    create_table :consulting_sessions do |t|
      t.references :conversation, null: false, foreign_key: true
      t.references :message, null: false, foreign_key: true  # 트리거 메시지
      t.integer :status, null: false, default: 0  # enum
      t.json :briefing
      t.json :suggestions  # AI 제안들
      t.json :directions   # 호스트 지시 이력
      t.text :final_response
      t.references :handled_by, foreign_key: { to_table: :users }

      t.timestamps
    end
  end
end
```

---

## 3. Model 구현

### 3.1 Conversation Model

```ruby
# app/models/conversation.rb
class Conversation < ApplicationRecord
  belongs_to :hotel
  belongs_to :booking, optional: true
  has_many :messages, dependent: :destroy
  has_many :consulting_sessions, dependent: :destroy

  enum channel: { channex: 0, whatsapp: 1, kakao: 2, email: 3 }
  enum status: { active: 0, archived: 1 }

  validates :guest_identifier, presence: true

  scope :active_conversations, -> { where(status: :active) }
  scope :needing_attention, -> { joins(:consulting_sessions).where(consulting_sessions: { status: :pending }) }

  def last_message
    messages.order(sent_at: :desc).first
  end

  def guest_name
    booking&.guest_name || guest_identifier
  end
end
```

### 3.2 Message Model

```ruby
# app/models/message.rb
class Message < ApplicationRecord
  belongs_to :conversation

  enum role: { guest: 0, host: 1, system: 2 }

  validates :content, presence: true
  validates :sent_at, presence: true

  scope :chronological, -> { order(sent_at: :asc) }

  after_create :process_guest_message, if: :guest?

  private

  def process_guest_message
    Communication::MessageProcessor.new(message: self).call_async
  end
end
```

### 3.3 QaExample Model

```ruby
# app/models/qa_example.rb
class QaExample < ApplicationRecord
  belongs_to :hotel

  enum source: { approved: 0, edited: 1, auto: 2 }

  CATEGORIES = %w[checkin checkout facility nearby transport policy payment general].freeze

  validates :category, presence: true, inclusion: { in: CATEGORIES }
  validates :question, presence: true
  validates :answer, presence: true

  scope :by_category, ->(cat) { where(category: cat) }

  # 유사도 검색 (간단한 키워드 매칭)
  def self.similar_to(query, limit: 5)
    keywords = extract_keywords(query)
    return none if keywords.empty?

    # 키워드 매칭 쿼리
    where_clause = keywords.map { |k| "question LIKE ?" }.join(' OR ')
    where(where_clause, *keywords.map { |k| "%#{k}%" })
      .limit(limit)
  end

  def self.extract_keywords(text)
    # 불용어 제거 후 키워드 추출
    stopwords = %w[이 그 저 은 는 이 가 을 를 의 에 에서 으로 로]
    text.split(/\s+/).reject { |w| stopwords.include?(w) || w.length < 2 }
  end
end
```

### 3.4 ConsultingSession Model

```ruby
# app/models/consulting_session.rb
class ConsultingSession < ApplicationRecord
  belongs_to :conversation
  belongs_to :message  # 트리거가 된 게스트 메시지
  belongs_to :handled_by, class_name: 'User', optional: true

  enum status: {
    pending: 0,      # HITL 대기
    briefing: 1,     # 브리핑 중
    suggesting: 2,   # 제안 생성 중
    directing: 3,    # 호스트 지시 대기
    approved: 4,     # 승인됨
    cancelled: 5     # 취소됨
  }

  def add_direction(input)
    self.directions ||= []
    self.directions << { input: input, timestamp: Time.current.iso8601 }
    save!
  end
end
```

---

## 4. 자동화 레벨 (L0~L3)

| 레벨 | 설명 | 조건 |
|------|------|------|
| **L0** | 모든 메시지 호스트 확인 | 초기 상태 |
| **L1** | 단순 팩트만 자동 | 체크인 시간 등 (HostelInfo 기반) |
| **L2** | 유사 QA 자동 응답 | 3개 이상 유사 예시 축적 |
| **L3** | 대부분 자동, 예외만 HITL | 충분한 데이터 축적 + 높은 신뢰도 |

---

## 5. 핵심 서비스

### 5.1 메시지 처리 서비스

```ruby
# app/services/communication/message_processor.rb
module Communication
  class MessageProcessor
    AUTO_THRESHOLD = 3  # 자동 응답을 위한 최소 유사 QA 수

    def initialize(message:)
      @message = message
      @conversation = message.conversation
      @hotel = @conversation.hotel
    end

    def call
      similar_qas = QaExample.where(hotel: @hotel).similar_to(@message.content)

      if similar_qas.count >= AUTO_THRESHOLD
        # 자동 응답
        response = generate_auto_response(similar_qas)
        send_response(response, auto: true)
      else
        # HITL 진입
        create_consulting_session
      end
    end

    def call_async
      MessageProcessorJob.perform_later(@message.id)
    end

    private

    def generate_auto_response(similar_qas)
      context = build_context
      AiClient.generate_response(
        context: context,
        similar_qas: similar_qas,
        mode: :auto
      )
    end

    def create_consulting_session
      ConsultingSession.create!(
        conversation: @conversation,
        message: @message,
        status: :pending
      )
      # 호스트에게 알림
      NotificationService.notify_host(@hotel, @conversation)
    end

    def send_response(content, auto: false)
      @conversation.messages.create!(
        role: :host,
        content: content,
        sent_at: Time.current,
        is_auto_reply: auto
      )
      # 외부 채널로 발송
      ChannelDispatcher.send(@conversation, content)
    end

    def build_context
      {
        hotel_info: @hotel.hostel_info.pluck(:info_type, :content).to_h,
        booking: @conversation.booking&.attributes,
        conversation_history: @conversation.messages.chronological.last(10).map(&:attributes)
      }
    end
  end
end
```

### 5.2 컨설팅 세션 서비스

```ruby
# app/services/communication/consulting_service.rb
module Communication
  class ConsultingService
    def initialize(session:, user:)
      @session = session
      @user = user
      @conversation = session.conversation
      @hotel = @conversation.hotel
    end

    # 브리핑 생성
    def brief
      context = build_full_context

      briefing = AiClient.generate_briefing(context)

      @session.update!(
        status: :briefing,
        briefing: briefing,
        handled_by: @user
      )

      briefing
    end

    # 답변 제안 생성
    def suggest
      context = build_full_context
      context[:briefing] = @session.briefing

      suggestions = AiClient.generate_suggestions(context)

      @session.update!(
        status: :suggesting,
        suggestions: suggestions
      )

      suggestions
    end

    # 호스트 지시 처리
    def direct(input)
      @session.add_direction(input)

      context = build_full_context
      context[:previous_suggestions] = @session.suggestions
      context[:directions] = @session.directions

      revised = AiClient.revise_response(context, input)

      @session.update!(
        status: :directing,
        suggestions: @session.suggestions + [revised]
      )

      revised
    end

    # 최종 승인
    def approve(response_content)
      # 메시지 발송
      message = @conversation.messages.create!(
        role: :host,
        content: response_content,
        sent_at: Time.current,
        is_auto_reply: false
      )

      # 세션 완료
      @session.update!(
        status: :approved,
        final_response: response_content
      )

      # QA 저장
      save_as_qa_example(response_content)

      # 외부 채널 발송
      ChannelDispatcher.send(@conversation, response_content)

      message
    end

    private

    def build_full_context
      {
        hotel_info: @hotel.hostel_info.pluck(:info_type, :content).to_h,
        booking: @conversation.booking&.attributes,
        conversation_history: @conversation.messages.chronological.map(&:attributes),
        trigger_message: @session.message.content,
        similar_qas: find_similar_qas
      }
    end

    def find_similar_qas
      QaExample.where(hotel: @hotel)
               .similar_to(@session.message.content, limit: 5)
               .map { |qa| { question: qa.question, answer: qa.answer } }
    end

    def save_as_qa_example
      QaExample.create!(
        hotel: @hotel,
        category: determine_category,
        question: @session.message.content,
        answer: @session.final_response,
        directions: @session.directions,
        source: :approved
      )
    end

    def determine_category
      # AI로 카테고리 분류 또는 기본값
      AiClient.classify_category(@session.message.content) || 'general'
    end
  end
end
```

### 5.3 AI 클라이언트

```ruby
# app/services/communication/ai_client.rb
module Communication
  class AiClient
    def self.generate_briefing(context)
      prompt = build_briefing_prompt(context)
      call_llm(prompt, max_tokens: 500)
    end

    def self.generate_suggestions(context)
      prompt = build_suggestions_prompt(context)
      response = call_llm(prompt, max_tokens: 1000)
      parse_suggestions(response)
    end

    def self.revise_response(context, direction)
      prompt = build_revision_prompt(context, direction)
      call_llm(prompt, max_tokens: 500)
    end

    def self.generate_response(context:, similar_qas:, mode:)
      prompt = build_auto_response_prompt(context, similar_qas)
      call_llm(prompt, max_tokens: 500)
    end

    def self.classify_category(text)
      prompt = "Classify this hostel guest message into one of: #{QaExample::CATEGORIES.join(', ')}\n\nMessage: #{text}\n\nCategory:"
      call_llm(prompt, max_tokens: 20).strip.downcase
    end

    private

    def self.call_llm(prompt, max_tokens:)
      # Claude API 또는 OpenAI API 호출
      client = Anthropic::Client.new
      response = client.messages(
        model: 'claude-3-haiku-20240307',
        max_tokens: max_tokens,
        messages: [{ role: 'user', content: prompt }]
      )
      response.dig('content', 0, 'text')
    end

    def self.build_briefing_prompt(context)
      <<~PROMPT
        당신은 호스텔 응대 AI입니다. 호스트에게 상황을 브리핑해주세요.

        [호스텔 정보]
        #{context[:hotel_info].to_json}

        [예약 정보]
        #{context[:booking]&.to_json || '없음'}

        [대화 내역]
        #{context[:conversation_history].map { |m| "#{m['role']}: #{m['content']}" }.join("\n")}

        [게스트 질문]
        #{context[:trigger_message]}

        브리핑 형식:
        1. 게스트가 묻는 것: (핵심 요약)
        2. 관련 정보: (호스텔 정보에서 관련 부분)
        3. 고려사항: (답변 시 주의할 점)
      PROMPT
    end

    def self.build_suggestions_prompt(context)
      <<~PROMPT
        당신은 호스텔 응대 AI입니다. 답변 초안 2개를 제안해주세요.

        [브리핑]
        #{context[:briefing]}

        [유사 QA 예시]
        #{context[:similar_qas].map { |qa| "Q: #{qa[:question]}\nA: #{qa[:answer]}" }.join("\n\n")}

        형식:
        [A안]
        (답변 내용)

        [B안]
        (답변 내용)
      PROMPT
    end

    def self.build_revision_prompt(context, direction)
      <<~PROMPT
        호스트가 다음과 같이 지시했습니다: "#{direction}"

        이전 제안:
        #{context[:previous_suggestions].last}

        지시를 반영하여 답변을 수정해주세요.
      PROMPT
    end

    def self.parse_suggestions(response)
      # [A안], [B안] 파싱
      suggestions = response.split(/\[.\안\]/).map(&:strip).reject(&:empty?)
      suggestions.map { |s| { content: s } }
    end
  end
end
```

---

## 6. API 엔드포인트

### 6.1 대화 관리

#### GET /conversations
대화 목록

**Query Parameters**:
- `status`: active/archived
- `needs_attention`: true (HITL 대기 중인 것만)

---

#### GET /conversations/:id
대화 상세 (메시지 포함)

---

#### POST /conversations/:id/messages
메시지 발송

---

### 6.2 컨설팅 세션

#### GET /conversations/:id/consulting
현재 컨설팅 세션 조회

---

#### POST /conversations/:id/consulting/brief
브리핑 요청

---

#### POST /conversations/:id/consulting/suggest
제안 생성 요청

---

#### POST /conversations/:id/consulting/direct
호스트 지시

**Request Body**:
```json
{
  "direction": "톤 더 친근하게"
}
```

---

#### POST /conversations/:id/consulting/approve
최종 승인

**Request Body**:
```json
{
  "response": "최종 답변 내용"
}
```

---

### 6.3 QA 관리

#### GET /qa_examples
QA 목록

#### POST /qa_examples
QA 추가

#### PATCH /qa_examples/:id
QA 수정

#### DELETE /qa_examples/:id
QA 삭제

---

### 6.4 호스텔 정보

#### GET /hostel_info
호스텔 정보 조회

#### PATCH /hostel_info
호스텔 정보 수정

**Request Body**:
```json
{
  "hostel_info": {
    "basic": {
      "address": "서울시 마포구...",
      "check_in_time": "15:00",
      "check_out_time": "11:00",
      "wifi_password": "guest1234"
    },
    "nearby": {
      "convenience_store": "1분 거리 CU",
      "subway": "홍대입구역 3번 출구 5분"
    }
  }
}
```

---

## 7. 컨트롤러 구현

```ruby
# app/controllers/conversations_controller.rb
class ConversationsController < ApplicationController
  before_action :set_conversation, except: [:index]

  def index
    @conversations = current_hotel.conversations.includes(:messages)

    @conversations = @conversations.active_conversations if params[:status] == 'active'
    @conversations = @conversations.needing_attention if params[:needs_attention]

    @conversations = @conversations.order(updated_at: :desc)
  end

  def show
    @messages = @conversation.messages.chronological
    @current_session = @conversation.consulting_sessions.pending.first
  end

  private

  def set_conversation
    @conversation = current_hotel.conversations.find(params[:id])
  end
end
```

```ruby
# app/controllers/consulting_sessions_controller.rb
class ConsultingSessionsController < ApplicationController
  before_action :set_conversation
  before_action :set_session

  def show
    render json: {
      status: @session.status,
      briefing: @session.briefing,
      suggestions: @session.suggestions,
      directions: @session.directions
    }
  end

  def brief
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    briefing = service.brief
    render json: { briefing: briefing }
  end

  def suggest
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    suggestions = service.suggest
    render json: { suggestions: suggestions }
  end

  def direct
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    revised = service.direct(params[:direction])
    render json: { revised: revised }
  end

  def approve
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    message = service.approve(params[:response])
    render json: { success: true, message_id: message.id }
  end

  private

  def set_conversation
    @conversation = current_hotel.conversations.find(params[:conversation_id])
  end

  def set_session
    @session = @conversation.consulting_sessions.find_by!(status: [:pending, :briefing, :suggesting, :directing])
  end
end
```

---

## 8. 뷰 컴포넌트

### 8.1 대화 목록

```erb
<div class="conversations-list">
  <% @conversations.each do |conv| %>
    <div class="conversation-card <%= 'needs-attention' if conv.consulting_sessions.pending.any? %>">
      <div class="guest-info">
        <strong><%= conv.guest_name %></strong>
        <span class="channel"><%= conv.channel %></span>
      </div>
      <div class="last-message">
        <%= truncate(conv.last_message&.content, length: 50) %>
      </div>
      <div class="meta">
        <%= time_ago_in_words(conv.updated_at) %> 전
      </div>
    </div>
  <% end %>
</div>
```

### 8.2 컨설팅 루프 UI

```erb
<div class="consulting-ui" data-controller="consulting">
  <!-- 브리핑 -->
  <div class="briefing-section" data-consulting-target="briefing">
    <h3>상황 브리핑</h3>
    <div class="briefing-content"></div>
  </div>

  <!-- 제안 -->
  <div class="suggestions-section" data-consulting-target="suggestions">
    <h3>답변 제안</h3>
    <div class="suggestion-cards"></div>
  </div>

  <!-- 호스트 입력 -->
  <div class="direction-input">
    <input type="text" placeholder="지시를 입력하세요 (예: 톤 더 친근하게, 환불 안됨 추가)"
           data-consulting-target="input"
           data-action="keypress->consulting#handleKeypress">
    <button data-action="consulting#sendDirection">보내기</button>
  </div>

  <!-- 최종 승인 -->
  <div class="approval-section">
    <textarea data-consulting-target="finalResponse"></textarea>
    <button data-action="consulting#approve" class="btn-primary">승인 및 발송</button>
  </div>
</div>
```

---

## 9. 선제적 메시지

```ruby
# app/services/communication/proactive_messenger.rb
module Communication
  class ProactiveMessenger
    TRIGGERS = {
      booking_confirmed: {
        delay: 0,
        template: :welcome_message
      },
      day_before_checkin: {
        delay: -1.day,
        template: :checkin_reminder
      },
      checkin_morning: {
        delay: 0,
        time: '09:00',
        template: :arrival_confirmation
      },
      checkout_day: {
        delay: 0,
        time: '08:00',
        template: :checkout_reminder
      },
      after_checkout: {
        delay: 1.day,
        template: :thank_you
      }
    }.freeze

    def self.schedule_for_booking(booking)
      TRIGGERS.each do |trigger, config|
        scheduled_time = calculate_time(booking, trigger, config)
        next if scheduled_time < Time.current

        ProactiveMessageJob.set(wait_until: scheduled_time)
                          .perform_later(booking.id, trigger.to_s)
      end
    end

    def self.send_message(booking, trigger)
      template = TRIGGERS[trigger.to_sym][:template]
      content = render_template(template, booking)

      conversation = find_or_create_conversation(booking)
      conversation.messages.create!(
        role: :host,
        content: content,
        sent_at: Time.current,
        is_auto_reply: true
      )
    end
  end
end
```

---

## 10. 완료 조건 (Checklist)

- [ ] conversations 테이블 마이그레이션
- [ ] messages 테이블 마이그레이션
- [ ] qa_examples 테이블 마이그레이션
- [ ] hostel_info 테이블 마이그레이션
- [ ] consulting_sessions 테이블 마이그레이션
- [ ] Conversation 모델 구현
- [ ] Message 모델 구현
- [ ] QaExample 모델 구현
- [ ] ConsultingSession 모델 구현
- [ ] MessageProcessor 서비스 구현
- [ ] ConsultingService 서비스 구현
- [ ] AiClient 구현 (Claude/OpenAI 연동)
- [ ] 대화 목록 UI 구현
- [ ] 컨설팅 루프 UI 구현
- [ ] QA 관리 UI 구현
- [ ] 호스텔 정보 설정 UI 구현
- [ ] 컨설팅 루프 전체 플로우 동작 확인
- [ ] 유사 QA 3개 이상 시 자동 응답 동작 확인
- [ ] Few-shot 기반 스타일 학습 확인
- [ ] 선제적 메시지 스케줄링 확인
- [ ] 모든 테스트 케이스 통과

---

## 11. 다음 Phase 연결

Phase 9 완료 후:
- Phase 10에서 커뮤니케이션 통계 대시보드에 통합
