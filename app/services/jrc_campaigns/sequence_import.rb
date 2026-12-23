class JrcCampaigns::SequenceImport
  SIZE = 100
  TTL = 2.hours.to_i

  def initialize(account_id, user_id, id)
    raise ArgumentError, 'Identificador inválido.' unless id.to_s.match?(/\A[0-9a-f-]{36}\z/)

    @account_id = account_id
    @user_id = user_id
    @id = id
    @key = "jrc:calendar:#{account_id}:#{user_id}:#{id}"
  end

  def receive(sequence, offset, total)
    validate!(sequence.offers, offset, total)
    return status if read('status')

    config = sequence.attributes.slice('name', 'inbox_id', 'list_id', 'settings').merge('total' => total)
    redis('HSETNX', @key, 'config', config.to_json)
    redis('EXPIRE', @key, TTL)
    raise ArgumentError, 'Configuração alterada.' unless JSON.parse(read('config')) == config

    redis('HSET', @key, offset, sequence.offers.to_json)
    received = offset + sequence.offers.length
    return { received: received } if received < total

    enqueue(total)
    status
  end

  def status
    JSON.parse(read('status') || raise(ArgumentError, 'Importação expirada. Atualize as sequências.'))
  end

  def progress(done, **details)
    redis('HSET', @key, 'status', details.merge(done: done).to_json)
    redis('EXPIRE', @key, TTL)
  end

  def attributes
    config = JSON.parse(read('config'))
    total = config.delete('total')
    offers = offsets(total).flat_map { |offset| JSON.parse(read(offset)) }
    raise ArgumentError, 'Calendário incompleto.' unless offers.length == total

    config.merge('offers' => offers)
  end

  private

  def validate!(offers, offset, total)
    raise ArgumentError, 'Informe de 61 a 10.000 ofertas.' unless total.is_a?(Integer) && total.between?(61, JrcCampaigns::Sequence::LIMIT)
    return if offset.is_a?(Integer) && offset.between?(0, total - 1) && (offset % SIZE).zero? && offers.size == [SIZE, total - offset].min

    raise ArgumentError, 'Lote de ofertas inválido.'
  end

  def offsets(total)
    (0...total).step(SIZE)
  end

  def enqueue(total)
    raise ArgumentError, 'Faltam lotes do calendário.' unless offsets(total).all? { |i| redis('HEXISTS', @key, i) == 1 }
    return unless redis('HSETNX', @key, 'status', { done: 0 }.to_json) == 1

    JrcCampaigns::SequenceImportJob.perform_later(@account_id, @user_id, @id)
  rescue ActiveJob::EnqueueError, RedisClient::Error
    redis('HDEL', @key, 'status')
    raise
  end

  def read(field)
    redis('HGET', @key, field)
  end

  def redis(*)
    Sidekiq.redis { |connection| connection.call(*) }
  end
end
