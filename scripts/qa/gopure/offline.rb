# frozen_string_literal: true

raise unless ENV['GOPURE_FIXTURE'] == 'offline' && %w[gopure_image_smoke campaign_recovery_gopure_test].include?(ENV.fetch('POSTGRES_DATABASE'))

module QaGraph
  def self.template
    { 'name' => 'approved', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'MARKETING',
      'quality_score' => { 'score' => 'GREEN' }, 'components' => [{ 'type' => 'BODY', 'text' => 'Convite de teste' }] }
  end

  def get(url, *args, **kwargs)
    return super unless URI(url).host == 'graph.facebook.com'

    data = case URI(url).path.split('/').last
           when '80801'
             { 'quality_rating' => %w[RED YELLOW GREEN].fetch(Redis::Alfred.incr('qa_reading') - 1, 'GREEN'), 'status' => 'CONNECTED' }
           when '6601'
             { 'whatsapp_business_manager_messaging_limit' => 'TIER_2K' }
           when 'message_templates'
             { 'data' => [QaGraph.template, QaGraph.template.merge('name' => 'legacy', 'status' => 'PAUSED', 'quality_score' => 'RED'),
                          QaGraph.template.merge('name' => 'offer_v2', 'quality_score' => 'UNKNOWN')] }
           else
             raise 'Unexpected Graph query'
           end
    Struct.new(:code, :parsed_response, :headers).new(200, data, {})
  end
end
require 'httparty'
HTTParty.singleton_class.prepend(QaGraph)
