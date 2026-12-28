<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/jrcCampaigns';

const { t } = useI18n();
const labelFor = key => t('JRC_CAMPAIGNS.QUALITY.' + key);
const data = ref(null);
const busy = ref(false);
const note = ref('');
const fields = {
  weekly: 'Mensagens por número em 7 dias',
  monthly: 'Mensagens por número em 30 dias',
  failure_percent: 'Pausar a partir de falhas no lote (%)',
  portfolio: 'Contatos únicos em 24h por portfólio configurado ou conta',
  frequency: 'Mensagens por número em 24h',
  batch: 'Mensagens por lote',
  interval: 'Intervalo entre lotes (min)',
};
const rules = ref({});
const selected = ref({});
const date = at =>
  new Date(at * 1000).toLocaleString('pt-BR', {
    timeZone: 'America/Sao_Paulo',
  });
const run = async action => {
  if (busy.value) return;
  busy.value = true;
  note.value = '';
  try {
    const response = await api.health(action, rules.value);
    data.value = response.data;
    rules.value = {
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
      progressive: false,
      pause: [],
      ...response.data.settings,
    };
    selected.value = {};
    if (action === 'save') note.value = 'Configuração salva.';
  } catch (e) {
    note.value =
      e.response?.data?.errors?.[0] ||
      'Não foi possível consultar ou salvar a configuração.';
  } finally {
    busy.value = false;
  }
};
</script>

<template>
  <details
    class="mb-4 rounded-xl border border-n-weak p-4"
    @toggle="$event.target.open && !data && run('show')"
  >
    <summary class="cursor-pointer font-semibold">
      {{ labelFor('TITLE') }}
    </summary>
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
      <details v-if="data.alerts?.length">
        <summary>{{ labelFor('ALERTS') }}</summary>
        <p v-for="([id, at, reason], i) in data.alerts" :key="i">
          {{ id }} · {{ date(Date.parse(at) / 1000) }} · {{ reason }}
        </p>
      </details>
      <p v-if="!Object.keys(data.samples).length">{{ labelFor('EMPTY') }}</p>
      <section
        v-for="(history, id) in data.samples"
        :key="id"
        class="rounded-lg border border-n-weak p-3"
      >
        <strong>{{ data.inboxes[id] || 'Caixa removida' }}</strong>
        <select v-model="selected[id]" :aria-label="labelFor('history')">
          <option :value="undefined">{{ labelFor('LATEST') }}</option>
          <option v-for="(sample, i) in history" :key="i" :value="i">
            {{ date(sample.at) }} · {{ sample.number }}
          </option>
        </select>
        <div v-for="sample in [history[selected[id] || 0]]" :key="sample.at">
          <p>
            {{ labelFor('NUMBER') }} {{ sample.number }} ·
            {{ date(sample.at) }} {{ labelFor('ZONE') }} ·
            {{ labelFor('TIER') }} {{ sample.tier || 'UNKNOWN' }}
          </p>
          <p
            v-if="sample.error || Date.now() / 1000 - sample.at > 1800"
            class="text-n-ruby-11"
          >
            {{ labelFor('ERROR') }}
          </p>
          <div v-for="(score, name) in sample.templates" :key="name">
            {{ name }} · {{ score }}
          </div>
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
  </details>
</template>
