# Read-only receipt vocabulary used by Service Desk. GoPure keeps its native callback handler.
class JrcBroker::OutboundReceipt
  KEY = 'jrc_broker_outbound'.freeze
  RANK = { 'SENT' => 1, 'DELIVERED' => 2, 'READ' => 3 }.freeze
  # Match the Broker's JavaScript whitespace/C0/DEL contract, including Unicode whitespace.
  INVALID_PROVIDER_ID = /[\s\x00-\x1f\x7f\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]/
end
