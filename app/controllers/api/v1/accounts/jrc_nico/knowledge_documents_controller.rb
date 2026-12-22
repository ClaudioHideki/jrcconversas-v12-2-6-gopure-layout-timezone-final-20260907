class Api::V1::Accounts::JrcNico::KnowledgeDocumentsController < Api::V1::Accounts::BaseController
  before_action :ensure_administrator
  before_action :set_document, except: [:index, :create]
  rescue_from ActiveRecord::RecordInvalid do |error|
    render json: { error: error.record.errors.full_messages.join(', ') }, status: :unprocessable_entity
  end
  rescue_from ActiveRecord::RecordNotUnique do
    conflict
  end

  def index
    render json: scope.order(updated_at: :desc).map { |document| snapshot(document) }
  end

  def create
    render json: snapshot(scope.create!(document_params.merge(author: Current.user))), status: :created
  end

  def update
    change do
      @document.update!(document_params.merge(approved_at: nil, approved_by: nil))
      render json: snapshot(@document)
    end
  end

  def replace
    change do
      next conflict unless @document.approved_at

      draft = scope.create!(document_params.merge(author: Current.user, previous_id: @document.id))
      render json: snapshot(draft), status: :created
    end
  end

  def approve
    change do
      next conflict unless params[:digest] == @document.digest && !@document.approved_at

      if @document.previous_id
        original = scope.lock.find(@document.previous_id)
        next conflict if original.archived_at || !original.approved_at

        original.update!(archived_at: Time.current)
      end
      @document.update!(approved_at: Time.current, approved_by: Current.user)
      render json: snapshot(@document)
    end
  end

  def toggle
    change do
      next conflict unless @document.approved_at && [true, false].include?(params[:enabled])

      @document.update!(disabled_at: params[:enabled] ? nil : Time.current)
      render json: snapshot(@document)
    end
  end

  def destroy
    change do
      row = @document
      loop do
        row.destroy!
        break unless row.approved_at && row.previous_id

        row = scope.lock.find(row.previous_id)
      end
      head :no_content
    end
  end

  private

  def change
    @document.with_lock do
      return_conflict = @document.archived_at || (action_name != 'toggle' && scope.exists?(previous_id: @document.id)) ||
                        (params.key?(:expected_digest) && params[:expected_digest] != @document.digest)
      return_conflict ? conflict : yield
    end
  end

  def conflict
    render json: { error: 'Documento alterado ou com substituição pendente. Atualize a lista.' }, status: :conflict
  end

  def scope
    JrcNico::KnowledgeDocument.where(account: Current.account)
  end

  def ensure_administrator
    return if Current.account_user&.administrator? && Current.account.custom_attributes['nico_enabled'] == true

    render json: { error: 'administrator_required' }, status: :forbidden
  end

  def set_document
    @document = scope.find(params[:id])
  end

  def document_params
    data = params.permit(:title, :body, :audience, :source_name, :expires_on, :campaign_answers)
    data[:customer_visible] = false
    data[:campaign_answers] = nil if data[:audience] == 'internal'
    data
  end

  def snapshot(document)
    expired = document.expires_on && document.expires_on < Time.current.in_time_zone('America/Sao_Paulo').to_date
    document.as_json(except: [:account_id]).merge(digest: document.digest, expired: expired)
  end
end
