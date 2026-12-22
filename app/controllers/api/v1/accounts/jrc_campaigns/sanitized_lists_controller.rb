class Api::V1::Accounts::JrcCampaigns::SanitizedListsController < Api::V1::Accounts::JrcCampaigns::BaseController
  before_action :set_list, only: [:show, :destroy]

  def index
    render json: Current.account.jrc_campaign_sanitized_lists.order(created_at: :desc).map { |list| serialize(list) }
  end

  def show
    render json: serialize(@list, include_entries: true)
  end

  def create
    return receive_batch if params[:batch].present?
    return render json: { errors: ['Limite de 10.000 contatos por lista.'] }, status: :unprocessable_entity if Array(params[:entries]).size > 10_000

    list = JrcCampaigns::Sanitizer.new(
      account: Current.account,
      user: Current.user,
      name: params.require(:name),
      entries: normalized_entries
    ).perform
    render json: serialize(list, include_entries: true), status: :created
  end

  def destroy
    @list.destroy!
    head :no_content
  end

  private

  def receive_batch
    batch = params.require(:batch).permit(:id, :offset, :total)
    upload = JrcCampaigns::ListImport.new(Current.account, Current.user, params.require(:name), batch)
    result = upload.receive(normalized_entries)
    return render json: result, status: :accepted if result.is_a?(Hash)

    render json: serialize(result, include_entries: true, limit: 50), status: :created
  rescue JrcCampaigns::ListImport::Invalid => e
    render json: { errors: [e.message] }, status: :unprocessable_entity
  end

  def set_list
    @list = Current.account.jrc_campaign_sanitized_lists.find(params[:id])
  end

  def normalized_entries
    Array(params[:entries]).map do |entry|
      entry.respond_to?(:permit) ? entry.permit!.to_h : entry
    end
  end

  def serialize(list, include_entries: false, limit: nil)
    payload = list.as_json(only: [:id, :name, :stats, :created_at])
    return payload unless include_entries

    payload.merge(entries: list.entries.order(:id).limit(limit).map do |entry|
      entry.as_json(only: [:id, :name, :phone_number, :normalized_phone, :email, :normalized_email, :status, :reason, :metadata])
    end)
  end
end
