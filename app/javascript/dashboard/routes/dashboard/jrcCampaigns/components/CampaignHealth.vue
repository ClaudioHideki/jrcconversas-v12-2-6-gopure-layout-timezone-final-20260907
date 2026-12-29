<script setup>
import HealthHistory from './HealthHistory.vue';
import HealthOverview from './HealthOverview.vue';
import HealthCatalog from './HealthCatalog.vue';
import { date, statusLabel, useHealthLabels } from './healthPresentation';
import HealthRecipients from './HealthRecipients.vue';
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';

import api from 'dashboard/api/jrcCampaigns';

defineProps({ campaigns: { type: Array, default: () => [] } });
const emit = defineEmits(['action', 'update', 'blacklist', 'report']);
const now = ref(Date.now());
const cadenceFields = {
  idle_minutes: 'Sem campanha ativa',
  refresh_minutes: 'Campanha na próxima hora',
  running_minutes: 'Campanha em andamento',
};
const badge = result => {
  const all = Object.values(result.catalog || {}).flatMap(box => [
    box.number,
    ...Object.values(box.models),
  ]);
  const problem = row =>
    ['RED'].includes(row.color) ||
    ['PAUSED', 'DISABLED', 'REJECTED', 'DISCONNECTED', 'BANNED'].includes(
      row.status
    );
  if (all.some(problem)) return '🔴';
  if (all.some(row => row.color === 'YELLOW')) return '🟡';
  if (
    !result.settings.monitor ||
    !all.length ||
    all.some(
      row =>
        row.color !== 'GREEN' || !['APPROVED', 'CONNECTED'].includes(row.status)
    )
  )
    return '⚪';
  return '🟢';
};

const tabs = [
  'Visão geral',
  'Números',
  'Templates',
  'Destinatários',
  'Histórico',
  'Configurações',
];

const tab = ref(tabs[0]);
const assessmentDays = ref(7);
const historyResult = ref(null);
const historyMessage = ref('');
let requestId = 0;
const loadActivity = async () => {
  requestId += 1;
  const id = requestId;
  historyResult.value = null;
  historyMessage.value = '';
  if (
    assessmentDays.value === 1 ||
    !['Números', 'Templates'].includes(tab.value)
  )
    return;
  historyMessage.value = 'Consultando envios…';
  try {
    const { data: result } = await api.healthActivity(assessmentDays.value);
    if (requestId !== id) return;
    if (!result.activity || result.days !== assessmentDays.value)
      throw new Error();
    historyResult.value = result;
    historyMessage.value = '';
  } catch {
    if (requestId === id)
      historyMessage.value =
        'Histórico indisponível. Tente atualizar a avaliação.';
  }
};
watch([tab, assessmentDays], loadActivity);

const unavailable = ref(false);
const labelFor = useHealthLabels();
const initialBox = ref('');
const isCatalog = computed(() => ['Números', 'Templates'].includes(tab.value));
function switchTab(key, box = '') {
  initialBox.value = box;
  tab.value = key;
}
const data = ref(null);
const busy = ref(false);
const note = ref('');
const fields = {
  pilot: 'Máximo do piloto para modelos sem classificação',
  weekly: 'Mensagens por número em 7 dias',
  monthly: 'Mensagens por número em 30 dias',
  failure_percent: 'Pausar a partir de falhas no lote (%)',
  portfolio: 'Contatos únicos em 24h por portfólio configurado ou conta',
  frequency: 'Mensagens por número em 24h',
  batch: 'Mensagens por lote',
  interval: 'Intervalo entre lotes (min)',
  initial: 'Lote inicial no modo adaptativo',
  growth: 'Acréscimo por 100 entregas confirmadas',
  reduction: 'Redução do lote e aumento do intervalo no amarelo (%)',
  spacing: 'Intervalo entre mensagens da caixa (s)',
  observe: 'Observação adicional entre lotes (s)',
  rest_hours: 'Descanso mínimo por contato (h)',
};
const rules = ref({});

const lastSync = computed(() =>
  Math.max(
    0,
    ...Object.values(data.value.samples).map(history => history[0]?.at || 0)
  )
);
const subtitles = [
  'OVERVIEW_SUB',
  'NUMBERS_SUB',
  'MODELS_SUB',
  'RECIPIENTS_SUB',
  'HISTORY_SUB',
  'CONFIG_SUB',
];
const proposal = ref(null);
const baseline = ref('');
const changedElsewhere = computed(
  () => data.value && baseline.value !== JSON.stringify(data.value.settings)
);
function recommend() {
  const saved = rules.value;
  const batch = Math.min(saved.batch || 150, 150);
  const next = {
    ...saved,
    monitor: true,
    internal_guard: true,
    progressive: true,
    adaptive: true,
    pause: [...new Set([...saved.pause, 'RED'])],
    batch,
    initial: Math.min(saved.initial || 50, batch, 50),
    growth: saved.growth || 25,
    interval: Math.max(saved.interval || 0, 10),
    reduction: Math.max(saved.reduction || 0, 50),
  };
  Object.entries({
    pilot: 50,
    frequency: 1,
    weekly: 3,
    monthly: 8,
    failure_percent: 10,
  }).forEach(([key, max]) => {
    next[key] = Math.min(saved[key] || max, max);
  });
  proposal.value = next;
}

const activeRules = settings =>
  Object.entries(fields)
    .filter(([key]) => settings[key] > 0)
    .map(([key, label]) => label + ' · ' + settings[key]);
const run = async (action, settings = rules.value) => {
  if (busy.value || (action === 'save' && changedElsewhere.value)) return;
  busy.value = true;
  if (action !== 'poll') note.value = '';
  try {
    const response = await api.health(
      action === 'poll' ? 'show' : action,
      settings
    );
    if (action === 'refresh') loadActivity();
    unavailable.value = false;
    emit('update', {
      catalog: response.data.catalog,
      indicator: badge(response.data),
      alerts: response.data.alerts?.length,
    });
    if (action === 'poll' || action === 'refresh') {
      data.value = response.data;
      return;
    }
    data.value = response.data;
    baseline.value = JSON.stringify(response.data.settings);
    rules.value = {
      overrides: {},
      idle_minutes: 30,
      running_minutes: 5,
      weekly: 0,
      monthly: 0,
      failure_percent: 0,
      official: false,
      adaptive: false,
      portfolio: 0,
      frequency: 0,
      batch: 0,
      interval: 0,
      monitor: false,
      internal_guard: false,
      refresh_minutes: 15,
      pilot: 0,
      progressive: false,
      pause: [],
      ...JSON.parse(JSON.stringify(response.data.settings)),
    };

    if (action === 'save') {
      proposal.value = null;
      note.value = 'Configuração salva.';
    }
  } catch (e) {
    if (action !== 'save') {
      unavailable.value = true;
      emit('update', { indicator: '⚪', alerts: data.value?.alerts?.length });
    }
    note.value =
      e.response?.data?.errors?.[0] ||
      'Não foi possível consultar ou salvar a configuração.';
  } finally {
    busy.value = false;
  }
};
const timer = setInterval(() => {
  now.value = Date.now();
  if (!busy.value) run(data.value ? 'poll' : 'show');
}, 15000);
onMounted(() => run('show'));
onUnmounted(() => clearInterval(timer));
</script>

<template>
  <section class="mb-5 min-w-0 text-sm text-n-slate-12">
    <p v-if="!data || note" class="mb-2" role="status">
      {{ busy ? labelFor('BUSY') : note }}
    </p>
    <div
      v-if="data"
      class="grid min-w-0 grid-cols-1"
      :class="isCatalog ? 'gap-3' : 'gap-4'"
    >
      <header class="flex flex-wrap items-center justify-between gap-3">
        <div class="flex items-center gap-3">
          <span
            v-if="isCatalog"
            class="i-ri-whatsapp-line size-9 shrink-0 text-emerald-600"
          />
          <div>
            <h2
              class="text-2xl font-bold tracking-tight"
              :class="!isCatalog && 'lg:text-3xl'"
            >
              {{ labelFor('TITLE') }}
            </h2>
            <p class="mt-0.5 text-n-slate-11">
              {{ labelFor(subtitles[tabs.indexOf(tab)]) }}
            </p>
          </div>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <span
            v-if="!isCatalog || unavailable || !data.settings.monitor"
            class="inline-flex items-center gap-2 rounded-full px-3 py-2 text-xs font-semibold"
            :class="
              !unavailable && data.settings.monitor
                ? 'bg-emerald-50 text-emerald-900'
                : 'bg-amber-50 text-amber-900'
            "
          >
            <span
              class="size-2.5 rounded-full"
              :class="
                !unavailable && data.settings.monitor
                  ? 'bg-emerald-500'
                  : 'bg-amber-500'
              "
            />
            {{
              unavailable
                ? labelFor('NO_CONNECTION')
                : labelFor(data.settings.monitor ? 'MONITOR_ON' : 'MONITOR_OFF')
            }}
            <span v-if="tab === 'Histórico'">
              · {{ data.blocked }} {{ labelFor('BLOCK_COUNT') }}
            </span>
          </span>
          <span
            v-else-if="tab === 'Números' && lastSync"
            class="text-xs text-n-slate-11"
          >
            {{ labelFor('LAST_SYNC') }} · {{ date(lastSync) }}
            {{ labelFor('ZONE') }}
          </span>
          <button
            type="button"
            class="flex items-center gap-2 rounded-lg border border-emerald-700 px-3 py-2 font-semibold text-emerald-800 shadow-sm hover:bg-emerald-50 dark:text-emerald-300 dark:hover:bg-emerald-950"
            :disabled="busy"
            :class="
              tab === 'Histórico' &&
              'bg-emerald-800 !text-white hover:!bg-emerald-900'
            "
            @click="run('refresh')"
          >
            <span
              class="i-lucide-refresh-cw size-4"
              :class="busy && 'animate-spin'"
            />
            {{ labelFor('REFRESH') }}
          </button>
          <button
            v-if="isCatalog"
            type="button"
            class="flex items-center gap-2 rounded-lg bg-emerald-800 px-3 py-2 font-semibold text-white shadow-sm hover:bg-emerald-900"
            @click="switchTab('Configurações')"
          >
            <span class="i-lucide-shield-check size-4" />
            {{ labelFor('CONFIGURE') }}
          </button>
          <button
            v-else-if="tab !== 'Histórico'"
            type="button"
            class="flex items-center gap-2 rounded-lg bg-emerald-800 px-3 py-2 font-semibold text-white shadow-sm hover:bg-emerald-900 disabled:opacity-50"
            :disabled="busy || unavailable || changedElsewhere"
            @click="recommend"
          >
            <span class="i-lucide-shield-check size-4" />
            {{ labelFor('RECOMMEND') }}
          </button>
        </div>
      </header>
      <p v-if="changedElsewhere" role="alert">
        {{
          'As regras foram alteradas em outra sessão. Recarregue a página antes de salvar.'
        }}
      </p>
      <section v-if="proposal" class="rounded-lg border border-n-weak p-4">
        <h3 class="font-semibold">
          {{ 'Revisar proteção para toda a conta' }}
        </h3>
        <p>
          {{
            'Ao confirmar, você salva também as edições atuais. As regras afetam campanhas agendadas e em andamento. Podem pausar envios, estender a duração ou pular contatos.'
          }}
        </p>
        <p>
          {{
            'Monitoramento ativo, semáforo interno do JRC por template, pausa no vermelho, descanso progressivo e lotes adaptativos. Limites específicos das caixas continuam valendo.'
          }}
        </p>
        <p>
          {{ 'Pausar em' }} · {{ proposal.pause.map(statusLabel).join(', ') }}
        </p>
        <p v-if="!proposal.pause.includes('UNKNOWN')">
          {{
            'Sem leitura recente, a ausência de classificação por si só não pausa os envios. O piloto exige template aprovado e consulta recente.'
          }}
        </p>
        <p v-else>
          {{ 'A pausa por qualidade desconhecida prevalece sobre o piloto.' }}
        </p>
        <p v-for="(limits, id) in proposal.overrides" :key="id">
          {{ data.inboxes[id] }} ·
          {{
            Object.entries(limits)
              .map(([key, value]) => fields[key] + ' ' + value)
              .join(' · ')
          }}
        </p>
        <ul class="my-3 grid gap-1 md:grid-cols-2">
          <li v-for="line in activeRules(proposal)" :key="line">{{ line }}</li>
        </ul>
        <button
          type="button"
          class="rounded-lg bg-emerald-700 px-3 py-2 text-white"
          :disabled="busy || unavailable || changedElsewhere"
          @click="run('save', proposal)"
        >
          {{ 'Confirmar ativação' }}
        </button>
        <button
          type="button"
          class="ml-4"
          :disabled="busy"
          @click="proposal = null"
        >
          {{ 'Cancelar' }}
        </button>
      </section>

      <nav class="flex min-w-0 gap-1 overflow-x-auto border-b border-n-weak">
        <button
          v-for="name in tabs"
          :key="name"
          type="button"
          class="shrink-0 border-b-[3px] px-3 py-2.5 font-medium transition-colors hover:text-emerald-700 sm:px-4"
          :aria-pressed="tab === name"
          :class="
            tab === name
              ? isCatalog
                ? 'mb-1 rounded-lg border-emerald-700 bg-emerald-700 !font-semibold text-white hover:text-white'
                : 'border-emerald-700 !font-bold text-emerald-800 dark:text-emerald-300'
              : 'border-transparent'
          "
          @click="switchTab(name)"
        >
          {{ name }}
        </button>
      </nav>
      <HealthOverview
        v-if="tab === 'Visão geral'"
        :data="data"
        :campaigns="campaigns"
        :limits="activeRules(data.settings)"
        :unavailable="unavailable"
        @tab="switchTab"
        @report="emit('report', $event)"
        @blacklist="emit('blacklist')"
        @action="(item, action) => emit('action', item, action)"
      />
      <HealthCatalog
        v-if="isCatalog"
        :key="tab"
        :data="data"
        :initial-box="initialBox"
        :templates="tab === 'Templates'"
        :unavailable="unavailable"
        :disabled="busy || unavailable || changedElsewhere"
        :days="assessmentDays"
        :result="historyResult"
        :message="historyMessage"
        @period="assessmentDays = $event"
        @refresh="loadActivity"
        @recommend="recommend"
        @tab="switchTab"
        @blacklist="emit('blacklist')"
        @models="switchTab('Templates', $event)"
      />
      <HealthRecipients v-if="tab === 'Destinatários'" :campaigns="campaigns" />
      <HealthHistory
        v-if="tab === 'Histórico'"
        :data="data"
        :now="now"
        :unavailable="unavailable"
      />
      <fieldset
        v-if="tab === 'Configurações'"
        :disabled="busy || !!proposal || changedElsewhere"
        class="grid gap-3"
      >
        <legend class="font-medium">{{ labelFor('RULES') }}</legend>
        <label>
          <input
            v-model="rules.monitor"
            type="checkbox"
            @change="!rules.monitor && (rules.official = false)"
          />
          {{ labelFor('MONITOR') }}
        </label>
        <label v-for="(label, key) in cadenceFields" :key="key">
          {{ label }}
          <select v-model="rules[key]" :disabled="!rules.monitor">
            <option
              v-for="minutes in [5, 10, 15, 20, 30]"
              :key="minutes"
              :value="minutes"
            >
              {{ minutes }} {{ labelFor('MINUTES') }}
            </option>
          </select>
        </label>
        <p>
          {{
            data.settings.monitor
              ? 'Monitoramento ativo · Vermelho pausa o envio'
              : 'Monitoramento desativado'
          }}
        </p>
        <p>{{ labelFor('PILOT') }}</p>
        <label>
          <input
            v-model="rules.official"
            type="checkbox"
            :disabled="!rules.monitor"
          />
          {{ labelFor('OFFICIAL') }}
        </label>
        <div>
          {{ labelFor('STOP') }}
          <label
            v-for="color in ['YELLOW', 'RED', 'UNKNOWN']"
            :key="color"
            class="ml-2"
          >
            <input v-model="rules.pause" type="checkbox" :value="color" />
            {{ statusLabel(color) }}
          </label>
        </div>
        <p>{{ labelFor('COLORS') }}</p>
        <label>
          <input v-model="rules.internal_guard" type="checkbox" />
          {{ 'Ativar proteção automática pelo semáforo do JRC' }}
        </label>
        <p>
          {{
            'Por template e caixa nos últimos 7 dias. Uma recusa (131050) pausa a campanha. Outras falhas ou envios sem nenhuma entrega reduzem o ritmo. Redução padrão de 50% quando o campo está zerado, com intervalo mínimo de 2 segundos no amarelo. As pausas da Meta e da conta continuam valendo.'
          }}
        </p>
        <label>
          <input v-model="rules.adaptive" type="checkbox" />
          {{ labelFor('ADAPTIVE') }}
        </label>
        <label>
          <input v-model="rules.progressive" type="checkbox" />
          {{ labelFor('REST') }}
        </label>
        <div class="grid gap-3 md:grid-cols-2">
          <label v-for="(label, key) in fields" :key="key">
            {{ label }}
            <input v-model.number="rules[key]" type="number" min="0" step="1" />
          </label>
        </div>
        <details v-for="(name, id) in data.inboxes" :key="id">
          <summary>{{ labelFor('OVERRIDES') }} · {{ name }}</summary>
          <button
            v-if="!rules.overrides[id]"
            type="button"
            @click="rules.overrides[id] = {}"
          >
            {{ labelFor('CUSTOM') }}
          </button>
          <div v-else class="grid gap-3 md:grid-cols-2">
            <label v-for="(label, key) in fields" :key="key">
              {{ label }}
              <input
                type="number"
                min="0"
                step="1"
                :placeholder="String(rules[key] || 0)"
                :value="rules.overrides[id][key]"
                @input="
                  $event.target.value === ''
                    ? delete rules.overrides[id][key]
                    : (rules.overrides[id][key] = $event.target.valueAsNumber)
                "
              />
            </label>
            <button type="button" @click="delete rules.overrides[id]">
              {{ labelFor('DEFAULTS') }}
            </button>
          </div>
        </details>
        <p>{{ labelFor('POLICY') }}</p>
        <button
          type="button"
          class="justify-self-start rounded-lg bg-n-blue-9 px-3 py-2 text-white"
          @click="run('save')"
        >
          {{ labelFor('SAVE') }}
        </button>
      </fieldset>
    </div>
  </section>
</template>
