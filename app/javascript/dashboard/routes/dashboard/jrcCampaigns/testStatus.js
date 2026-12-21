export function testStatus(t, record) {
  const status = String(
    record.provider_status || record.status || ''
  ).toLowerCase();
  if (
    [
      'queued',
      'processing',
      'sent',
      'delivered',
      'read',
      'failed',
      'skipped',
      'canceled',
      'replied',
    ].includes(status)
  )
    return t('JRC_CAMPAIGNS.RECIPIENT_STATUS.' + status);
  if (['accepted', 'held', 'sending'].includes(status))
    return t('JRC_CAMPAIGNS.META.' + status);
  return t('JRC_CAMPAIGNS.META.unknown');
}
