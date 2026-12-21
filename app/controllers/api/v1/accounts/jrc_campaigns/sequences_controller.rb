class Api::V1::Accounts::JrcCampaigns::SequencesController < Api::V1::Accounts::JrcCampaigns::BaseController
  rescue_from ArgumentError, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique, KeyError do |error|
    detail = error.is_a?(ActiveRecord::RecordNotUnique) ? 'Sequência já cadastrada.' : error.message
    render json: { errors: [detail] }, status: :unprocessable_entity
  end

  def index
    render json: sequences.order(id: :desc).map { |sequence| serialize(sequence) }
  end

  def nico
    sequence = sequences.find(params[:id])
    enabled = params.require(:enabled)
    raise ArgumentError, 'Escolha ativar ou desativar o NICO.' unless [true, false].include?(enabled)

    sequence.with_lock do
      sequence.update!(settings: sequence.settings.merge('nico' => enabled))
    end
    render json: serialize(sequence)
  end

  def create
    data = params.require(:sequence)
    sequence = sequences.new(name: data.require(:name).strip, inbox: Current.account.inboxes.find(data.require(:inbox_id)),
                             list: Current.account.jrc_campaign_sanitized_lists.find(data.require(:list_id)),
                             settings: settings_params(data), offers: offers_params(data))
    JrcCampaigns::SequenceBuilder.new(sequence, Current.user).save!
    render json: serialize(sequence), status: :created
  end

  def complete
    sequence = sequences.find(params[:id])
    sequence.with_lock do
      complete_offer(sequence)
      JrcCampaigns::SequenceBuilder.new(sequence, Current.user).save!
    end
    render json: serialize(sequence)
  end

  private

  def settings_params(data)
    fields = [:name, :language, :asset] + (1..10).map { |i| "v#{i}" }
    data.require(:settings).permit(:time, :minutes, :benefit, :nico, invite: fields, open: fields, last: fields, live: fields).to_h
  end

  def offers_params(data)
    offers = data.require(:offers)
    raise ArgumentError, 'Calendário inválido.' unless offers.is_a?(Array) && offers.size.between?(1, 60)

    offers.map { |row| offer_params(row) }
  end

  def complete_offer(sequence)
    index = Integer(params.require(:index).to_s, 10)
    raise ArgumentError, 'Oferta inválida.' unless index.between?(0, sequence.offers.size - 1)

    previous = sequence.offers.fetch(index)
    raise ArgumentError, 'Oferta já preparada.' if previous['product'].present? && previous['url'].present?

    sequence.offers[index] = offer_params(params.require(:offer))
  end

  def offer_params(row)
    row.permit(:date, :start, :end, :product, :url, :price, :original, :live, :instagram).to_h.transform_values { |v| v.to_s.strip }
  end

  def sequences
    JrcCampaigns::Sequence.where(account: Current.account)
  end

  def stage_json(stage)
    stage.as_json(only: %i[id name scheduled_at status last_error]).merge(
      deadline: stage.metadata['expires_at'], phase: stage.metadata['phase'], index: stage.metadata['offer_index'],
      expired: stage.sequence_expired?, approval_valid: stage.approval_valid?, reviewed: stage.review_snapshot.to_h.fetch('recipients', []).size
    )
  end

  def serialize(sequence)
    stages = sequence.campaigns.order(:scheduled_at).map { |stage| stage_json(stage) }
    sequence.as_json(only: %i[id name settings offers inbox_id list_id]).merge(
      stages: stages, interests: sequence.interested(0...sequence.offers.size).pluck(:offer_index, :phone),
      stops: sequence.responses.where(kind: 'stop').pluck(:phone)
    )
  end
end
