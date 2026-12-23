class Api::V1::Accounts::JrcCampaigns::SequencesController < Api::V1::Accounts::JrcCampaigns::BaseController
  rescue_from ArgumentError, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique, KeyError do |error|
    detail = error.is_a?(ActiveRecord::RecordNotUnique) ? 'Sequência já cadastrada.' : error.message
    render json: { errors: [detail] }, status: :unprocessable_entity
  end

  def index
    return render json: import(params[:upload]).status if params[:upload]
    return render json: serialize(sequences.find(params[:sequence_id])) if params[:sequence_id]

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
    return receive_batch(sequence, data.require(:batch)) if data[:batch]

    JrcCampaigns::SequenceBuilder.new(sequence, Current.user).save!
    render json: serialize(sequence), status: :created
  end

  def complete
    sequence = sequences.find(params[:id])
    sequence.with_lock do
      complete_offer(sequence)
      JrcCampaigns::SequenceBuilder.new(sequence, Current.user).save!(only: Integer(params[:index].to_s, 10))
    end
    render json: serialize(sequence)
  end

  private

  def import(id)
    JrcCampaigns::SequenceImport.new(Current.account.id, Current.user.id, id)
  end

  def receive_batch(sequence, batch)
    raise ArgumentError, 'Lote inválido.' unless batch.is_a?(ActionController::Parameters)

    result = import(batch.require(:id)).receive(sequence, batch.require(:offset), batch.require(:total))
    render json: result, status: :accepted
  end

  def settings_params(data)
    fields = [:name, :language, :asset] + (1..10).map { |i| "v#{i}" }
    data.require(:settings).permit(:time, :minutes, :benefit, :nico, :whatsapp_api, invite: fields, open: fields, last: fields, live: fields).to_h
  end

  def offers_params(data)
    offers = data.require(:offers)
    raise ArgumentError, 'Informe entre 1 e 10.000 ofertas.' unless offers.is_a?(Array) && offers.size.between?(1, JrcCampaigns::Sequence::LIMIT)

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
    page, range = calendar_page(sequence)
    stages = sequence.campaigns.where("metadata ->> 'offer_index' IN (?)", range.map(&:to_s)).order(:scheduled_at).map { |stage| stage_json(stage) }
    sequence.as_json(only: %i[id name settings offers inbox_id list_id]).merge(
      page: page, stages: stages, interests: sequence.interested(range).pluck(:offer_index, :phone),
      stops: sequence.responses.where(kind: 'stop').pluck(:phone)
    )
  end

  def calendar_page(sequence)
    page = params[:page].to_i.clamp(0, (sequence.offers.length - 1) / 60)
    [page, (page * 60)...[(page * 60) + 60, sequence.offers.length].min]
  end
end
