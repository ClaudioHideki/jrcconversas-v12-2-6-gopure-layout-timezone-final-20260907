<script setup>
import { onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/jrcCampaigns';

defineProps({ campaigns: { type: Array, default: () => [] } });
const emit = defineEmits(['action', 'update']);
const now = ref(Date.now());
const days = ref(7);
const dayLabel = 'dias';
const cadenceFields = {
  idle_minutes: 'Sem campanha ativa',
  refresh_minutes: 'Campanha na próxima hora',
  running_minutes: 'Campanha em andamento',
};
const range = history =>
  history.filter(
    point =>
      !point.error &&
      point.at * 1000 >= now.value - days.value * 86400000 &&
      point.at * 1000 <= now.value + 60000
  );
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
const describe = row =>
  [row?.status, row?.availability].filter(Boolean).join(' · ');
const unavailable = ref(false);

const expired = sample =>
  unavailable.value ||
  sample.error ||
  now.value / 1000 - sample.at > 1800 ||
  sample.at > now.value / 1000 + 60;
const color = (sample, value, i) => {
  if (value === 'RED') return '🔴 Crítico';
  if (!i && expired(sample)) return '⚪ Desconhecido';
  return (
    { GREEN: '🟢 Saudável', YELLOW: '🟡 Atenção', RED: '🔴 Crítico' }[value] ||
    '⚪ Desconhecido'
  );
};
const bar = (point, name) => {
  const score = name ? point.templates?.[name] : point.number;
  const [height, backgroundColor] = {
    GREEN: ['100%', '#078468'],
    YELLOW: ['66%', '#c98804'],
    RED: ['33%', '#c92943'],
  }[score] || ['20%', '#8b94a3'];
  return { height, backgroundColor };
};
const rate = (count, total) =>
  total ? ((count / total) * 100).toFixed(1) + '%' : '—';
const { t } = useI18n();
const labelFor = key => t('JRC_CAMPAIGNS.QUALITY.' + key);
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
const selected = ref({});
const picked = (history, id) =>
  range(history).find(point => point.at === selected.value[id]) || history[0];
const activeRules = settings =>
  Object.entries(fields)
    .filter(([key]) => settings[key] > 0)
    .map(([key, label]) => label + ' · ' + settings[key]);
const date = at =>
  new Date(at * 1000).toLocaleString('pt-BR', {
    timeZone: 'America/Sao_Paulo',
  });
const run = async action => {
  if (busy.value) return;
  busy.value = true;
  if (action !== 'poll') note.value = '';
  try {
    const response = await api.health(
      action === 'poll' ? 'show' : action,
      rules.value
    );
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
      refresh_minutes: 15,
      pilot: 0,
      progressive: false,
      pause: [],
      ...response.data.settings,
    };
    selected.value = {};
    if (action === 'save') note.value = 'Configuração salva.';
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
  <section class="mb-4 rounded-xl border border-n-weak p-4">
    <h2 class="text-lg font-semibold">{{ labelFor('TITLE') }}</h2>
    <div class="my-3 flex flex-wrap gap-2">
      <button
        v-for="n in [7, 15, 30]"
        :key="n"
        type="button"
        :aria-pressed="days === n"
        class="rounded-lg border px-3 py-2"
        :class="days === n ? 'bg-emerald-700 text-white' : 'border-n-weak'"
        @click="
          days = n;
          selected = {};
        "
      >
        {{ n }} {{ dayLabel }}
      </button>
    </div>
    <p role="status">{{ busy ? 'Consultando…' : note }}</p>
    <div v-if="data" class="mt-3 grid gap-3">
      <div>
        {{ labelFor('BLOCKS') }} {{ data.blocked }}
        <button
          type="button"
          class="text-n-blue-11"
          :disabled="busy"
          @click="run('refresh')"
        >
          {{ labelFor('REFRESH') }}
        </button>
      </div>
      <section
        v-for="item in campaigns.filter(c =>
          ['running', 'paused'].includes(c.status)
        )"
        :key="item.id"
      >
        <strong>#{{ item.id }} · {{ item.name }}</strong>
        {{ item.last_error }}
        <button
          type="button"
          class="ml-2 text-n-blue-11"
          @click="
            $emit(
              'action',
              item,
              item.status === 'running' ? 'pause' : 'resume'
            )
          "
        >
          {{
            item.status === 'running'
              ? 'Pausar campanha'
              : 'Retomar após revisão'
          }}
        </button>
      </section>
      <div class="rounded-lg bg-n-alpha-1 p-2">
        <strong>{{ labelFor('SAVED') }}</strong>
        <p v-for="item in activeRules(data.settings)" :key="item">{{ item }}</p>
        <p v-if="!activeRules(data.settings).length">
          {{ labelFor('NO_LIMITS') }}
        </p>
        <p>
          {{ labelFor('REST') }} ·
          {{ data.settings.progressive ? 'Ativo' : 'Desativado' }}
        </p>
        <p>
          {{ labelFor('ADAPTIVE') }} ·
          {{ data.settings.adaptive ? 'Ativo' : 'Desativado' }}
        </p>
      </div>
      <details v-if="data.alerts?.length">
        <summary>{{ labelFor('ALERTS') }}</summary>
        <p v-for="([id, at, reason], i) in data.alerts" :key="i">
          {{ id }} · {{ date(Date.parse(at) / 1000) }} · {{ reason }}
        </p>
      </details>
      <p v-if="!data.settings.monitor" class="font-semibold text-amber-700">
        {{ 'Monitoramento desativado' }}
      </p>
      <div
        v-for="(box, id) in data.catalog"
        :key="id"
        class="rounded-lg border border-n-weak p-3"
      >
        <strong>{{ data.inboxes[id] }} · {{ box.phone }}</strong>
        <p>
          {{
            unavailable
              ? '⚪ Sem conexão com o servidor'
              : box.number.color + ' · ' + describe(box.number)
          }}
          · {{ box.minutes }} {{ labelFor('MINUTES') }}
        </p>
        <p v-if="!box.fresh">{{ '⚪ Dados antigos ou indisponíveis' }}</p>
        <p v-for="(model, name) in box.models" :key="name">
          {{ name }} ·
          {{ unavailable ? '⚪' : model.color + ' · ' + describe(model) }}
        </p>
      </div>
      <p v-if="!Object.keys(data.samples).length">{{ labelFor('EMPTY') }}</p>
      <section
        v-for="(history, id) in data.samples"
        :key="id"
        class="rounded-lg border border-n-weak p-3"
      >
        <strong>{{ data.inboxes[id] || 'Caixa removida' }}</strong>
        <div
          class="my-2 flex h-8 items-end gap-1 overflow-x-auto"
          :aria-label="labelFor('NUMBER_HISTORY')"
        >
          <button
            v-for="(point, i) in range(history)"
            :key="point.at"
            type="button"
            class="w-3 shrink-0 rounded-t"
            :style="bar(point)"
            :title="date(point.at) + ' · ' + color(point, point.number, i + 1)"
            @click="selected[id] = point.at"
          />
        </div>
        <select v-model="selected[id]" :aria-label="labelFor('NUMBER_HISTORY')">
          <option :value="undefined">{{ labelFor('LATEST') }}</option>
          <option
            v-for="(sample, i) in range(history)"
            :key="sample.at"
            :value="sample.at"
          >
            {{ date(sample.at) }} · {{ color(sample, sample.number, i) }}
          </option>
        </select>
        <div v-for="sample in [picked(history, id)]" :key="sample.at">
          <p>
            {{ labelFor('NUMBER') }}
            {{ color(sample, sample.number, sample !== history[0]) }} ·
            {{ sample.phone_id }} · {{ sample.status || 'UNKNOWN' }} ·
            {{ date(sample.at) }} {{ labelFor('ZONE') }} ·
            {{ labelFor('TIER') }} {{ sample.tier || 'UNKNOWN' }}
          </p>
          <p
            v-if="sample === history[0] && expired(sample)"
            class="text-n-ruby-11"
          >
            {{ sample.reason || labelFor('ERROR') }}
          </p>
          <div
            v-for="(score, name) in sample.templates"
            :key="name"
            class="my-2 border-t border-n-weak pt-2"
          >
            <div
              class="flex h-6 items-end gap-1 overflow-x-auto"
              :aria-label="name"
            >
              <button
                v-for="(point, i) in range(history)"
                v-show="point.templates?.[name]"
                :key="point.at"
                type="button"
                class="w-3 shrink-0 rounded-t"
                :style="bar(point, name)"
                :title="
                  date(point.at) +
                  ' · ' +
                  color(point, point.templates?.[name], i + 1)
                "
                @click="selected[id] = point.at"
              />
            </div>
            {{ name }} · {{ sample.details?.[name]?.category || '—' }} ·
            {{ sample.details?.[name]?.status || 'UNKNOWN' }} ·
            {{ color(sample, score, sample !== history[0]) }}
          </div>
          <details v-if="sample.activity">
            <summary>{{ labelFor('ACTIVITY') }}</summary>
            <p>
              {{ labelFor('ACTIVE') }} ·
              {{ sample.activity.active.join(', ') || '—' }}
            </p>
            <p>
              {{ labelFor('REPEATED') }} · {{ sample.activity.repeated }} ·
              {{ labelFor('WITHDRAWALS') }} · {{ sample.activity.withdrawals }}
            </p>
            <p
              v-for="row in sample.activity.rows"
              :key="row.campaign + row.template"
            >
              #{{ row.campaign }} · {{ row.template }} · {{ row.sent }}
              {{ labelFor('SENT') }} ({{ row.hour }} {{ labelFor('HOUR') }}) ·
              {{ row.delivered }} {{ labelFor('DELIVERED') }} ({{
                rate(row.delivered, row.sent)
              }}) · {{ row.read }} {{ labelFor('READ') }} ({{
                rate(row.read, row.sent)
              }}) · {{ row.replied }} {{ labelFor('REPLIED') }} ({{
                rate(row.replied, row.sent)
              }}) · {{ row.failed }} {{ labelFor('FAILED') }}
              <span v-for="(n, code) in row.errors" :key="code">
                · {{ code }} ({{ n }})
              </span>
            </p>
            <p>
              {{ labelFor('CAUTION') }}
            </p>
          </details>
        </div>
      </section>
      <fieldset :disabled="busy" class="grid gap-3">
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
            {{ color }}
          </label>
        </div>
        <p>{{ labelFor('COLORS') }}</p>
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
