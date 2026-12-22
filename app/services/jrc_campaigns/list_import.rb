class JrcCampaigns::ListImport
  class Invalid < StandardError; end

  LIMIT = 10_000
  SIZE = 500
  TTL = 15.minutes.to_i

  def initialize(account, user, name, batch)
    @account = account
    @user = user
    @name = name
    @id = batch[:id].to_s
    @offset = batch[:offset]
    @total = batch[:total]
  end

  # Incomplete uploads never enter the audience catalog. Only the final request
  # creates a list, in one transaction with shared duplicate tracking.
  def receive(rows)
    validate!(rows)
    if @offset + rows.size < @total
      Sidekiq.redis { |redis| redis.call('SET', key(@offset), rows.to_json, 'EX', TTL) }
      return { received: @offset + rows.size }
    end

    finalize(rows)
  end

  private

  def finalize(rows)
    receipt = Sidekiq.redis { |redis| redis.call('GET', key('receipt')) }
    return @account.jrc_campaign_sanitized_lists.find(receipt) if receipt

    entries = assemble(rows)
    raise Invalid, 'Importação já processada ou em andamento.' unless claim_finalization

    list = JrcCampaigns::Sanitizer.new(account: @account, user: @user, name: @name, entries: entries).perform
    Sidekiq.redis { |redis| redis.call('SET', key('receipt'), list.id.to_s, 'EX', TTL) }
    Sidekiq.redis { |redis| redis.call('DEL', *part_keys) }
    list
  end

  def part_keys
    (0...@offset).step(SIZE).map { |index| key(index) }
  end

  def assemble(rows)
    parts = Sidekiq.redis { |redis| redis.call('MGET', *part_keys) }
    raise Invalid, 'Importação incompleta ou expirada. Selecione o arquivo novamente.' if parts.any?(&:nil?)

    entries = parts.flat_map { |part| JSON.parse(part) } + rows
    raise Invalid, 'Quantidade de contatos incorreta.' unless entries.size == @total

    entries
  end

  def claim_finalization
    Sidekiq.redis { |redis| redis.call('SET', key('final'), '1', 'NX', 'EX', TTL) }
  end

  def key(index)
    "jrc:campaign-import:#{@account.id}:#{@user.id}:#{@id}:#{@total}:#{index}"
  end

  def validate!(rows)
    raise Invalid, 'Limite de 10.000 contatos por lista.' unless @total.is_a?(Integer) && @total.between?(SIZE + 1, LIMIT)
    raise Invalid, 'Lote inválido.' unless valid_offset? && rows.size == [SIZE, @total - @offset].min
    raise Invalid, 'Identificador inválido.' unless @id.match?(/\A[0-9a-f-]{36}\z/)
  end

  def valid_offset?
    @offset.is_a?(Integer) && @offset.between?(0, @total - 1) && (@offset % SIZE).zero?
  end
end
