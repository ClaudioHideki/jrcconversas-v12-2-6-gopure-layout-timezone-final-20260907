<script setup>
import { computed, ref, nextTick } from 'vue';
import HealthStats from './HealthStats.vue';
import HealthDiagnosis from './HealthDiagnosis.vue';
import {
  useHealthLabels,
  date,
  statusLabel,
  qualityLabels,
  riskLabels,
  phoneLabel,
  dots,
  ink,
  totalsFor,
  riskFor,
  explain,
} from './healthPresentation';
const props = defineProps({
  data: { type: Object, required: true },
  templates: Boolean,
  unavailable: Boolean,
  days: { type: Number, required: true },
  result: { type: Object, default: null },
  message: { type: String, default: '' },
  initialBox: { type: String, default: '' },
  disabled: Boolean,
});
const emit = defineEmits([
  'period',
  'refresh',
  'recommend',
  'tab',
  'blacklist',
  'models',
]);
const l = useHealthLabels();
const inbox = ref(props.initialBox);
const quality = ref('');
const availability = ref('');
const filter = ref('');
const chosen = ref('');
const details = ref(null);
const currentBoxes = computed(() =>
  Object.entries(props.data.catalog || {}).filter(
    ([id]) => !inbox.value || id === inbox.value
  )
);
const critical = computed(() =>
  props.unavailable
    ? []
    : currentBoxes.value.filter(([, box]) => box.number.color === 'RED')
);
const guard = computed(() => props.data.settings.internal_guard);
function stateFor(model) {
  const reason = model.availability || '';
  if (props.unavailable) return ['unknown', 'NO_CONNECTION'];
  if (reason.startsWith('Número da caixa'))
    return ['blocked', props.templates ? 'BY_LINE' : 'STOPPED'];
  if (reason.startsWith('Proteção de qualidade WhatsApp:'))
    return ['blocked', 'BY_RULE'];
  if (reason.startsWith('JRC bloqueou')) return ['blocked', 'BY_JRC'];
  if (reason === 'Sem impedimento de qualidade')
    return ['available', 'AVAILABLE'];
  if (reason === 'Piloto limitado' || reason === 'Atenção à cadência')
    return ['limited', null];
  if (
    !reason ||
    reason === 'Sem confirmação recente' ||
    reason === 'Monitoramento desativado'
  )
    return ['unknown', null];
  return ['blocked', 'STOPPED'];
}
function row(id, box, name, model) {
  const key = id + '-' + name;
  const sample = props.data.samples[id]?.[0];
  const activity =
    props.days === 1
      ? (!props.unavailable && box.fresh && sample?.activity) || null
      : props.result?.activity[id];
  const totals = totalsFor(activity, name);
  const risk = riskFor(totals);
  const [state, reason] = stateFor(model);
  const official =
    props.unavailable || (!box.fresh && model.color !== 'RED')
      ? 'UNKNOWN'
      : model.color;
  let meta = qualityLabels[official];
  if (props.unavailable) meta = l('NO_CONNECTION');
  else if (!box.fresh && official !== 'RED') meta = l('STALE');
  return {
    id,
    key,
    name,
    model,
    activity,
    totals,
    risk,
    state,
    official,
    meta,
    phone: phoneLabel(box.phone),
    box: props.data.inboxes[id],
    at: sample?.at,
    minutes: box.minutes,
    status: props.unavailable ? '—' : statusLabel(model.status),
    explanation: props.unavailable
      ? l('NO_CONNECTION')
      : explain(model.availability),
    label: reason ? l(reason) : explain(model.availability) || '—',
  };
}
const rows = computed(() =>
  currentBoxes.value.flatMap(([id, box]) =>
    props.templates
      ? Object.entries(box.models).map(([name, model]) =>
          row(id, box, name, model)
        )
      : [row(id, box, '', box.number)]
  )
);
const tones = { YELLOW: 'amber', GREEN: 'green', RED: 'red', UNKNOWN: 'gray' };
const order = ['RED', 'YELLOW', 'GREEN', 'UNKNOWN'];
const worst = field =>
  order.find(tone => rows.value.some(item => item[field] === tone)) ||
  'UNKNOWN';
const alerts = computed(() =>
  rows.value.filter(item => item.official === 'RED')
);
const stats = computed(() => {
  const block = {
    label: l('BLOCK_COUNT'),
    value: props.data.blocked,
    icon: 'i-lucide-lock-keyhole',
    tone: 'red',
    action: 'blacklist',
  };
  if (props.templates)
    return [
      block,
      {
        label: l('TEMPLATE_QUALITY'),
        value: props.unavailable
          ? l('NO_DATA')
          : qualityLabels[worst('official')],
        icon: 'i-lucide-layers',
        tone: tones[worst('official')],
      },
      {
        label: l('JRC'),
        value: rows.value.some(r => r.activity?.rows)
          ? riskLabels[worst('risk')]
          : l('NO_DATA'),
        icon: 'i-lucide-triangle-alert',
        tone: tones[worst('risk')],
      },
      {
        label: l('AUTO'),
        value: props.unavailable ? l('NO_DATA') : l(guard.value ? 'ON' : 'OFF'),
        icon: 'i-lucide-shield-check',
        tone: guard.value && !props.unavailable ? 'green' : 'amber',
      },
    ];
  return [
    {
      label: l('NUMBERS_COUNT'),
      value: rows.value.length,
      icon: 'i-lucide-phone',
      tone: 'green',
      action: 'all',
    },
    {
      label: l('HEALTHY'),
      value: rows.value.filter(r => r.official === 'GREEN').length,
      icon: 'i-lucide-circle-check',
      tone: 'green',
      action: 'GREEN',
    },
    {
      label: l('CRITICAL'),
      value: alerts.value.length,
      icon: 'i-lucide-circle-alert',
      tone: 'red',
      action: 'RED',
    },
    { ...block, tone: 'amber', icon: 'i-lucide-shield' },
  ];
});
const visible = computed(() => {
  const q = filter.value.toLocaleLowerCase().trim();
  const found = rows.value.filter(
    r =>
      (!quality.value || quality.value === r.official) &&
      (!availability.value || availability.value === r.state) &&
      ([r.name, r.box, r.phone].some(value =>
        value?.toLocaleLowerCase().includes(q)
      ) ||
        (/\d/.test(q) &&
          /^[+\d ()-]+$/.test(q) &&
          r.phone?.replace(/\D/g, '').includes(q.replace(/\D/g, ''))))
  );
  return props.templates
    ? found.sort((a, b) => order.indexOf(a.risk) - order.indexOf(b.risk))
    : found;
});
const picked = computed(
  () =>
    visible.value.find(r => r.key === chosen.value) ||
    visible.value.find(r => r.official === 'RED' || r.risk === 'RED') ||
    visible.value[0]
);
function choose(action) {
  if (action === 'blacklist') {
    emit('blacklist');
    return;
  }
  quality.value = action === 'all' ? '' : action;
  chosen.value = '';
  filter.value = '';
  availability.value = '';
}
async function diagnose(key) {
  chosen.value = key;
  await nextTick();
  details.value?.scrollIntoView?.({ block: 'nearest' });
}
const controls =
  '!m-0 !h-10 !w-full min-w-0 !rounded-lg !border !border-n-weak !bg-n-background !py-1 !pl-9 !pr-6 !text-[13px] !text-n-slate-12 shadow-sm';
</script>

<template>
  <div
    v-if="templates"
    class="flex flex-wrap items-center gap-3 rounded-lg border border-n-weak bg-gradient-to-r from-emerald-50 via-amber-50 to-emerald-50 px-4 py-2 font-semibold text-emerald-900"
  >
    <span class="flex items-center gap-2">
      <span class="i-lucide-activity size-4" />
      {{
        unavailable
          ? l('NO_CONNECTION')
          : data.settings.monitor
            ? l('MONITOR_ON')
            : l('MONITOR_OFF')
      }}
    </span>
    <span
      :class="!guard && 'text-amber-800'"
      class="flex items-center gap-2 border-l border-slate-300 pl-3"
    >
      <span
        class="size-4"
        :class="guard ? 'i-lucide-shield-check' : 'i-lucide-triangle-alert'"
      />
      {{ unavailable ? l('NO_DATA') : guard ? l('AUTO_ON') : l('AUTO_OFF') }}
    </span>
    <button
      v-if="!guard"
      type="button"
      :disabled="disabled"
      class="ml-auto rounded-lg bg-emerald-800 px-3 py-1.5 text-white disabled:opacity-50"
      @click="emit('recommend')"
    >
      {{ l('RECOMMEND') }}
    </button>
  </div>
  <HealthStats v-if="!templates" :cards="stats" @choose="choose" />
  <div
    v-for="[key, box] in critical"
    :key="key"
    class="flex flex-wrap items-center gap-2 rounded-lg border border-rose-200 bg-rose-50 px-4 py-2.5 font-semibold text-rose-800"
  >
    <span class="i-lucide-circle-alert size-5" />
    {{ data.inboxes[key] }} ·
    {{
      box.number.availability?.startsWith('Número da caixa')
        ? l(templates ? 'MODEL_ALERT' : 'LINE_ALERT')
        : qualityLabels.RED
    }}
    <button
      v-if="!templates"
      type="button"
      class="ml-auto flex items-center gap-1 rounded-md border border-rose-300 bg-white px-3 py-1"
      @click="
        choose('all');
        diagnose(key + '-');
      "
    >
      {{ l('DIAGNOSE') }}
      <span class="i-lucide-chevron-right size-4" />
    </button>
  </div>
  <HealthStats v-if="templates" :cards="stats" @choose="choose" />
  <div
    class="grid grid-cols-1 gap-2 sm:grid-cols-2"
    :class="
      templates
        ? 'lg:grid-cols-[1fr_1fr_1fr_1fr_1.35fr]'
        : 'lg:grid-cols-[1fr_1fr_1fr_1.6fr]'
    "
  >
    <label class="relative min-w-0">
      <span
        class="i-lucide-inbox absolute pointer-events-none left-3 top-3 z-10 size-4"
      />
      <select v-model="inbox" :class="controls" :aria-label="l('ALL_BOXES')">
        <option value="">{{ l('ALL_BOXES') }}</option>
        <option v-for="(name, key) in data.inboxes" :key="key" :value="key">
          {{ name }}
        </option>
      </select>
    </label>
    <label class="relative min-w-0">
      <span
        class="i-lucide-badge-check absolute pointer-events-none left-3 top-3 z-10 size-4"
      />
      <select
        v-model="quality"
        :class="controls"
        :aria-label="l('ALL_QUALITY')"
      >
        <option value="">{{ l('ALL_QUALITY') }}</option>
        <option v-for="(name, key) in qualityLabels" :key="key" :value="key">
          {{ name }}
        </option>
      </select>
    </label>
    <label v-if="templates" class="relative min-w-0">
      <span
        class="i-lucide-circle-check absolute pointer-events-none left-3 top-3 z-10 size-4"
      />
      <select
        v-model="availability"
        :class="controls"
        :aria-label="l('AVAILABILITY')"
      >
        <option value="">{{ l('AVAILABILITY') }}</option>
        <option
          v-for="key in ['available', 'blocked', 'limited', 'unknown']"
          :key="key"
          :value="key"
        >
          {{ l('FILTER_' + key.toUpperCase()) }}
        </option>
      </select>
    </label>
    <label class="relative min-w-0">
      <span
        class="i-lucide-calendar-days absolute pointer-events-none left-3 top-3 z-10 size-4"
      />
      <select
        :value="days"
        :class="controls"
        :aria-label="l('PERIOD')"
        @change="emit('period', Number($event.target.value))"
      >
        <option v-for="n in [1, 7, 15, 30]" :key="n" :value="n">
          {{ n === 1 ? l('DAY') : l('LAST_DAYS', { count: n }) }}
        </option>
      </select>
    </label>
    <label class="relative">
      <span
        class="i-lucide-search pointer-events-none absolute left-3 top-3 z-10 size-4 text-n-slate-11"
      />
      <input
        v-model="filter"
        type="search"
        :class="controls"
        :placeholder="l(templates ? 'SEARCH_MODEL' : 'SEARCH_NUMBER')"
        :aria-label="l(templates ? 'SEARCH_MODEL' : 'SEARCH_NUMBER')"
      />
    </label>
  </div>
  <div
    :class="templates ? 'max-h-[16.5rem]' : 'max-h-[21rem]'"
    class="overflow-auto rounded-xl border border-n-weak bg-n-background shadow-sm"
  >
    <table
      class="!m-0 w-full min-w-[815px] !border-collapse text-left text-[13px] leading-snug text-n-slate-12 [&_td]:!px-3 [&_td]:!py-1.5 [&_th]:!px-3 [&_th]:!py-2.5"
    >
      <thead class="sticky top-0 z-10 bg-n-slate-2">
        <tr>
          <th
            v-for="key in [
              templates ? 'MODEL_BOX' : 'LINE_BOX',
              'META_QUALITY',
              'JRC',
              templates ? 'META_STATUS' : 'CONNECTION',
              'AVAILABILITY',
              templates ? 'ACTIONS' : 'LAST_READ',
            ]"
            :key="key"
            scope="col"
            class="text-left font-semibold"
          >
            {{ l(key) }}
          </th>
        </tr>
      </thead>
      <tbody>
        <tr
          v-for="r in visible"
          :key="r.key"
          class="cursor-pointer border-t border-n-weak hover:bg-n-alpha-1"
          :class="
            r.key === picked?.key
              ? r.official === 'RED' || r.risk === 'RED'
                ? '!bg-rose-50 dark:!bg-rose-950/40'
                : '!bg-emerald-50 dark:!bg-emerald-950/30'
              : ''
          "
          @click="diagnose(r.key)"
        >
          <td>
            <button
              type="button"
              class="flex items-center gap-2 text-left"
              :aria-pressed="r.key === picked?.key"
              @click.stop="diagnose(r.key)"
            >
              <span
                v-if="!templates"
                class="i-ri-whatsapp-line size-5 shrink-0 text-emerald-600"
              />
              <span>
                <strong class="block max-w-[230px] break-words">
                  {{ templates ? r.name : r.phone }}
                </strong>
                <span class="block text-xs leading-tight text-n-slate-11">
                  {{ r.box }}
                </span>
              </span>
            </button>
          </td>
          <td>
            <span class="inline-flex items-center gap-1.5">
              <span
                class="size-2.5 shrink-0 rounded-full"
                :class="dots[r.official]"
              />
              {{ r.meta }}
            </span>
          </td>
          <td>
            <span
              class="inline-flex items-center gap-1.5 font-medium"
              :class="ink[r.risk]"
            >
              <span
                class="size-2.5 shrink-0 rounded-full"
                :class="dots[r.risk]"
              />
              {{
                r.activity?.rows
                  ? r.risk === 'UNKNOWN'
                    ? l('NO_SENDS')
                    : riskLabels[r.risk]
                  : l('NO_DATA')
              }}
            </span>
          </td>
          <td>
            <span
              class="inline-flex items-center gap-1"
              :class="
                templates &&
                'rounded-full border px-2 py-0.5 text-xs font-semibold ' +
                  (r.model.status === 'APPROVED' && !unavailable
                    ? 'border-emerald-400 text-emerald-700 dark:text-emerald-300'
                    : 'border-n-weak')
              "
            >
              <span v-if="!templates" class="i-lucide-link size-4" />
              {{ r.status }}
            </span>
          </td>
          <td>
            <span
              class="inline-flex items-center gap-1.5 font-semibold"
              :class="
                ink[
                  {
                    blocked: 'RED',
                    available: 'GREEN',
                    limited: 'YELLOW',
                    unknown: 'UNKNOWN',
                  }[r.state]
                ]
              "
            >
              <span
                class="size-3.5 shrink-0"
                :class="
                  r.state === 'blocked' ? 'i-lucide-ban' : 'i-lucide-circle-dot'
                "
              />
              {{ r.label }}
            </span>
            <span
              v-if="!unavailable && r.model.internal_signal === 'YELLOW'"
              class="block text-xs text-amber-800 dark:text-amber-300"
            >
              {{ l('SLOW_LABEL') }}
            </span>
            <span
              v-if="!unavailable && r.model.internal_signal === 'RED'"
              class="block text-xs text-rose-700 dark:text-rose-300"
            >
              {{ l('REVIEW_LABEL') }}
            </span>
          </td>
          <td>
            <button
              v-if="templates"
              type="button"
              class="font-semibold text-emerald-800 dark:text-emerald-300"
              @click.stop="diagnose(r.key)"
            >
              {{ l('DETAILS') }}
            </button>
            <span v-else>{{ r.at ? date(r.at) : l('NEVER') }}</span>
          </td>
        </tr>
      </tbody>
    </table>
    <p v-if="!visible.length" class="p-5 text-center text-n-slate-11">
      {{ rows.length ? l('EMPTY_FILTER') : l('EMPTY') }}
    </p>
  </div>
  <div
    class="flex flex-wrap justify-between gap-2 text-xs text-n-slate-11"
    aria-live="polite"
  >
    <span>
      {{ l('RESULTS', { count: visible.length }) }} ·
      {{
        days === 1
          ? l('LAST_DAY')
          : message || (result ? date(result.at) + ' ' + l('ZONE') : '')
      }}
    </span>
    <button
      v-if="days !== 1"
      type="button"
      class="font-semibold text-emerald-700 dark:text-emerald-300"
      @click="emit('refresh')"
    >
      {{ l('UPDATE') }}
    </button>
  </div>
  <div v-if="picked" ref="details">
    <HealthDiagnosis
      :key="picked.key"
      :item="picked"
      :days="days"
      :unavailable="unavailable"
      @tab="emit('tab', $event)"
      @models="emit('models', picked.id)"
    />
  </div>
</template>
