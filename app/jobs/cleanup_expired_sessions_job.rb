# app/jobs/cleanup_expired_sessions_job.rb
class CleanupExpiredSessionsJob < ApplicationJob
  queue_as :default

  def perform
    deleted_count = Session.expired.delete_all
    Rails.logger.info "[CleanupExpiredSessionsJob] Deleted #{deleted_count} expired sessions"
  end
end
