module Whatsapp::Providers::CloudAttachments
  private

  def voice_message?(type, attachment)
    type == 'audio' && attachment.meta&.dig('is_voice_message') && attachment.file.content_type == 'audio/ogg'
  end

  # Marcel gem may re-detect OGG/Opus files as audio/opus after ActiveStorage
  # blob attachment, but WhatsApp Cloud API requires audio/ogg content type
  # for voice messages. Normalize so the download URL serves the correct
  # Content-Type header. No-op when the frontend already uploads as audio/ogg.
  def normalize_opus_content_type(attachment)
    return unless attachment.file.attached?

    blob = attachment.file.blob
    return unless blob.content_type == 'audio/opus'

    return if blob.update(content_type: 'audio/ogg')

    Rails.logger.error("Failed to normalize blob #{blob.id} content_type from audio/opus to audio/ogg")
  end

  def build_attachment_content(type, attachment, message)
    protected_blob = attachment.file.attached? && JrcServiceDesk::ProtectedBlobAccess.new(blob: attachment.file.blob, user: nil).protected?
    if protected_blob
      media_id = upload_protected_media(attachment, message)
      return unless media_id

      type_content = { 'id' => media_id }
    else
      type_content = { 'link' => attachment.download_url }
    end
    type_content['caption'] = message.outgoing_content unless %w[audio sticker].include?(type)
    type_content['filename'] = attachment.file.filename if type == 'document'
    type_content['voice'] = true if voice_message?(type, attachment)
    type_content
  end

  # Meta's native /media multipart contract keeps protected bytes out of bearer
  # storage URLs. Ordinary attachments retain the existing link transport.
  def upload_protected_media(attachment, message)
    return protected_upload_failed(message) unless upload_allowed?(message)

    JrcServiceDesk::OutboundAttachments.authorize_message!(message)
    blob = attachment.file.blob
    response = post_protected_blob(blob)
    result = JSON.parse(response.body) if response.success?
    media_id = result['id'] if result.is_a?(Hash)
    return media_id if media_id.is_a?(String) && media_id.present?

    protected_upload_failed(message)
  rescue Pundit::NotAuthorizedError, Faraday::Error, JSON::ParserError, ActiveStorage::FileNotFoundError, ActiveStorage::IntegrityError
    protected_upload_failed(message)
  end

  def upload_allowed?(message)
    !message.private? && (message.outgoing? || message.template?)
  end

  def post_protected_blob(blob)
    blob.open do |file|
      connection = Faraday.new(request: { open_timeout: 10, timeout: 30 }) { |client| client.request :multipart }
      connection.post("#{phone_id_path}/media", {
                        messaging_product: 'whatsapp', type: blob.content_type,
                        file: Faraday::Multipart::FilePart.new(file, blob.content_type, blob.filename.to_s)
                      }) do |request|
        request.headers['Authorization'] = api_headers.fetch('Authorization')
      end
    end
  end

  def protected_upload_failed(message)
    error = 'Protected Service Desk media upload failed or access was revoked; check the channel before retrying'
    message.update!(status: :failed, external_error: error)
    nil
  end
end
