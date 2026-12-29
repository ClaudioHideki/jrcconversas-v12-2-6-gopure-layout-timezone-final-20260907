<script setup>
import { computed, ref } from 'vue';
import HealthStats from './HealthStats.vue';
import { date, explain, useHealthLabels } from './healthPresentation';
const props = defineProps({
  data: { type: Object, required: true },
  campaigns: { type: Array, required: true },
  limits: { type: Array, required: true },
  unavailable: Boolean,
});
const emit = defineEmits(['tab', 'blacklist', 'report', 'action']);
const l = useHealthLabels();
const alertsPanel = ref(null);
const monitored = computed(() => Object.values(props.data.catalog || {}));
const cards = computed(() => [
  {
    label: l('NUMBERS_COUNT'),
    value: monitored.value.length,
    icon: 'i-ri-whatsapp-line',
    tone: 'green',
    action: 'Números',
  },
  {
    label: l('MODELS'),
    value: monitored.value.reduce(
      (n, b) => n + Object.keys(b.models).length,
      0
    ),
    icon: 'i-lucide-layers',
    tone: 'blue',
    action: 'Templates',
  },
  {
    label: l('NOTICES'),
    value: props.data.alerts?.length || 0,
    icon: 'i-lucide-triangle-alert',
    tone: 'amber',
    action: 'alerts',
  },
  {
    label: l('BLOCK_COUNT'),
    value: props.data.blocked,
    icon: 'i-lucide-shield-x',
    tone: 'red',
    action: 'blacklist',
  },
]);
function choose(key) {
  if (key === 'blacklist') emit('blacklist');
  else if (key === 'alerts') {
    alertsPanel.value.open = true;
    alertsPanel.value.scrollIntoView?.({ block: 'nearest' });
  } else emit('tab', key);
}
const needsReview = c =>
  c.status === 'paused' ||
  (['running', 'scheduled'].includes(c.status) && c.last_error);
const attention = computed(() => props.campaigns.filter(needsReview));
const running = computed(() =>
  props.campaigns.filter(c => c.status === 'running' && !needsReview(c))
);
const protections = computed(() => [
  [
    'i-lucide-chart-no-axes-column',
    l('LIMITS'),
    props.limits.length
      ? l('LIMITS_COUNT', { count: props.limits.length })
      : l('NO_LIMITS'),
  ],
  [
    'i-lucide-clock',
    l('REST_TITLE'),
    props.data.settings.progressive ? l('REST_ON') : l('INACTIVE'),
  ],
  [
    'i-lucide-layers',
    l('REDUCE'),
    props.data.settings.adaptive ? l('ADAPT_ON') : l('OFF'),
  ],
  [
    'i-lucide-shield-check',
    l('INTERNAL'),
    props.data.settings.internal_guard ? l('GUARD_ON') : l('INACTIVE'),
  ],
]);
</script>

<template>
  <HealthStats overview :cards="cards" @choose="choose" />
  <div class="grid min-w-0 gap-4 lg:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)]">
    <section
      class="min-w-0 rounded-xl border border-n-weak bg-n-background p-4 shadow-sm"
    >
      <div class="flex items-center gap-3 pb-3">
        <span class="i-lucide-megaphone size-6 text-emerald-700" />
        <div>
          <h3 class="text-lg font-bold">{{ l('ATTENTION') }}</h3>
          <p class="text-sm text-n-slate-11">
            {{ l('PENDING_COUNT', { count: attention.length }) }}
          </p>
        </div>
      </div>
      <p
        v-if="!attention.length"
        class="border-t border-n-weak py-4 text-n-slate-11"
      >
        {{ l('NO_REVIEW') }}
      </p>
      <details
        v-for="item in [...attention, ...running]"
        :key="item.id"
        class="group border-t border-n-weak"
      >
        <summary
          class="flex cursor-pointer list-none flex-wrap items-center gap-3 py-5"
        >
          <strong class="min-w-32 flex-1 break-words">
            #{{ item.id }} · {{ item.name }}
          </strong>
          <span
            class="inline-flex items-center gap-1 rounded-full px-2.5 py-1 text-xs font-semibold"
            :class="
              needsReview(item)
                ? 'bg-amber-100 text-amber-900'
                : 'bg-emerald-100 text-emerald-900'
            "
          >
            <span
              v-if="needsReview(item)"
              class="i-lucide-circle-alert size-4"
            />
            {{ needsReview(item) ? l('REVIEW') : l('RUNNING') }}
          </span>
          <span
            class="flex items-center gap-1 font-semibold text-emerald-700 dark:text-emerald-300"
          >
            {{ l('ANALYZE') }}
            <span class="i-lucide-chevron-right size-4 group-open:rotate-90" />
          </span>
        </summary>
        <div class="mb-3 rounded-lg bg-n-alpha-1 p-3">
          <p v-if="item.last_error" class="mb-2 break-words">
            {{ explain(item.last_error) }}
          </p>
          <button
            type="button"
            class="mr-4 font-semibold text-n-blue-11"
            @click="emit('report', item)"
          >
            {{ l('REPORT') }}
          </button>
          <button
            v-if="['running', 'paused'].includes(item.status)"
            type="button"
            class="font-semibold text-emerald-700 dark:text-emerald-300"
            :disabled="unavailable"
            @click="
              emit(
                'action',
                item,
                item.status === 'running' ? 'pause' : 'resume'
              )
            "
          >
            {{ item.status === 'running' ? l('PAUSE') : l('RESUME') }}
          </button>
        </div>
      </details>
    </section>
    <section
      class="rounded-xl border border-n-weak bg-n-background px-4 shadow-sm"
    >
      <h3 class="flex items-center gap-3 py-4 text-lg font-bold">
        <span class="i-lucide-shield-check size-6 text-emerald-700" />
        {{ l('SAVED') }}
      </h3>
      <button
        v-for="[icon, title, value] in protections"
        :key="title"
        type="button"
        class="flex w-full items-center gap-3 border-t border-n-weak py-2.5 text-left hover:bg-n-alpha-1"
        @click="emit('tab', 'Configurações')"
      >
        <span :class="icon" class="size-5 shrink-0 text-emerald-700" />
        <span class="flex-1">
          <strong class="block">{{ title }}</strong>
          <span class="text-xs text-n-slate-11">{{ value }}</span>
        </span>
        <span class="i-lucide-chevron-right size-4" />
      </button>
      <details v-if="limits.length" class="pb-3 text-xs">
        <summary
          class="cursor-pointer font-medium text-emerald-700 dark:text-emerald-300"
        >
          {{ l('VIEW_LIMITS') }}
        </summary>
        <p v-for="line in limits" :key="line" class="pt-1">{{ line }}</p>
      </details>
    </section>
  </div>
  <div
    class="relative rounded-xl border border-n-weak bg-n-background shadow-sm"
  >
    <details ref="alertsPanel">
      <summary class="cursor-pointer p-4 pr-36 text-base font-semibold">
        {{ l('ALERTS') }}
      </summary>
      <p v-if="!data.alerts?.length" class="p-4">{{ l('NO_ALERTS') }}</p>
      <p
        v-for="([id, at, reason], i) in data.alerts"
        :key="i"
        class="border-t border-n-weak px-4 py-3"
      >
        <strong>{{ id }}</strong>
        · {{ date(Date.parse(at) / 1000) }} · {{ explain(reason) }}
      </p>
    </details>
    <button
      type="button"
      class="absolute right-4 top-4 flex items-center gap-1 font-semibold text-emerald-700 dark:text-emerald-300"
      @click="emit('tab', 'Histórico')"
    >
      {{ l('VIEW_HISTORY') }}
      <span class="i-lucide-chevron-right size-4" />
    </button>
  </div>
  <p
    class="flex items-center gap-2 rounded-lg border border-emerald-100 bg-emerald-50 px-3 py-2 text-sm text-emerald-950"
  >
    <span class="i-lucide-info size-4 shrink-0" />
    {{ l('PREVIEW') }}
  </p>
</template>
