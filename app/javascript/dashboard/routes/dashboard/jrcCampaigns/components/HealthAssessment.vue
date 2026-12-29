<script setup>
import { totalsFor, riskFor, ink } from './healthPresentation';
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
const totals = computed(() => totalsFor(props.activity, props.model));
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
const signal = computed(() => riskFor(totals.value));
const signals = {
  RED: '🔴 Revisão prioritária',
  YELLOW: '🟡 Atenção',
  GREEN: '🟢 Entregas sem falhas registradas',
  UNKNOWN: '⚪ Sem avaliação',
};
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
    <strong class="block" :class="ink[signal]">{{ signals[signal] }}</strong>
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
