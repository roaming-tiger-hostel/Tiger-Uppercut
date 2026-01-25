# Phase 9: Communication Module (Tiger Purr) - 5 Steps

> AI 기반 게스트/직원 커뮤니케이션 자동화, 컨설팅 루프 방식의 HITL(Human-in-the-Loop) 시스템 구현

## Step 9.1: Database Schema
**Branch**: `feat/phase-9-step-1-db`

### 작업 내용
- [ ] conversations 테이블 생성
- [ ] messages 테이블 생성
- [ ] qa_examples 테이블 생성
- [ ] hostel_info 테이블 생성
- [ ] consulting_sessions 테이블 생성

### 마이그레이션

```ruby
# db/migrate/xxx_create_conversations.rb
class CreateConversations < ActiveRecord::Migration[8.0]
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

```ruby
# db/migrate/xxx_create_messages.rb
class CreateMessages < ActiveRecord::Migration[8.0]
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

```ruby
# db/migrate/xxx_create_qa_examples.rb
class CreateQaExamples < ActiveRecord::Migration[8.0]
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

```ruby
# db/migrate/xxx_create_hostel_info.rb
class CreateHostelInfo < ActiveRecord::Migration[8.0]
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

```ruby
# db/migrate/xxx_create_consulting_sessions.rb
class CreateConsultingSessions < ActiveRecord::Migration[8.0]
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

### 필드 상세

#### conversations 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `hotel_id` | uuid | FK, NOT NULL | 호텔 FK |
| `booking_id` | bigint | FK, nullable | 연결된 예약 FK |
| `guest_identifier` | string | NOT NULL | 게스트 식별자 (이메일/전화) |
| `channel` | integer(enum) | NOT NULL, default: 0 | 0=channex, 1=whatsapp, 2=kakao, 3=email |
| `status` | integer(enum) | NOT NULL, default: 0 | 0=active, 1=archived |

#### messages 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `conversation_id` | bigint | FK, NOT NULL | 대화 FK |
| `role` | integer(enum) | NOT NULL | 0=guest, 1=host, 2=system |
| `content` | text | NOT NULL | 메시지 내용 |
| `sent_at` | datetime | NOT NULL | 발송 시각 |
| `is_auto_reply` | boolean | NOT NULL, default: false | 자동 응답 여부 |

#### qa_examples 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `hotel_id` | uuid | FK, NOT NULL | 호텔 FK |
| `category` | string | NOT NULL | 카테고리 (checkin, facility 등) |
| `question` | text | NOT NULL | 질문 |
| `answer` | text | NOT NULL | 답변 |
| `directions` | json | nullable | 호스트 지시 이력 |
| `source` | integer(enum) | NOT NULL, default: 0 | 0=approved, 1=edited, 2=auto |

#### consulting_sessions 필드
| 필드 | 타입 | 제약조건 | 설명 |
|------|------|----------|------|
| `conversation_id` | bigint | FK, NOT NULL | 대화 FK |
| `message_id` | bigint | FK, NOT NULL | 트리거 메시지 FK |
| `status` | integer(enum) | NOT NULL, default: 0 | 0=pending, 1=briefing, 2=suggesting, 3=directing, 4=approved, 5=cancelled |
| `briefing` | json | nullable | 브리핑 내용 |
| `suggestions` | json | nullable | AI 제안 목록 |
| `directions` | json | nullable | 호스트 지시 이력 |
| `final_response` | text | nullable | 최종 응답 |
| `handled_by` | bigint | FK, nullable | 처리 담당자 |

### 완료 기준
```bash
bin/rails db:migrate
bin/rails db:migrate:status  # 모든 마이그레이션 확인
```

### Commit Message
```
feat: create communication module database schema
```

---

## Step 9.2: Models
**Branch**: `feat/phase-9-step-2-models`

### 작업 내용
- [ ] Conversation 모델 구현
- [ ] Message 모델 구현
- [ ] QaExample 모델 구현
- [ ] HostelInfo 모델 구현
- [ ] ConsultingSession 모델 구현
- [ ] Hotel 연관관계 추가

### Conversation Model

```ruby
# app/models/conversation.rb
class Conversation < ApplicationRecord
  belongs_to :hotel
  belongs_to :booking, optional: true
  has_many :messages, dependent: :destroy
  has_many :consulting_sessions, dependent: :destroy

  enum :channel, { channex: 0, whatsapp: 1, kakao: 2, email: 3 }
  enum :status, { active: 0, archived: 1 }

  validates :guest_identifier, presence: true

  scope :active_conversations, -> { where(status: :active) }
  scope :needing_attention, -> {
    joins(:consulting_sessions)
      .where(consulting_sessions: { status: [:pending, :briefing, :suggesting, :directing] })
      .distinct
  }

  def last_message
    messages.order(sent_at: :desc).first
  end

  def guest_name
    booking&.guest_name || guest_identifier
  end

  def has_pending_session?
    consulting_sessions.where(status: [:pending, :briefing, :suggesting, :directing]).exists?
  end
end
```

### Message Model

```ruby
# app/models/message.rb
class Message < ApplicationRecord
  belongs_to :conversation
  has_one :consulting_session, dependent: :nullify

  enum :role, { guest: 0, host: 1, system: 2 }

  validates :content, presence: true
  validates :sent_at, presence: true

  scope :chronological, -> { order(sent_at: :asc) }
  scope :recent, -> { order(sent_at: :desc) }

  after_create :process_guest_message, if: :guest?

  private

  def process_guest_message
    MessageProcessorJob.perform_later(id)
  end
end
```

### QaExample Model

```ruby
# app/models/qa_example.rb
class QaExample < ApplicationRecord
  belongs_to :hotel

  enum :source, { approved: 0, edited: 1, auto: 2 }

  CATEGORIES = %w[checkin checkout facility nearby transport policy payment general].freeze

  validates :category, presence: true, inclusion: { in: CATEGORIES }
  validates :question, presence: true
  validates :answer, presence: true

  scope :by_category, ->(cat) { where(category: cat) }

  # 유사도 검색 (키워드 매칭)
  def self.similar_to(query, limit: 5)
    keywords = extract_keywords(query)
    return none if keywords.empty?

    where_clause = keywords.map { |_k| "question LIKE ?" }.join(' OR ')
    where(where_clause, *keywords.map { |k| "%#{k}%" })
      .limit(limit)
  end

  def self.extract_keywords(text)
    stopwords = %w[이 그 저 은 는 이 가 을 를 의 에 에서 으로 로 a the is are what where when how]
    text.to_s.split(/\s+/).reject { |w| stopwords.include?(w.downcase) || w.length < 2 }
  end
end
```

### HostelInfo Model

```ruby
# app/models/hostel_info.rb
class HostelInfo < ApplicationRecord
  self.table_name = 'hostel_info'

  belongs_to :hotel

  INFO_TYPES = %w[basic nearby policy style].freeze

  validates :info_type, presence: true, inclusion: { in: INFO_TYPES }
  validates :info_type, uniqueness: { scope: :hotel_id }
  validates :content, presence: true

  scope :by_type, ->(type) { find_by(info_type: type) }

  def self.all_info_for(hotel)
    where(hotel: hotel).pluck(:info_type, :content).to_h
  end
end
```

### ConsultingSession Model

```ruby
# app/models/consulting_session.rb
class ConsultingSession < ApplicationRecord
  belongs_to :conversation
  belongs_to :message  # 트리거가 된 게스트 메시지
  belongs_to :handled_by, class_name: 'User', optional: true

  enum :status, {
    pending: 0,      # HITL 대기
    briefing: 1,     # 브리핑 중
    suggesting: 2,   # 제안 생성 중
    directing: 3,    # 호스트 지시 대기
    approved: 4,     # 승인됨
    cancelled: 5     # 취소됨
  }

  scope :active_sessions, -> { where(status: [:pending, :briefing, :suggesting, :directing]) }
  scope :completed, -> { where(status: [:approved, :cancelled]) }

  def add_direction(input)
    self.directions ||= []
    self.directions << { input: input, timestamp: Time.current.iso8601 }
    save!
  end

  def add_suggestion(content)
    self.suggestions ||= []
    self.suggestions << { content: content, created_at: Time.current.iso8601 }
    save!
  end

  def latest_suggestion
    suggestions&.last&.dig('content')
  end
end
```

### Hotel 연관관계 추가

```ruby
# app/models/hotel.rb 추가
has_many :conversations, dependent: :destroy
has_many :qa_examples, dependent: :destroy
has_many :hostel_info, dependent: :destroy
```

### 완료 기준
```bash
bin/rails test test/models/conversation_test.rb
bin/rails test test/models/message_test.rb
bin/rails test test/models/qa_example_test.rb
bin/rails test test/models/consulting_session_test.rb
```

### Commit Message
```
feat: implement communication models with HITL support
```

---

## Step 9.3: Controllers/Services
**Branch**: `feat/phase-9-step-3-controllers`

### 작업 내용
- [ ] Communication::MessageProcessor 서비스 구현
- [ ] Communication::ConsultingService 서비스 구현
- [ ] Communication::AiClient 서비스 구현
- [ ] ConversationsController 구현
- [ ] ConsultingSessionsController 구현
- [ ] QaExamplesController 구현
- [ ] 라우팅 설정

### Communication::MessageProcessor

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
        { success: true, auto: true }
      else
        # HITL 진입
        session = create_consulting_session
        notify_host
        { success: true, auto: false, session_id: session.id }
      end
    end

    private

    def generate_auto_response(similar_qas)
      context = build_context
      AiClient.generate_response(
        context: context,
        similar_qas: similar_qas.map { |qa| { question: qa.question, answer: qa.answer } },
        mode: :auto
      )
    end

    def create_consulting_session
      ConsultingSession.create!(
        conversation: @conversation,
        message: @message,
        status: :pending
      )
    end

    def send_response(content, auto: false)
      @conversation.messages.create!(
        role: :host,
        content: content,
        sent_at: Time.current,
        is_auto_reply: auto
      )
      # 외부 채널로 발송
      ChannelDispatcher.send(@conversation, content) if defined?(ChannelDispatcher)
    end

    def notify_host
      # 알림 발송 (향후 구현)
      Rails.logger.info "HITL needed for conversation #{@conversation.id}"
    end

    def build_context
      {
        hotel_info: HostelInfo.all_info_for(@hotel),
        booking: @conversation.booking&.attributes,
        conversation_history: @conversation.messages.chronological.last(10).map(&:attributes)
      }
    end
  end
end
```

### Communication::ConsultingService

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

      @session.add_suggestion(revised)
      @session.update!(status: :directing)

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
      ChannelDispatcher.send(@conversation, response_content) if defined?(ChannelDispatcher)

      message
    end

    # 세션 취소
    def cancel
      @session.update!(status: :cancelled)
    end

    private

    def build_full_context
      {
        hotel_info: HostelInfo.all_info_for(@hotel),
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

    def save_as_qa_example(response_content)
      QaExample.create!(
        hotel: @hotel,
        category: determine_category,
        question: @session.message.content,
        answer: response_content,
        directions: @session.directions,
        source: :approved
      )
    end

    def determine_category
      AiClient.classify_category(@session.message.content) || 'general'
    end
  end
end
```

### Communication::AiClient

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
      result = call_llm(prompt, max_tokens: 20)
      category = result.to_s.strip.downcase
      QaExample::CATEGORIES.include?(category) ? category : 'general'
    end

    private

    def self.call_llm(prompt, max_tokens:)
      # Claude API 호출 (anthropic gem 사용)
      if Rails.env.test?
        return "Test response for: #{prompt.first(50)}..."
      end

      client = Anthropic::Client.new(api_key: Rails.application.credentials.anthropic_api_key)
      response = client.messages(
        model: 'claude-3-haiku-20240307',
        max_tokens: max_tokens,
        messages: [{ role: 'user', content: prompt }]
      )
      response.dig('content', 0, 'text')
    rescue => e
      Rails.logger.error "AI Client error: #{e.message}"
      nil
    end

    def self.build_briefing_prompt(context)
      <<~PROMPT
        당신은 호스텔 응대 AI입니다. 호스트에게 상황을 브리핑해주세요.

        [호스텔 정보]
        #{context[:hotel_info].to_json}

        [예약 정보]
        #{context[:booking]&.to_json || '없음'}

        [대화 내역]
        #{format_conversation_history(context[:conversation_history])}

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
        #{format_similar_qas(context[:similar_qas])}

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
        #{context[:previous_suggestions]&.last&.dig('content')}

        지시를 반영하여 답변을 수정해주세요.
      PROMPT
    end

    def self.build_auto_response_prompt(context, similar_qas)
      <<~PROMPT
        당신은 호스텔 응대 AI입니다. 게스트 질문에 자연스럽게 답변해주세요.

        [호스텔 정보]
        #{context[:hotel_info].to_json}

        [유사 QA 예시]
        #{format_similar_qas(similar_qas)}

        [게스트 질문]
        #{context[:conversation_history]&.last&.dig('content')}

        친절하고 간결하게 답변해주세요.
      PROMPT
    end

    def self.format_conversation_history(history)
      return '없음' if history.blank?
      history.map { |m| "#{m['role']}: #{m['content']}" }.join("\n")
    end

    def self.format_similar_qas(qas)
      return '없음' if qas.blank?
      qas.map { |qa| "Q: #{qa[:question]}\nA: #{qa[:answer]}" }.join("\n\n")
    end

    def self.parse_suggestions(response)
      return [] if response.blank?
      suggestions = response.split(/\[.\안\]/).map(&:strip).reject(&:empty?)
      suggestions.map { |s| { content: s, created_at: Time.current.iso8601 } }
    end
  end
end
```

### ConversationsController

```ruby
# app/controllers/conversations_controller.rb
class ConversationsController < ApplicationController
  include HotelAuthorization
  before_action :set_conversation, except: [:index]

  def index
    @conversations = current_hotel.conversations
                                  .includes(:messages, :booking)
                                  .order(updated_at: :desc)

    @conversations = @conversations.active_conversations if params[:status] == 'active'
    @conversations = @conversations.needing_attention if params[:needs_attention] == 'true'

    respond_to do |format|
      format.html
      format.json { render json: conversations_json(@conversations) }
    end
  end

  def show
    @messages = @conversation.messages.chronological
    @current_session = @conversation.consulting_sessions.active_sessions.first

    respond_to do |format|
      format.html
      format.json { render json: conversation_detail_json }
    end
  end

  def create_message
    @message = @conversation.messages.build(message_params)
    @message.role = :host
    @message.sent_at = Time.current

    if @message.save
      respond_to do |format|
        format.html { redirect_to @conversation, notice: "메시지가 발송되었습니다" }
        format.json { render json: @message }
      end
    else
      respond_to do |format|
        format.html { redirect_to @conversation, alert: @message.errors.full_messages.join(', ') }
        format.json { render json: { errors: @message.errors }, status: :unprocessable_entity }
      end
    end
  end

  def archive
    @conversation.update!(status: :archived)
    redirect_to conversations_path, notice: "대화가 보관되었습니다"
  end

  private

  def set_conversation
    @conversation = current_hotel.conversations.find(params[:id])
  end

  def message_params
    params.require(:message).permit(:content)
  end

  def conversations_json(conversations)
    {
      conversations: conversations.map do |c|
        {
          id: c.id,
          guest_name: c.guest_name,
          channel: c.channel,
          status: c.status,
          last_message: c.last_message&.content&.truncate(50),
          needs_attention: c.has_pending_session?,
          updated_at: c.updated_at
        }
      end
    }
  end

  def conversation_detail_json
    {
      conversation: {
        id: @conversation.id,
        guest_name: @conversation.guest_name,
        channel: @conversation.channel,
        status: @conversation.status,
        booking: @conversation.booking&.attributes
      },
      messages: @messages.map { |m| message_json(m) },
      current_session: @current_session&.attributes
    }
  end

  def message_json(message)
    {
      id: message.id,
      role: message.role,
      content: message.content,
      sent_at: message.sent_at,
      is_auto_reply: message.is_auto_reply
    }
  end
end
```

### ConsultingSessionsController

```ruby
# app/controllers/consulting_sessions_controller.rb
class ConsultingSessionsController < ApplicationController
  include HotelAuthorization
  before_action :set_conversation
  before_action :set_session

  def show
    render json: {
      session: {
        id: @session.id,
        status: @session.status,
        briefing: @session.briefing,
        suggestions: @session.suggestions,
        directions: @session.directions,
        trigger_message: @session.message.content
      }
    }
  end

  def brief
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    briefing = service.brief

    render json: { briefing: briefing, status: @session.status }
  end

  def suggest
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    suggestions = service.suggest

    render json: { suggestions: suggestions, status: @session.status }
  end

  def direct
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    revised = service.direct(params[:direction])

    render json: { revised: revised, status: @session.status }
  end

  def approve
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    message = service.approve(params[:response])

    render json: { success: true, message_id: message.id }
  end

  def cancel
    service = Communication::ConsultingService.new(session: @session, user: current_user)
    service.cancel

    render json: { success: true }
  end

  private

  def set_conversation
    @conversation = current_hotel.conversations.find(params[:conversation_id])
  end

  def set_session
    @session = @conversation.consulting_sessions.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    @session = @conversation.consulting_sessions.active_sessions.first!
  end
end
```

### QaExamplesController

```ruby
# app/controllers/qa_examples_controller.rb
class QaExamplesController < ApplicationController
  include HotelAuthorization
  before_action :set_qa_example, only: [:show, :edit, :update, :destroy]

  def index
    @qa_examples = current_hotel.qa_examples.order(category: :asc, created_at: :desc)
    @qa_examples = @qa_examples.by_category(params[:category]) if params[:category].present?

    respond_to do |format|
      format.html
      format.json { render json: @qa_examples }
    end
  end

  def show
  end

  def new
    @qa_example = current_hotel.qa_examples.build
  end

  def create
    @qa_example = current_hotel.qa_examples.build(qa_example_params)
    @qa_example.source = :edited

    if @qa_example.save
      redirect_to qa_examples_path, notice: "QA가 추가되었습니다"
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @qa_example.update(qa_example_params)
      redirect_to qa_examples_path, notice: "QA가 수정되었습니다"
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @qa_example.destroy
    redirect_to qa_examples_path, notice: "QA가 삭제되었습니다"
  end

  private

  def set_qa_example
    @qa_example = current_hotel.qa_examples.find(params[:id])
  end

  def qa_example_params
    params.require(:qa_example).permit(:category, :question, :answer)
  end
end
```

### 라우팅

```ruby
# config/routes.rb 추가
resources :conversations do
  member do
    post :create_message
    post :archive
  end

  resource :consulting_session, only: [:show] do
    post :brief
    post :suggest
    post :direct
    post :approve
    post :cancel
  end
end

resources :qa_examples

resources :hostel_info, only: [:index, :update]
```

### 완료 기준
```bash
bin/rails routes | grep conversation
bin/rails routes | grep qa_example
bin/rails test test/controllers/conversations_controller_test.rb
bin/rails test test/services/communication/
```

### Commit Message
```
feat: implement communication services and controllers with HITL flow
```

---

## Step 9.4: Views
**Branch**: `feat/phase-9-step-4-views`

### 작업 내용
- [ ] 대화 목록 UI
- [ ] 대화 상세 UI (채팅 스타일)
- [ ] 컨설팅 루프 UI
- [ ] QA 관리 UI
- [ ] Stimulus 컨트롤러

### 대화 목록 뷰

```erb
<!-- app/views/conversations/index.html.erb -->
<div class="conversations-page">
  <h1>게스트 대화</h1>

  <!-- 필터 -->
  <div class="filters mb-4 flex gap-4">
    <%= link_to "전체", conversations_path,
                class: "btn #{params[:status].blank? && params[:needs_attention].blank? ? 'btn-primary' : 'btn-secondary'}" %>
    <%= link_to "활성", conversations_path(status: 'active'),
                class: "btn #{params[:status] == 'active' ? 'btn-primary' : 'btn-secondary'}" %>
    <%= link_to "응답 필요", conversations_path(needs_attention: true),
                class: "btn #{params[:needs_attention] == 'true' ? 'btn-primary' : 'btn-secondary'}" %>
  </div>

  <!-- 대화 목록 -->
  <div class="conversations-list">
    <% @conversations.each do |conv| %>
      <%= link_to conversation_path(conv), class: "block" do %>
        <div class="conversation-card p-4 border rounded mb-2 hover:bg-gray-50
                    <%= 'border-l-4 border-l-yellow-500' if conv.has_pending_session? %>">
          <div class="flex justify-between items-start">
            <div>
              <strong class="text-lg"><%= conv.guest_name %></strong>
              <span class="ml-2 px-2 py-1 text-xs rounded bg-gray-100"><%= conv.channel %></span>
              <% if conv.has_pending_session? %>
                <span class="ml-2 px-2 py-1 text-xs rounded bg-yellow-100 text-yellow-800">응답 필요</span>
              <% end %>
            </div>
            <span class="text-sm text-gray-500"><%= time_ago_in_words(conv.updated_at) %> 전</span>
          </div>
          <p class="mt-2 text-gray-600 truncate">
            <%= conv.last_message&.content&.truncate(80) || '메시지 없음' %>
          </p>
        </div>
      <% end %>
    <% end %>

    <% if @conversations.empty? %>
      <p class="text-gray-500 text-center py-8">대화가 없습니다</p>
    <% end %>
  </div>
</div>
```

### 대화 상세 뷰

```erb
<!-- app/views/conversations/show.html.erb -->
<div class="conversation-detail" data-controller="conversation">
  <div class="flex justify-between items-center mb-4">
    <div>
      <h1><%= @conversation.guest_name %></h1>
      <p class="text-gray-500">
        <%= @conversation.channel %> |
        <% if @conversation.booking %>
          예약: <%= @conversation.booking.check_in_date %> ~ <%= @conversation.booking.check_out_date %>
        <% else %>
          예약 연결 없음
        <% end %>
      </p>
    </div>
    <div class="flex gap-2">
      <%= button_to "보관", archive_conversation_path(@conversation),
                    method: :post, class: "btn btn-secondary" %>
    </div>
  </div>

  <div class="flex gap-4">
    <!-- 채팅 영역 -->
    <div class="chat-area flex-1 border rounded">
      <div class="messages-container h-96 overflow-y-auto p-4" data-conversation-target="messages">
        <% @messages.each do |message| %>
          <div class="message mb-4 <%= message.guest? ? 'text-left' : 'text-right' %>">
            <div class="inline-block max-w-md px-4 py-2 rounded-lg
                        <%= message.guest? ? 'bg-gray-100' : 'bg-blue-500 text-white' %>">
              <p><%= message.content %></p>
              <span class="text-xs <%= message.guest? ? 'text-gray-500' : 'text-blue-100' %>">
                <%= message.sent_at.strftime('%H:%M') %>
                <%= '(자동)' if message.is_auto_reply %>
              </span>
            </div>
          </div>
        <% end %>
      </div>

      <!-- 입력 영역 (컨설팅 세션 없을 때만) -->
      <% unless @current_session %>
        <div class="message-input p-4 border-t">
          <%= form_with url: create_message_conversation_path(@conversation), method: :post do |f| %>
            <div class="flex gap-2">
              <%= f.text_area :content, rows: 2, class: "flex-1 rounded border-gray-300",
                              placeholder: "메시지 입력..." %>
              <%= f.submit "발송", class: "btn btn-primary" %>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>

    <!-- 컨설팅 패널 (세션 있을 때) -->
    <% if @current_session %>
      <div class="consulting-panel w-96 border rounded p-4" data-controller="consulting"
           data-consulting-session-id-value="<%= @current_session.id %>"
           data-consulting-conversation-id-value="<%= @conversation.id %>">
        <%= render 'consulting_panel', session: @current_session %>
      </div>
    <% end %>
  </div>
</div>
```

### 컨설팅 패널 파셜

```erb
<!-- app/views/conversations/_consulting_panel.html.erb -->
<div class="consulting-ui">
  <h3 class="font-bold mb-4">AI 컨설팅</h3>

  <!-- 트리거 메시지 -->
  <div class="trigger-message p-3 bg-yellow-50 rounded mb-4">
    <p class="text-sm text-gray-600">게스트 질문:</p>
    <p class="font-medium"><%= session.message.content %></p>
  </div>

  <!-- 브리핑 섹션 -->
  <div class="briefing-section mb-4" data-consulting-target="briefingSection">
    <% if session.briefing.present? %>
      <h4 class="font-medium mb-2">상황 브리핑</h4>
      <div class="p-3 bg-gray-50 rounded text-sm">
        <%= simple_format(session.briefing.is_a?(String) ? session.briefing : session.briefing.to_json) %>
      </div>
    <% else %>
      <button data-action="consulting#brief" class="btn btn-secondary w-full">
        브리핑 요청
      </button>
    <% end %>
  </div>

  <!-- 제안 섹션 -->
  <div class="suggestions-section mb-4" data-consulting-target="suggestionsSection">
    <% if session.suggestions.present? %>
      <h4 class="font-medium mb-2">답변 제안</h4>
      <% session.suggestions.each_with_index do |suggestion, index| %>
        <div class="suggestion-card p-3 border rounded mb-2 cursor-pointer hover:bg-blue-50"
             data-action="click->consulting#selectSuggestion"
             data-suggestion="<%= suggestion['content'] %>">
          <p class="text-sm"><%= suggestion['content'] %></p>
        </div>
      <% end %>
    <% elsif session.briefing.present? %>
      <button data-action="consulting#suggest" class="btn btn-secondary w-full">
        제안 생성
      </button>
    <% end %>
  </div>

  <!-- 호스트 지시 입력 -->
  <div class="direction-input mb-4">
    <input type="text" data-consulting-target="directionInput"
           class="w-full rounded border-gray-300 mb-2"
           placeholder="지시 입력 (예: 톤 더 친근하게, 환불 안됨 추가)">
    <button data-action="consulting#sendDirection" class="btn btn-secondary w-full">
      지시 보내기
    </button>
  </div>

  <!-- 최종 응답 영역 -->
  <div class="final-response mb-4">
    <h4 class="font-medium mb-2">최종 응답</h4>
    <textarea data-consulting-target="finalResponse" rows="4"
              class="w-full rounded border-gray-300"><%= session.latest_suggestion %></textarea>
  </div>

  <!-- 액션 버튼 -->
  <div class="actions flex gap-2">
    <button data-action="consulting#approve" class="btn btn-primary flex-1">
      승인 및 발송
    </button>
    <button data-action="consulting#cancel" class="btn btn-secondary">
      취소
    </button>
  </div>
</div>
```

### Consulting Stimulus Controller

```javascript
// app/javascript/controllers/consulting_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["briefingSection", "suggestionsSection", "directionInput", "finalResponse"]
  static values = {
    sessionId: Number,
    conversationId: Number
  }

  async brief() {
    const response = await this.postAction('brief')
    if (response.briefing) {
      this.briefingSectionTarget.innerHTML = `
        <h4 class="font-medium mb-2">상황 브리핑</h4>
        <div class="p-3 bg-gray-50 rounded text-sm">${response.briefing}</div>
      `
    }
  }

  async suggest() {
    const response = await this.postAction('suggest')
    if (response.suggestions) {
      this.renderSuggestions(response.suggestions)
    }
  }

  async sendDirection() {
    const direction = this.directionInputTarget.value
    if (!direction) return

    const response = await this.postAction('direct', { direction })
    if (response.revised) {
      this.finalResponseTarget.value = response.revised
    }
    this.directionInputTarget.value = ''
  }

  async approve() {
    const response = this.finalResponseTarget.value
    if (!response) {
      alert('응답 내용을 입력해주세요')
      return
    }

    const result = await this.postAction('approve', { response })
    if (result.success) {
      window.location.reload()
    }
  }

  async cancel() {
    if (!confirm('컨설팅 세션을 취소하시겠습니까?')) return

    const result = await this.postAction('cancel')
    if (result.success) {
      window.location.reload()
    }
  }

  selectSuggestion(event) {
    const suggestion = event.currentTarget.dataset.suggestion
    this.finalResponseTarget.value = suggestion
  }

  renderSuggestions(suggestions) {
    let html = '<h4 class="font-medium mb-2">답변 제안</h4>'
    suggestions.forEach((s, i) => {
      html += `
        <div class="suggestion-card p-3 border rounded mb-2 cursor-pointer hover:bg-blue-50"
             data-action="click->consulting#selectSuggestion"
             data-suggestion="${this.escapeHtml(s.content)}">
          <p class="text-sm">${this.escapeHtml(s.content)}</p>
        </div>
      `
    })
    this.suggestionsSectionTarget.innerHTML = html
  }

  async postAction(action, data = {}) {
    const url = `/conversations/${this.conversationIdValue}/consulting_session/${action}`
    const response = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-CSRF-Token': document.querySelector('[name="csrf-token"]').content
      },
      body: JSON.stringify(data)
    })
    return response.json()
  }

  escapeHtml(text) {
    const div = document.createElement('div')
    div.textContent = text
    return div.innerHTML
  }
}
```

### QA 관리 뷰

```erb
<!-- app/views/qa_examples/index.html.erb -->
<div class="qa-examples-page">
  <div class="flex justify-between items-center mb-4">
    <h1>QA 관리</h1>
    <%= link_to "새 QA 추가", new_qa_example_path, class: "btn btn-primary" %>
  </div>

  <!-- 카테고리 필터 -->
  <div class="filters mb-4 flex flex-wrap gap-2">
    <%= link_to "전체", qa_examples_path,
                class: "btn #{params[:category].blank? ? 'btn-primary' : 'btn-secondary'}" %>
    <% QaExample::CATEGORIES.each do |cat| %>
      <%= link_to cat, qa_examples_path(category: cat),
                  class: "btn #{params[:category] == cat ? 'btn-primary' : 'btn-secondary'}" %>
    <% end %>
  </div>

  <!-- QA 목록 -->
  <div class="qa-list">
    <% @qa_examples.group_by(&:category).each do |category, examples| %>
      <div class="category-section mb-6">
        <h2 class="text-lg font-bold mb-2 capitalize"><%= category %></h2>

        <% examples.each do |qa| %>
          <div class="qa-card p-4 border rounded mb-2">
            <div class="flex justify-between items-start">
              <div class="flex-1">
                <p class="font-medium">Q: <%= qa.question %></p>
                <p class="text-gray-600 mt-1">A: <%= qa.answer.truncate(100) %></p>
              </div>
              <div class="flex gap-2 ml-4">
                <span class="px-2 py-1 text-xs rounded
                            <%= qa.approved? ? 'bg-green-100 text-green-800' :
                                qa.edited? ? 'bg-blue-100 text-blue-800' :
                                'bg-gray-100' %>">
                  <%= qa.source %>
                </span>
                <%= link_to "수정", edit_qa_example_path(qa), class: "text-blue-600 text-sm" %>
                <%= button_to "삭제", qa_example_path(qa), method: :delete,
                              class: "text-red-600 text-sm",
                              data: { confirm: "정말 삭제하시겠습니까?" } %>
              </div>
            </div>
          </div>
        <% end %>
      </div>
    <% end %>

    <% if @qa_examples.empty? %>
      <p class="text-gray-500 text-center py-8">QA가 없습니다</p>
    <% end %>
  </div>
</div>
```

### 완료 기준
```bash
bin/rails server
# /conversations 접속 확인
# /conversations/:id 접속 확인 (컨설팅 패널 동작)
# /qa_examples 접속 확인
```

### Commit Message
```
feat: implement conversation and consulting UI with Stimulus controllers
```

---

## Step 9.5: Tests & Background Jobs
**Branch**: `feat/phase-9-step-5-tests`

### 작업 내용
- [ ] Conversation/Message 모델 테스트
- [ ] ConsultingSession 모델 테스트
- [ ] MessageProcessor 서비스 테스트
- [ ] ConsultingService 서비스 테스트
- [ ] MessageProcessorJob 구현
- [ ] Fixtures 추가

### MessageProcessorJob

```ruby
# app/jobs/message_processor_job.rb
class MessageProcessorJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    Communication::MessageProcessor.new(message: message).call
  rescue ActiveRecord::RecordNotFound
    Rails.logger.warn "Message #{message_id} not found for processing"
  end
end
```

### Conversation 모델 테스트

```ruby
# test/models/conversation_test.rb
require "test_helper"

class ConversationTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:roaming_tiger)
  end

  test "valid conversation" do
    conv = Conversation.new(
      hotel: @hotel,
      guest_identifier: "guest@example.com",
      channel: :email,
      status: :active
    )
    assert conv.valid?
  end

  test "requires guest_identifier" do
    conv = Conversation.new(hotel: @hotel)
    assert_not conv.valid?
    assert_includes conv.errors[:guest_identifier], "can't be blank"
  end

  test "last_message returns most recent" do
    conv = Conversation.create!(
      hotel: @hotel,
      guest_identifier: "test@example.com"
    )

    conv.messages.create!(role: :guest, content: "First", sent_at: 1.hour.ago)
    last = conv.messages.create!(role: :guest, content: "Second", sent_at: Time.current)

    assert_equal last, conv.last_message
  end

  test "has_pending_session returns true when session pending" do
    conv = Conversation.create!(
      hotel: @hotel,
      guest_identifier: "test@example.com"
    )
    msg = conv.messages.create!(role: :guest, content: "Help", sent_at: Time.current)

    assert_not conv.has_pending_session?

    ConsultingSession.create!(conversation: conv, message: msg, status: :pending)

    assert conv.has_pending_session?
  end

  test "needing_attention scope" do
    conv1 = Conversation.create!(hotel: @hotel, guest_identifier: "a@test.com")
    msg1 = conv1.messages.create!(role: :guest, content: "Help", sent_at: Time.current)
    ConsultingSession.create!(conversation: conv1, message: msg1, status: :pending)

    conv2 = Conversation.create!(hotel: @hotel, guest_identifier: "b@test.com")

    results = @hotel.conversations.needing_attention
    assert_includes results, conv1
    assert_not_includes results, conv2
  end
end
```

### ConsultingSession 모델 테스트

```ruby
# test/models/consulting_session_test.rb
require "test_helper"

class ConsultingSessionTest < ActiveSupport::TestCase
  setup do
    @hotel = hotels(:roaming_tiger)
    @conversation = Conversation.create!(
      hotel: @hotel,
      guest_identifier: "test@example.com"
    )
    @message = @conversation.messages.create!(
      role: :guest,
      content: "체크인 시간이 몇시인가요?",
      sent_at: Time.current
    )
  end

  test "valid consulting session" do
    session = ConsultingSession.new(
      conversation: @conversation,
      message: @message,
      status: :pending
    )
    assert session.valid?
  end

  test "add_direction appends to directions array" do
    session = ConsultingSession.create!(
      conversation: @conversation,
      message: @message,
      status: :pending
    )

    session.add_direction("톤 더 친근하게")
    session.add_direction("환불 정책 추가")

    assert_equal 2, session.directions.size
    assert_equal "톤 더 친근하게", session.directions.first['input']
  end

  test "add_suggestion appends to suggestions array" do
    session = ConsultingSession.create!(
      conversation: @conversation,
      message: @message,
      status: :pending
    )

    session.add_suggestion("체크인은 15시부터입니다.")
    session.add_suggestion("체크인 시간은 오후 3시입니다.")

    assert_equal 2, session.suggestions.size
  end

  test "latest_suggestion returns last suggestion content" do
    session = ConsultingSession.create!(
      conversation: @conversation,
      message: @message,
      status: :pending,
      suggestions: [
        { 'content' => 'First', 'created_at' => 1.minute.ago },
        { 'content' => 'Second', 'created_at' => Time.current }
      ]
    )

    assert_equal 'Second', session.latest_suggestion
  end

  test "status transitions" do
    session = ConsultingSession.create!(
      conversation: @conversation,
      message: @message,
      status: :pending
    )

    assert session.pending?
    session.update!(status: :briefing)
    assert session.briefing?
    session.update!(status: :suggesting)
    assert session.suggesting?
    session.update!(status: :approved)
    assert session.approved?
  end
end
```

### MessageProcessor 테스트

```ruby
# test/services/communication/message_processor_test.rb
require "test_helper"

module Communication
  class MessageProcessorTest < ActiveSupport::TestCase
    setup do
      @hotel = hotels(:roaming_tiger)
      @conversation = Conversation.create!(
        hotel: @hotel,
        guest_identifier: "guest@example.com"
      )
      @message = @conversation.messages.create!(
        role: :guest,
        content: "체크인 시간이 몇시인가요?",
        sent_at: Time.current
      )
    end

    test "creates consulting session when no similar QAs" do
      result = MessageProcessor.new(message: @message).call

      assert_not result[:auto]
      assert ConsultingSession.exists?(conversation: @conversation, message: @message)
    end

    test "auto-responds when enough similar QAs exist" do
      # 유사 QA 3개 이상 생성
      3.times do |i|
        QaExample.create!(
          hotel: @hotel,
          category: 'checkin',
          question: "체크인 시간 #{i}",
          answer: "체크인은 15시부터입니다.",
          source: :approved
        )
      end

      result = MessageProcessor.new(message: @message).call

      assert result[:auto]
      assert @conversation.messages.where(role: :host, is_auto_reply: true).exists?
    end
  end
end
```

### ConsultingService 테스트

```ruby
# test/services/communication/consulting_service_test.rb
require "test_helper"

module Communication
  class ConsultingServiceTest < ActiveSupport::TestCase
    setup do
      @hotel = hotels(:roaming_tiger)
      @user = users(:owner)
      @conversation = Conversation.create!(
        hotel: @hotel,
        guest_identifier: "guest@example.com"
      )
      @message = @conversation.messages.create!(
        role: :guest,
        content: "체크인 시간이 몇시인가요?",
        sent_at: Time.current
      )
      @session = ConsultingSession.create!(
        conversation: @conversation,
        message: @message,
        status: :pending
      )
    end

    test "brief updates session with briefing" do
      service = ConsultingService.new(session: @session, user: @user)
      briefing = service.brief

      @session.reload
      assert @session.briefing?
      assert_not_nil @session.briefing
      assert_equal @user, @session.handled_by
    end

    test "suggest generates suggestions after briefing" do
      @session.update!(status: :briefing, briefing: "Test briefing")

      service = ConsultingService.new(session: @session, user: @user)
      suggestions = service.suggest

      @session.reload
      assert @session.suggesting?
      assert_not_nil @session.suggestions
    end

    test "direct adds direction and revised suggestion" do
      @session.update!(
        status: :suggesting,
        suggestions: [{ 'content' => 'Original', 'created_at' => Time.current.iso8601 }]
      )

      service = ConsultingService.new(session: @session, user: @user)
      revised = service.direct("톤 더 친근하게")

      @session.reload
      assert_equal 1, @session.directions.size
      assert @session.suggestions.size > 1
    end

    test "approve creates message and QA example" do
      @session.update!(status: :directing)

      service = ConsultingService.new(session: @session, user: @user)

      assert_difference ["Message.count", "QaExample.count"] do
        service.approve("체크인은 오후 3시부터입니다.")
      end

      @session.reload
      assert @session.approved?
      assert_equal "체크인은 오후 3시부터입니다.", @session.final_response
    end

    test "cancel updates session status" do
      service = ConsultingService.new(session: @session, user: @user)
      service.cancel

      @session.reload
      assert @session.cancelled?
    end
  end
end
```

### Fixtures

```yaml
# test/fixtures/conversations.yml
active_conversation:
  hotel: roaming_tiger
  guest_identifier: guest@example.com
  channel: 0  # channex
  status: 0  # active

archived_conversation:
  hotel: roaming_tiger
  guest_identifier: old@example.com
  channel: 3  # email
  status: 1  # archived
```

```yaml
# test/fixtures/messages.yml
guest_question:
  conversation: active_conversation
  role: 0  # guest
  content: "체크인 시간이 몇시인가요?"
  sent_at: <%= Time.current %>
  is_auto_reply: false

host_reply:
  conversation: active_conversation
  role: 1  # host
  content: "체크인은 오후 3시부터입니다."
  sent_at: <%= Time.current + 5.minutes %>
  is_auto_reply: false
```

```yaml
# test/fixtures/qa_examples.yml
checkin_time:
  hotel: roaming_tiger
  category: checkin
  question: "체크인 시간이 몇시인가요?"
  answer: "체크인은 오후 3시(15:00)부터입니다."
  source: 0  # approved

wifi_password:
  hotel: roaming_tiger
  category: facility
  question: "와이파이 비밀번호가 뭔가요?"
  answer: "와이파이 비밀번호는 guest1234입니다."
  source: 0  # approved
```

### 완료 기준
```bash
bin/rails test test/models/conversation_test.rb
bin/rails test test/models/consulting_session_test.rb
bin/rails test test/services/communication/
# 0 failures, 0 errors
```

### Commit Message
```
test: add communication module tests and background job
```

---

## Phase 9 완료 체크리스트

| Step | 내용 | 상태 |
|------|------|------|
| 9.1 | Database Schema | :white_large_square: |
| 9.2 | Models | :white_large_square: |
| 9.3 | Controllers/Services | :white_large_square: |
| 9.4 | Views | :white_large_square: |
| 9.5 | Tests & Background Jobs | :white_large_square: |

---

## 자동화 레벨 (L0~L3)

| 레벨 | 설명 | 조건 |
|------|------|------|
| **L0** | 모든 메시지 호스트 확인 | 초기 상태 |
| **L1** | 단순 팩트만 자동 | 체크인 시간 등 (HostelInfo 기반) |
| **L2** | 유사 QA 자동 응답 | 3개 이상 유사 예시 축적 |
| **L3** | 대부분 자동, 예외만 HITL | 충분한 데이터 축적 + 높은 신뢰도 |

---

## 다음 Phase 연결

Phase 9 완료 후:
- Phase 10에서 커뮤니케이션 통계 대시보드에 통합
