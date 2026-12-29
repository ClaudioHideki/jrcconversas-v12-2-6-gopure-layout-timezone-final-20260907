import { useI18n } from 'vue-i18n';
export function useHealthLabels() {
  const { t } = useI18n();
  return (key, params) => t('JRC_CAMPAIGNS.QUALITY.' + key, params);
}
export const statusLabel = value =>
  ({
    UNKNOWN: 'Sem classificação',
    CONNECTED: 'Conectado',
    DISCONNECTED: 'Desconectado',
    BANNED: 'Banido',
    APPROVED: 'Aprovado',
    PAUSED: 'Pausado',
    DISABLED: 'Desativado',
    REJECTED: 'Rejeitado',
    PENDING: 'Em análise',
    GREEN: 'Verde',
    RED: 'Vermelho',
    YELLOW: 'Amarelo',
    MARKETING: 'Marketing',
    UTILITY: 'Utilidade',
    AUTHENTICATION: 'Autenticação',
  })[value] ||
  value ||
  'Sem informação';
export const tierLabel = value =>
  ({
    TIER_50: '50',
    TIER_250: '250',
    TIER_2K: '2.000',
    TIER_10K: '10.000',
    TIER_100K: '100.000',
    TIER_UNLIMITED: 'Sem limite informado pela faixa',
  })[value] || 'Sem informação';
export const date = at =>
  new Date(at * 1000).toLocaleString('pt-BR', {
    timeZone: 'America/Sao_Paulo',
  });
export const explain = message =>
  message?.replace(
    /\b(RED|GREEN|YELLOW|UNKNOWN|PAUSED|DISABLED|REJECTED|DISCONNECTED|BANNED)\b/g,
    statusLabel
  );

export function totalsFor(activity, model = '') {
  const result = {
    sent: 0,
    delivered: 0,
    read: 0,
    replied: 0,
    failed: 0,
    restrictions: 0,
    refusals: 0,
  };
  if (activity?.rows) {
    activity.rows.forEach(row => {
      if (model && row.template !== model) return;
      ['sent', 'delivered', 'read', 'replied', 'failed'].forEach(key => {
        result[key] += row[key] || 0;
      });
      result.restrictions += row.errors?.['131049'] || 0;
      result.refusals += row.errors?.['131050'] || 0;
    });
  }
  return result;
}
export function riskFor({ sent, delivered, failed, restrictions, refusals }) {
  if (refusals) return 'RED';
  if (restrictions || failed || (sent && !delivered)) return 'YELLOW';
  return delivered ? 'GREEN' : 'UNKNOWN';
}
export const qualityLabels = {
  GREEN: 'Saudável',
  YELLOW: 'Atenção',
  RED: 'Crítico',
  UNKNOWN: 'Sem classificação',
};
export const riskLabels = {
  GREEN: 'Sem falhas',
  YELLOW: 'Atenção',
  RED: 'Revisão prioritária',
  UNKNOWN: 'Sem avaliação',
};
export const dots = {
  GREEN: 'bg-emerald-500',
  RED: 'bg-rose-600',
  YELLOW: 'bg-amber-500',
  UNKNOWN: 'bg-slate-400',
};
export const ink = {
  GREEN: 'text-emerald-700 dark:text-emerald-300',
  RED: 'text-rose-700 dark:text-rose-300',
  YELLOW: 'text-amber-800 dark:text-amber-300',
  UNKNOWN: 'text-n-slate-11',
};
export function phoneLabel(phone) {
  return phone?.replace(/^\+?55(\d{2})(\d{4,5})(\d{4})$/, '+55 $1 $2-$3');
}
