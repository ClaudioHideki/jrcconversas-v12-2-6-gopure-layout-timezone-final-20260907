require 'digest'

class JrcCampaigns::MetaStatusService
  STATUSES = %w[sent delivered read failed].freeze

  def self.record(inbox:, external_id:, status:, timestamp: nil, errors: nil)
    return false unless inbox.channel_type == 'Channel::Whatsapp'
    return false unless STATUSES.include?(status.to_s) && external_id.to_s.present?

    return false unless related?(inbox, external_id)

    sanitized = classification(errors)
    event = store_event(inbox, external_id, status, timestamp, sanitized)
    matched = apply(event)
    JrcCampaigns::MetaStatusReplayJob.set(wait: 30.seconds).perform_later(event.id, 0) if !matched && event.previously_new_record?
    matched
  end

  def self.store_event(inbox, external_id, status, timestamp, sanitized)
    occurred_at = timestamp.to_s.match?(/\A\d{1,12}\z/) ? Time.at(timestamp.to_i).utc : Time.current
    fingerprint = Digest::SHA256.hexdigest([external_id, status, timestamp, sanitized].to_json)
    JrcCampaigns::StatusEvent.create_or_find_by!(inbox: inbox, fingerprint: fingerprint) do |item|
      item.external_id = external_id
      item.status = status
      item.occurred_at = occurred_at
      item.provider_errors = sanitized
    end
  end

  def self.related?(inbox, external_id)
    [JrcCampaigns::Delivery, JrcCampaigns::TestDelivery].any? do |model|
      model.where(inbox: inbox).exists?(['external_id = ? OR status = ?', external_id, 'sending'])
    end
  end

  def self.classification(errors)
    Array.wrap(errors).filter_map do |error|
      next unless error.respond_to?(:to_h)

      fields = error.to_h.with_indifferent_access.slice(:code, :title, :message)
      fields[:title] ||= 'Recusa de marketing na Meta' if JrcCampaigns::MarketingRefusal.error(error)
      fields.transform_values { |value| value.to_s.first(300) }
    end
  end

  def self.replay(inbox:, external_id:)
    JrcCampaigns::StatusEvent.where(inbox: inbox, external_id: external_id, matched_at: nil).order(:occurred_at, :id).each { |event| apply(event) }
  end

  def self.apply(event)
    event.with_lock do
      next true if event.matched_at

      delivery = JrcCampaigns::Delivery.find_by(inbox_id: event.inbox_id, external_id: event.external_id)
      test = JrcCampaigns::TestDelivery.find_by(inbox_id: event.inbox_id, external_id: event.external_id)
      next false unless delivery || test

      if delivery
        JrcCampaigns::StatusTrackerService.call(external_id: event.external_id, status: event.status, errors: event.provider_errors,
                                                inbox: event.inbox)
      end
      update_test(test, event) if test
      event.update!(matched_at: Time.current)
      true
    end
  end

  def self.update_test(test, event)
    if event.status == 'failed' && JrcCampaigns::MarketingRefusal.error(event.provider_errors)
      JrcCampaigns::MarketingRefusal.record(event.inbox.account, test.phone_number)
    end
    test.with_lock do
      attrs = test_attributes(test, event)
      test.update!(attrs.merge(metadata: test.metadata.merge('provider_status' => event.status))) if attrs
    end
  end

  def self.test_attributes(test, event)
    case event.status
    when 'sent'
      test_sent(test, event)
    when 'delivered'
      { status: 'delivered', delivered_at: test.delivered_at || event.occurred_at } unless test.read_at
    when 'read'
      test_read(test, event)
    when 'failed'
      test_failure(test, event)
    end
  end

  def self.test_sent(test, event)
    { status: 'sent', sent_at: test.sent_at || event.occurred_at } unless [test.delivered_at, test.read_at, test.failed_at].any?
  end

  def self.test_read(test, event)
    { status: 'read', delivered_at: test.delivered_at || event.occurred_at, read_at: test.read_at || event.occurred_at }
  end

  def self.test_failure(test, event)
    return if test.delivered_at || test.read_at

    error = event.provider_errors.first.to_h
    { status: 'failed', failed_at: test.failed_at || event.occurred_at, error_code: error['code'], error_message: error['title'] || error['message'] }
  end
  private_class_method :update_test
end
