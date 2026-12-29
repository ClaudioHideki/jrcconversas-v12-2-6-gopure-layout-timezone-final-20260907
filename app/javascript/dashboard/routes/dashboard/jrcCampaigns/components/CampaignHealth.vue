<script setup>
import HealthAssessment from './HealthAssessment.vue';
import QualityTimeline from './QualityTimeline.vue';
import HealthRecipients from './HealthRecipients.vue';
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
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

const tabs = [
  'Visão geral',
  'Números',
  'Templates',
  'Destinatários',
  'Histórico',
  'Configurações',
];
const alertsPanel = ref(null);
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

const searchLabel = 'Buscar template';
const boxLabel = 'Filtrar por número';
const filter = ref('');
const boxFilter = ref('');
const statusLabel = value =>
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
const historyBox = ref('');
const historyModel = ref({});
const historyNames = history =>
  [
    ...new Set(
      range(history).flatMap(point => Object.keys(point.templates || {}))
    ),
  ].sort();
const tierLabel = value =>
  ({
    TIER_50: '50',
    TIER_250: '250',
    TIER_2K: '2.000',
    TIER_10K: '10.000',
    TIER_100K: '100.000',
    TIER_UNLIMITED: 'Sem limite informado pela faixa',
  })[value] || 'Sem informação';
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
const catalog = computed(() => Object.entries(data.value?.catalog || {}));
const models = computed(() =>
  catalog.value.flatMap(([id, box]) =>
    Object.entries(box.models).map(([name, model]) => ({ id, name, model }))
  )
);
const visibleModels = computed(() =>
  models.value.filter(
    ({ id, name }) =>
      (!boxFilter.value || id === boxFilter.value) &&
      name.toLowerCase().includes(filter.value.trim().toLowerCase())
  )
);
const rating = (id, row) =>
  color(data.value.samples[id]?.[0] || { error: true }, row.color, 0);
const proposal = ref(null);
const baseline = ref('');
const changedElsewhere = computed(
  () => data.value && baseline.value !== JSON.stringify(data.value.settings)
);
const explain = message =>
  message?.replace(
    /\b(RED|GREEN|YELLOW|UNKNOWN|PAUSED|DISABLED|REJECTED|DISCONNECTED|BANNED)\b/g,
    statusLabel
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

const selected = ref({});
const picked = (history, id) =>
  range(history).find(point => point.at === selected.value[id]) ||
  range(history)[0];
const activeRules = settings =>
  Object.entries(fields)
    .filter(([key]) => settings[key] > 0)
    .map(([key, label]) => label + ' · ' + settings[key]);
const date = at =>
  new Date(at * 1000).toLocaleString('pt-BR', {
    timeZone: 'America/Sao_Paulo',
  });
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
    selected.value = {};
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
  <section class="mb-4 rounded-xl border border-n-weak p-4">
    <h2 class="text-lg font-semibold">{{ labelFor('TITLE') }}</h2>
    <p role="status">{{ busy ? 'Consultando…' : note }}</p>
    <div v-if="data" class="mt-3 grid min-w-0 grid-cols-1 gap-3">
      <p v-if="changedElsewhere" role="alert">
        {{
          'As regras foram alteradas em outra sessão. Recarregue a página antes de salvar.'
        }}
      </p>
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

      <div
        class="flex flex-wrap items-center justify-between gap-3 rounded-lg bg-n-alpha-1 p-3"
      >
        <strong>
          {{
            unavailable
              ? 'Sem conexão com o servidor'
              : data.settings.monitor
                ? 'Monitoramento ativo'
                : 'Monitoramento desativado'
          }}
        </strong>
        <button
          type="button"
          class="rounded-lg bg-emerald-700 px-4 py-2 text-white"
          :disabled="busy || unavailable || changedElsewhere"
          @click="recommend"
        >
          {{ 'Ativar proteção recomendada' }}
        </button>
      </div>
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
      <nav class="flex flex-wrap gap-2 border-b border-n-weak pb-2">
        <button
          v-for="name in tabs"
          :key="name"
          type="button"
          class="rounded-lg px-3 py-2 font-medium"
          :aria-pressed="tab === name"
          :class="tab === name ? 'bg-emerald-700 text-white' : 'bg-n-alpha-1'"
          @click="tab = name"
        >
          {{ name }}
        </button>
      </nav>
      <template v-if="tab === 'Visão geral'">
        <p class="rounded-lg bg-n-alpha-1 p-3">
          {{
            'Listas de WhatsApp · A prévia exclui bloqueados e recusas. Antes de enviar, o JRC consulta novamente os bloqueios e aplica as regras configuradas de frequência e descanso. A avaliação interna é informativa.'
          }}
        </p>
        <div class="grid gap-3 md:grid-cols-3">
          <button
            v-for="[name, count] in [
              ['Números', catalog.length],
              ['Templates', models.length],
              ['Alertas', data.alerts?.length || 0],
            ]"
            :key="name"
            type="button"
            class="rounded-lg border border-n-weak p-4 text-left"
            @click="
              name === 'Alertas' ? (alertsPanel.open = true) : (tab = name)
            "
          >
            {{ name }}
            <strong class="block text-2xl">{{ count }}</strong>
          </button>
        </div>
        <section
          v-for="item in campaigns.filter(c =>
            ['running', 'paused'].includes(c.status)
          )"
          :key="item.id"
        >
          <strong>#{{ item.id }} · {{ item.name }}</strong>
          {{ explain(item.last_error) }}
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
          <p v-for="item in activeRules(data.settings)" :key="item">
            {{ item }}
          </p>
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
        <details ref="alertsPanel">
          <summary>{{ labelFor('ALERTS') }}</summary>
          <p v-if="!data.alerts?.length">{{ 'Sem alertas recentes.' }}</p>
          <p v-for="([id, at, reason], i) in data.alerts" :key="i">
            {{ id }} · {{ date(Date.parse(at) / 1000) }} · {{ explain(reason) }}
          </p>
        </details>
      </template>
      <template v-if="tab === 'Números' || tab === 'Templates'">
        <p class="rounded-lg bg-n-alpha-1 p-3">
          {{
            'A Meta informa a qualidade e o status. O JRC destaca recusas em vermelho e restrições, falhas ou envios sem entrega em amarelo. O período selecionado serve para análise. A proteção automática usa sempre os últimos 7 dias por template e caixa. Confira os bloqueios em Disponibilidade. Um template aprovado pode estar sem classificação.'
          }}
        </p>
        <div class="flex flex-wrap items-center gap-2">
          <strong>{{ 'Avaliação do JRC' }}</strong>
          <button
            v-for="n in [1, 7, 15, 30]"
            :key="n"
            type="button"
            class="rounded-md px-3 py-1"
            :class="
              assessmentDays === n
                ? 'bg-emerald-700 text-white'
                : 'bg-n-alpha-1'
            "
            :aria-pressed="assessmentDays === n"
            @click="assessmentDays = n"
          >
            {{ n === 1 ? '24 h' : n + ' dias' }}
          </button>
          <span v-if="assessmentDays === 1">
            {{ '24 horas anteriores à última consulta da Meta' }}
          </span>
          <template v-else>
            <span aria-live="polite">
              {{
                historyMessage ||
                (historyResult
                  ? 'Até ' + date(historyResult.at) + ' (Brasília)'
                  : '')
              }}
            </span>
            <button type="button" class="text-n-blue-11" @click="loadActivity">
              {{ 'Atualizar avaliação' }}
            </button>
          </template>
        </div>
        <p v-if="tab === 'Templates'" class="font-semibold">
          {{
            data.settings.internal_guard
              ? 'Proteção automática do JRC ativa · 7 dias'
              : 'Proteção automática do JRC desativada · Ative em Configurações'
          }}
        </p>
        <p v-if="!catalog.length">{{ labelFor('EMPTY') }}</p>
        <div v-if="tab === 'Templates'" class="flex flex-wrap gap-2">
          <input
            v-model="filter"
            type="search"
            :placeholder="searchLabel"
            :aria-label="searchLabel"
          />
          <select v-model="boxFilter" :aria-label="boxLabel">
            <option value="">{{ 'Todos os números' }}</option>
            <option v-for="[id, box] in catalog" :key="id" :value="id">
              {{ data.inboxes[id] }} · {{ box.phone }}
            </option>
          </select>
        </div>
        <div v-if="catalog.length" class="min-w-0 overflow-x-auto">
          <table class="w-full text-left text-sm">
            <thead class="bg-n-alpha-1">
              <tr>
                <th
                  v-for="title in [
                    tab === 'Números' ? 'Número e caixa' : 'Template e caixa',
                    'Qualidade oficial da Meta',
                    'Avaliação interna do JRC',
                    'Status na Meta',
                    'Disponibilidade',
                    'Última consulta (Brasília)',
                  ]"
                  :key="title"
                  class="p-3"
                >
                  {{ title }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="{ id, name, model } in tab === 'Templates'
                  ? visibleModels
                  : catalog.map(([key, box]) => ({
                      id: key,
                      name: box.phone,
                      model: box.number,
                    }))"
                :key="id + '-' + name"
                class="border-b border-n-weak"
              >
                <td class="p-3">
                  <strong>{{ name }}</strong>
                  <div>{{ data.inboxes[id] }}</div>
                </td>
                <td class="p-3">
                  {{
                    unavailable
                      ? 'Sem conexão'
                      : !data.catalog[id].fresh && model.color !== 'RED'
                        ? 'Sem leitura recente'
                        : model.color === 'UNKNOWN'
                          ? 'Sem classificação'
                          : rating(id, model)
                  }}
                </td>
                <td class="p-3">
                  <HealthAssessment
                    v-if="
                      assessmentDays === 1
                        ? !unavailable && data.catalog[id].fresh
                        : historyResult
                    "
                    :days="assessmentDays"
                    :activity="
                      assessmentDays === 1
                        ? data.samples[id]?.[0]?.activity
                        : historyResult.activity[id]
                    "
                    :model="tab === 'Templates' ? name : ''"
                  />
                  <span v-else>
                    {{ historyMessage || 'Aguardando atualização' }}
                  </span>
                </td>
                <td class="p-3">
                  {{ unavailable ? '—' : statusLabel(model.status) }}
                </td>
                <td class="p-3">
                  <strong
                    v-if="!unavailable && model.internal_signal === 'RED'"
                    class="block text-red-700"
                  >
                    {{ 'JRC · Pausa por recusa em 7 dias' }}
                  </strong>
                  <strong
                    v-if="!unavailable && model.internal_signal === 'YELLOW'"
                    class="block text-amber-700"
                  >
                    {{ 'JRC · Ritmo reduzido se o envio for permitido' }}
                  </strong>
                  <strong
                    v-if="
                      !unavailable &&
                      model.availability?.startsWith(
                        'Proteção de qualidade WhatsApp:'
                      )
                    "
                    class="block text-red-700"
                  >
                    {{ 'Envio bloqueado pela configuração' }}
                  </strong>
                  <strong
                    v-else-if="
                      !unavailable &&
                      model.availability?.includes(
                        'em vermelho. Revise antes de retomar.'
                      )
                    "
                    class="block text-red-700"
                  >
                    {{ 'Envio bloqueado por qualidade crítica' }}
                  </strong>
                  {{
                    unavailable
                      ? 'Sem confirmação recente'
                      : explain(model.availability)
                  }}
                  <div v-if="!data.catalog[id].fresh">
                    {{ 'Dados antigos ou indisponíveis' }}
                  </div>
                </td>
                <td class="p-3">
                  {{
                    data.samples[id]?.[0]?.at
                      ? date(data.samples[id][0].at)
                      : 'Sem consulta'
                  }}
                  <div>
                    {{ data.catalog[id].minutes }} {{ labelFor('MINUTES') }}
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
          <p v-if="tab === 'Templates' && !visibleModels.length">
            {{ 'Nenhum template encontrado.' }}
          </p>
        </div>
      </template>
      <HealthRecipients v-if="tab === 'Destinatários'" :campaigns="campaigns" />
      <template v-if="tab === 'Histórico'">
        <label>
          {{ 'Número de envio' }}
          <select v-model="historyBox">
            <option value="">{{ 'Todos os números' }}</option>
            <option v-for="(_, id) in data.samples" :key="id" :value="id">
              {{ data.inboxes[id] || 'Caixa removida' }}
            </option>
          </select>
        </label>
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
              historyModel = {};
            "
          >
            {{ n }} {{ dayLabel }}
          </button>
        </div>
        <p v-if="!Object.keys(data.samples).length">{{ labelFor('EMPTY') }}</p>
        <section
          v-for="(history, id) in data.samples"
          v-show="!historyBox || historyBox === id"
          :key="id"
          class="min-w-0 rounded-lg border border-n-weak p-3"
        >
          <strong>{{ data.inboxes[id] || 'Caixa removida' }}</strong>
          <p v-if="!range(history).length">
            {{ '⚪ Desconhecido · '
            }}{{ history[0]?.reason || 'Sem consulta válida no período.' }}
          </p>

          <p
            v-if="history[0]?.error && range(history).length"
            class="text-amber-700"
          >
            {{ 'A última consulta falhou. Mostrando leituras anteriores.' }}
            {{ history[0].reason }}
          </p>
          <p>{{ 'Qualidade oficial da Meta · Número' }}</p>
          <p v-if="range(history).length" class="text-xs">
            {{ '🟢 Saudável · 🟡 Atenção · 🔴 Crítico · ⚪ Sem classificação' }}
          </p>
          <p>
            {{
              'Cada faixa representa uma consulta, da mais antiga para a mais recente. Selecione uma faixa para ver os dados daquele horário.'
            }}
          </p>
          <QualityTimeline
            :history="range(history)"
            :selected="picked(history, id)?.at"
            @select="selected[id] = $event"
          />
          <select
            v-model="selected[id]"
            :aria-label="labelFor('NUMBER_HISTORY')"
          >
            <option :value="undefined">{{ labelFor('LATEST') }}</option>
            <option
              v-for="sample in range(history)"
              :key="sample.at"
              :value="sample.at"
            >
              {{ date(sample.at) }} · {{ color(sample, sample.number, true) }}
            </option>
          </select>
          <div
            v-for="sample in range(history).length ? [picked(history, id)] : []"
            :key="sample.at"
          >
            <p>
              {{ labelFor('NUMBER') }}
              {{ color(sample, sample.number, true) }} ·
              {{ statusLabel(sample.status) }} · {{ date(sample.at) }}
              {{ labelFor('ZONE') }} · {{ labelFor('TIER') }}
              {{ tierLabel(sample.tier) }}
            </p>
            <p
              v-if="sample === history[0] && expired(sample)"
              class="text-n-ruby-11"
            >
              {{ sample.reason || labelFor('ERROR') }}
            </p>

            <h3 class="mt-4 font-semibold">
              {{ 'Avaliação interna do JRC · Número' }}
            </h3>
            <HealthAssessment expanded :activity="sample.activity" />
            <div
              v-if="historyNames(history).length"
              class="mt-4 border-t border-n-weak pt-3"
            >
              <label>
                {{ 'Histórico por template' }}
                <select v-model="historyModel[id]">
                  <option :value="undefined">
                    {{ 'Todos os templates da leitura' }}
                  </option>
                  <option
                    v-for="name in historyNames(history)"
                    :key="name"
                    :value="name"
                  >
                    {{ name }}
                  </option>
                </select>
              </label>
              <div v-if="historyModel[id]">
                <strong>{{ 'Qualidade oficial da Meta · Template' }}</strong>
                <QualityTimeline
                  :history="range(history)"
                  :model="historyModel[id]"
                  :selected="sample.at"
                  @select="selected[id] = $event"
                />
                <p v-if="!sample.templates?.[historyModel[id]]">
                  {{
                    'Template sem leitura neste horário. Selecione outra consulta.'
                  }}
                </p>
                <h3 class="font-semibold">
                  {{ 'Avaliação interna do JRC · Template' }}
                </h3>
                <HealthAssessment
                  expanded
                  :activity="sample.activity"
                  :model="historyModel[id]"
                />
              </div>
              <div
                v-for="(score, name) in sample.templates"
                v-show="!historyModel[id] || historyModel[id] === name"
                :key="name"
                class="my-2 flex flex-wrap justify-between gap-2 border-t border-n-weak pt-2"
              >
                <button
                  type="button"
                  class="text-n-blue-11"
                  @click="historyModel[id] = name"
                >
                  {{ name }}
                </button>
                <span>
                  {{ statusLabel(sample.details?.[name]?.category) }} ·
                  {{ statusLabel(sample.details?.[name]?.status) }} ·
                  {{
                    score === 'UNKNOWN'
                      ? '⚪ Sem classificação'
                      : color(sample, score, true)
                  }}
                </span>
              </div>
            </div>
            <details v-if="sample.activity">
              <summary>{{ labelFor('ACTIVITY') }}</summary>
              <p>
                {{ labelFor('ACTIVE') }} ·
                {{ sample.activity.active.join(', ') || '—' }}
              </p>
              <p>
                {{ labelFor('REPEATED') }} · {{ sample.activity.repeated }} ·
                {{ labelFor('WITHDRAWALS') }} ·
                {{ sample.activity.withdrawals }}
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
      </template>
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
