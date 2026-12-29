<script setup>
import { computed } from 'vue';
const props = defineProps({
  activity: { type: Object, default: null },
  model: { type: String, default: '' },
  expanded: Boolean,
  days: { type: Number, default: 1 },
});
const period = computed(() =>
  props.days === 1 ? '24 h' : props.days + ' dias'
);
const totals = computed(() => {
  const result = {
    sent: 0,
    delivered: 0,
    read: 0,
    replied: 0,
    failed: 0,
    restrictions: 0,
    refusals: 0,
  };
  if (props.activity?.rows) {
    props.activity.rows.forEach(row => {
      if (props.model && row.template !== props.model) return;
      ['sent', 'delivered', 'read', 'replied', 'failed'].forEach(key => {
        result[key] += row[key] || 0;
      });
      result.restrictions += row.errors?.['131049'] || 0;
      result.refusals += row.errors?.['131050'] || 0;
    });
  }
  return result;
});
const assessment = computed(() => {
  const { sent, delivered, read, replied, failed, restrictions, refusals } =
    totals.value;
  if (!props.activity?.rows) return 'Sem dados de atividade';
  if (refusals) return 'Revisar recusas';
  if (restrictions) return 'Revisar restrições';
  if (failed) return 'Verificar falhas';
  if (!sent) return 'Sem envios em ' + period.value;
  if (!delivered) return 'Sem entrega confirmada';
  if (replied) return 'Houve respostas';
  if (read) return 'Houve leituras';
  return 'Entregas confirmadas';
});
const signal = computed(() => {
  const { sent, delivered, failed, restrictions, refusals } = totals.value;
  if (refusals) return ['🔴 Revisão prioritária', 'text-red-700'];
  if (restrictions || failed || (sent && !delivered))
    return ['🟡 Atenção', 'text-amber-700'];
  if (delivered)
    return ['🟢 Entregas sem falhas registradas', 'text-emerald-700'];
  return ['⚪ Sem avaliação', 'text-n-slate-11'];
});
const metrics = [
  ['sent', 'Envios'],
  ['delivered', 'Entregas'],
  ['read', 'Leituras'],
  ['replied', 'Com resposta posterior'],
  ['failed', 'Falhas'],
  ['restrictions', 'Restrições da Meta'],
  ['refusals', 'Recusas pela Meta'],
];
</script>

<template>
  <div>
    <strong class="block" :class="signal[1]">{{ signal[0] }}</strong>
    <strong>
      {{ assessment }}
    </strong>
    <details v-if="totals.sent || totals.failed" :open="expanded">
      <summary class="cursor-pointer text-n-blue-11">
        {{
          days === 1
            ? 'Indicadores das 24 h anteriores'
            : 'Indicadores dos últimos ' + period
        }}
      </summary>
      <dl
        :class="
          expanded ? 'grid gap-2 sm:grid-cols-2 lg:grid-cols-4' : 'min-w-40'
        "
      >
        <div
          v-for="[key, label] in metrics"
          :key="key"
          class="my-1 rounded-lg bg-n-alpha-1 p-2"
        >
          <dt>{{ label }}</dt>
          <dd class="font-semibold">
            {{ totals[key] }}
            <span
              v-if="
                days > 1 && totals.sent && ['delivered', 'read'].includes(key)
              "
            >
              {{
                ' (' +
                (totals[key] / totals.sent).toLocaleString('pt-BR', {
                  style: 'percent',
                  maximumFractionDigits: 1,
                }) +
                ' dos envios)'
              }}
            </span>
          </dd>
          <div v-if="expanded" class="mt-1 h-2 rounded bg-n-alpha-2">
            <div
              class="h-2 rounded"
              :class="
                ['restrictions', 'refusals', 'failed'].includes(key)
                  ? 'bg-amber-600'
                  : 'bg-emerald-700'
              "
              :style="{
                width:
                  (100 * totals[key]) /
                    Math.max(totals.sent, totals.failed, 1) +
                  '%',
              }"
            />
          </div>
        </div>
      </dl>
      <p class="text-xs">
        {{
          'Restrições (131049) e recusas (131050) são falhas com código registrado. Uma resposta posterior pode estar ligada a outra mensagem.'
        }}
      </p>
    </details>
  </div>
</template>
