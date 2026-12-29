<script setup>
import { ref, computed } from 'vue';
import HealthAssessment from './HealthAssessment.vue';
import { date, ink, riskLabels, useHealthLabels } from './healthPresentation';
const props = defineProps({
  item: { type: Object, required: true },
  days: { type: Number, required: true },
  unavailable: Boolean,
});
defineEmits(['models', 'tab']);
const l = useHealthLabels();
const panel = ref(null);
const models = computed(() => [
  ['i-lucide-layers', 'META_QUALITY', props.item.meta, props.item.official],
  [
    'i-lucide-circle-check',
    'META_STATUS',
    props.item.status,
    props.item.status === 'Aprovado' ? 'GREEN' : 'UNKNOWN',
  ],
  [
    'i-lucide-search',
    'JRC',
    props.item.activity?.rows ? riskLabels[props.item.risk] : l('NO_DATA'),
    props.item.risk,
  ],
  [
    'i-lucide-shield',
    'AVAILABILITY',
    props.item.label,
    props.item.state === 'blocked' ? 'RED' : 'UNKNOWN',
  ],
]);
const metrics = [
  ['i-lucide-send', 'SENT', 'sent'],
  ['i-lucide-check-check', 'DELIVERED', 'delivered'],
  ['i-lucide-eye', 'READ', 'read'],
  ['i-lucide-reply', 'REPLIED', 'replied'],
];
const percent = n =>
  props.item.totals.sent
    ? (n / props.item.totals.sent).toLocaleString('pt-BR', {
        style: 'percent',
        maximumFractionDigits: 1,
      })
    : '—';
function review() {
  panel.value.open = true;
  panel.value.scrollIntoView?.({ block: 'nearest' });
}
</script>

<template>
  <div class="grid gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(14rem,28%)]">
    <section
      class="min-w-0 rounded-xl border border-n-weak bg-n-background p-4 shadow-sm"
    >
      <h3 class="break-words text-base font-bold">
        {{ l(item.name ? 'MODEL_DIAG' : 'DIAG') }} · {{ item.name || item.box }}
      </h3>
      <div v-if="item.name" class="mt-3 grid grid-cols-2 gap-2 lg:grid-cols-4">
        <div
          v-for="[icon, key, value, color] in models"
          :key="key"
          class="min-w-0 break-words rounded-lg border border-n-weak p-2"
        >
          <span :class="[icon, ink[color]]" class="inline-block size-5" />
          <p class="mt-1 text-xs text-n-slate-11">{{ l(key) }}</p>
          <strong :class="ink[color]">{{ value }}</strong>
        </div>
      </div>
      <div
        v-else-if="item.activity?.rows"
        class="my-3 grid grid-cols-2 gap-3 lg:grid-cols-4"
      >
        <div v-for="[icon, key, metric] in metrics" :key="key">
          <div class="flex items-center gap-2">
            <span
              class="grid size-8 shrink-0 place-items-center rounded-full bg-emerald-50 text-emerald-700"
            >
              <span class="size-5" :class="icon" />
            </span>
            <strong class="text-lg">
              {{ item.totals[metric].toLocaleString('pt-BR') }}
            </strong>
          </div>
          <p class="my-1 text-xs first-letter:uppercase">
            {{ l(key) }}
            <span v-if="metric !== 'sent'">
              · {{ percent(item.totals[metric]) }}
            </span>
          </p>
          <progress
            class="block h-2 w-full overflow-hidden rounded-full accent-emerald-700 [&::-webkit-progress-bar]:bg-slate-200 [&::-webkit-progress-value]:rounded-full [&::-webkit-progress-value]:bg-emerald-700"
            :aria-label="l(key)"
            :value="item.totals[metric]"
            :max="item.totals.sent || 1"
          />
        </div>
      </div>
      <p v-else class="mt-3 text-n-slate-11">{{ l('NO_ACTIVITY') }}</p>
      <p class="my-2 text-xs text-n-slate-11">
        {{ item.explanation }} ·
        {{ item.at ? date(item.at) + ' ' + l('ZONE') : l('NEVER') }}
        <span v-if="item.minutes">· {{ item.minutes }} {{ l('MINUTES') }}</span>
      </p>
      <p
        v-if="!unavailable && item.model.internal_signal === 'YELLOW'"
        class="text-amber-700"
      >
        {{ l('SLOW') }}
      </p>
      <p
        v-if="!unavailable && item.model.internal_signal === 'RED'"
        class="text-rose-700"
      >
        {{ l('PAUSE_JRC') }}
      </p>
      <details ref="panel" class="mt-2 border-t border-n-weak pt-2">
        <summary
          class="cursor-pointer font-medium text-emerald-700 dark:text-emerald-300"
        >
          {{ l('METRICS') }} ·
          {{ days === 1 ? l('DAY') : l('LAST_DAYS', { count: days }) }}
        </summary>
        <HealthAssessment
          expanded
          :activity="item.activity"
          :model="item.name"
          :days="days"
        />
      </details>
    </section>
    <aside
      class="rounded-xl border border-emerald-100 bg-emerald-50/70 p-3 shadow-sm dark:border-n-weak dark:bg-n-solid-2"
    >
      <h3 class="mb-2 flex items-center gap-1 font-bold">
        <span class="i-lucide-zap size-5 text-emerald-700" />
        {{ l('SUGGESTIONS') }}
      </h3>
      <div
        class="divide-y divide-n-weak rounded-lg border border-n-weak bg-n-background text-[13px] [&_button]:flex [&_button]:w-full [&_button]:items-center [&_button]:gap-2 [&_button]:p-2 [&_button]:text-left"
      >
        <button type="button" class="hover:text-emerald-700" @click="review">
          <span class="i-lucide-clipboard-list size-4 shrink-0" />
          {{ l('CHECK_ERRORS') }}
        </button>
        <button
          v-if="!item.name"
          type="button"
          class="hover:text-emerald-700"
          @click="$emit('models')"
        >
          <span class="i-lucide-layers size-4 shrink-0" />
          {{ l('CHECK_MODELS') }}
        </button>
        <button
          type="button"
          class="hover:text-emerald-700"
          @click="$emit('tab', 'Configurações')"
        >
          <span class="i-lucide-activity size-4 shrink-0" />
          {{ l('CHECK_FREQUENCY') }}
        </button>
        <p
          v-if="item.state === 'blocked'"
          class="flex items-center gap-2 p-2 text-rose-700 dark:text-rose-300"
        >
          <span class="i-lucide-lock-keyhole size-4 shrink-0" />
          {{ l('KEEP_STOP') }}
        </p>
      </div>
    </aside>
  </div>
</template>
