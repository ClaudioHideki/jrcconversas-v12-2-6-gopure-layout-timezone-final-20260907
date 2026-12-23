<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import API from 'dashboard/api/jrcCampaigns';
import SequenceOffer from './SequenceOffer.vue';
import WhatsappApiChoice from './WhatsappApiChoice.vue';
import { calendar, LIMIT, prepareCalendar } from '../sequenceCalendar';

const props = defineProps({ metadata: { type: Object, required: true } });
const emit = defineEmits(['changed', 'review', 'launch', 'report']);
const { t } = useI18n();
const tr = (key, args = {}) => t('JRC_CAMPAIGNS.SEQUENCE.' + key, args);
const phases = ['invite', 'open', 'last', 'live'];
const variables = [
  'contact',
  'product',
  'start',
  'end',
  'original',
  'price',
  'live',
];
const rows = ref([]);
const draft = ref(null);
const busy = ref(false);
const page = ref(0);
const issues = ref([]);
const lines = ref([]);
const progress = ref(null);
let mounted = true;
onUnmounted(() => {
  mounted = false;
});
function updateProgress(key, done, total) {
  progress.value = { label: tr(key, { done, total }), done, total };
}
function visible(offers, current = 0) {
  return offers
    .slice(current * 60, current * 60 + 60)
    .map((offer, index) => ({ offer, i: current * 60 + index }));
}
function removeOffer(i) {
  draft.value.offers.splice(i, 1);
  lines.value.splice(i, 1);
  page.value = Math.min(
    page.value,
    Math.floor((draft.value.offers.length - 1) / 60)
  );
}
const error = ref('');
const notice = ref('');
const boxes = computed(() =>
  props.metadata.whatsapp_inboxes.filter(x => x.provider === 'whatsapp_cloud')
);
const models = computed(
  () => boxes.value.find(x => x.id === draft.value?.inbox_id)?.templates || []
);
const blank = () => ({
  date: '',
  start: '20:00',
  end: '21:00',
  product: '',
  url: '',
});
function edit(source) {
  if (busy.value) return;
  error.value = '';
  notice.value = '';
  page.value = 0;
  lines.value = [];
  issues.value = [];
  draft.value = source
    ? JSON.parse(
        JSON.stringify({
          name: '',
          list_id: source.list_id,
          inbox_id: source.inbox_id,
          offers: source.offers,
          settings: { whatsapp_api: 'cloud', ...source.settings, nico: false },
        })
      )
    : {
        name: '',
        list_id: '',
        inbox_id: '',
        offers: [blank()],
        settings: {
          time: '08:00',
          minutes: 10,
          benefit: tr('defaultBenefit'),
          nico: false,
          whatsapp_api: 'cloud',
          invite: {},
          open: {},
          last: {},
          live: {},
        },
      };
}
function select(phase, model) {
  const values =
    phase === 'invite'
      ? ['name', 'start', 'product']
      : ['name', 'product', 'end'];
  draft.value.settings[phase] = model
    ? {
        name: model.name,
        language: model.language,
        v1: values[0],
        v2: values[1],
        v3: values[2],
      }
    : {};
}
function modelFor(phase) {
  const config = draft.value.settings[phase];
  return models.value.find(
    m => m.name === config.name && m.language === config.language
  );
}
function component(phase, type) {
  return modelFor(phase)?.components?.find(x => x.type === type);
}
function keys(phase) {
  return [
    ...new Set(
      Array.from(
        (component(phase, 'BODY')?.text || '').matchAll(/\{\{\s*(\w+)\s*\}\}/g),
        m => m[1]
      )
    ),
  ];
}
function media(phase) {
  const kind = component(phase, 'HEADER')?.format?.toLowerCase();
  return ['image', 'video', 'document'].includes(kind) ? kind : null;
}
function describeError(detail) {
  const number = Number(detail.match(/^Oferta (\d+):/)?.[1]);
  if (!number) return detail;
  page.value = Math.floor((number - 1) / 60);
  const line = lines.value[number - 1];
  return line ? tr('sourceLine', { line }) + ' ' + detail : detail;
}
async function perform(task, fallback = 'failed') {
  if (busy.value) return;
  error.value = '';
  notice.value = '';
  busy.value = true;
  try {
    await task();
  } catch (e) {
    const detail = e.response?.data?.errors?.join(' ') || tr(fallback);
    error.value = draft.value ? describeError(detail) : detail;
  } finally {
    busy.value = false;
    progress.value = null;
  }
}
function addOffer() {
  draft.value.offers.push(blank());
  page.value = Math.floor((draft.value.offers.length - 1) / 60);
}
function changePage(row, current) {
  perform(async () => {
    const { data } = await API.sequences({
      sequence_id: row.id,
      page: current,
    });
    Object.assign(row, {
      page: data.page,
      stages: data.stages,
      interests: data.interests,
      stops: data.stops,
    });
  });
}
function toggleNico(row) {
  perform(async () => {
    const { data } = await API.setSequenceNico(row.id, !row.settings.nico);
    rows.value = rows.value.map(item => (item.id === row.id ? data : item));
  });
}
function upload(event, phase) {
  const file = event.target.files[0];
  if (!file) return;
  const config = draft.value.settings[phase];
  config.asset = null;
  perform(async () => {
    const { data } = await API.uploadMedia(file, media(phase), true);
    config.asset = data.id;
  });
}
function importFile(event) {
  const file = event.target.files[0];
  event.target.value = '';
  if (file)
    perform(async () => {
      issues.value = [];
      updateProgress('reading', 0, 0);
      const result = await calendar(file, updateProgress, tr);
      issues.value = result.issues;
      if (!issues.value.length) {
        draft.value.offers = result.offers;
        lines.value = result.lines;
        page.value = 0;
      }
    }, 'invalid');
}
async function load() {
  rows.value = (await API.sequences()).data;
}
const refresh = () => perform(load);
function save(row, index) {
  perform(async () => {
    const result = row
      ? await API.completeOffer(row.id, index, row.offers[index], row.page)
      : await prepareCalendar(
          API,
          draft.value,
          updateProgress,
          draft.value.offers.length > 60 ? crypto.randomUUID() : null,
          () => mounted
        );
    const { data } = result;
    if (!data) {
      error.value = describeError(result.error || tr('stillWorking'));
      return;
    }
    rows.value = [data, ...rows.value.filter(r => r.id !== data.id)];
    draft.value = null;
    notice.value = tr('saved');
    emit('changed');
  });
}
const stages = (row, index) => row.stages.filter(s => s.index === index);
const people = (row, index) =>
  row.interests.filter(([i]) => i === index).map(([, phone]) => phone);
const dateTime = date =>
  new Date(date).toLocaleString('pt-BR', {
    timeZone: 'America/Sao_Paulo',
    dateStyle: 'short',
    timeStyle: 'short',
  });
const future = stage => Date.parse(stage.scheduled_at) > Date.now();
function review(stage) {
  if (!stage.approval_valid || window.confirm(tr('recheck'))) {
    emit('review', stage);
  }
}
const early = stage =>
  Date.parse(stage.scheduled_at) >= Date.now() + 48 * 3600000;
function launch(stage) {
  if (future(stage) || window.confirm(tr('confirm'))) emit('launch', stage);
}
watch(() => props.metadata, refresh);
onMounted(refresh);
</script>

<template>
  <section class="space-y-4 text-sm text-n-slate-12">
    <header class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h2 class="text-xl font-semibold">{{ tr('title') }}</h2>
        <p class="m-0 text-n-slate-11">{{ tr('help') }}</p>
      </div>
      <div v-if="!draft" class="flex gap-2">
        <button :disabled="busy" @click="refresh">{{ tr('refresh') }}</button>
        <button class="primary" :disabled="busy" @click="edit()">
          {{ tr('new') }}
        </button>
      </div>
    </header>
    <div
      v-if="error"
      role="alert"
      class="sticky top-0 z-10 rounded-lg bg-n-ruby-3 p-3 text-n-ruby-11"
    >
      {{ error }}
    </div>
    <div v-if="notice" role="status" class="text-n-teal-11">{{ notice }}</div>
    <div
      v-if="progress"
      role="status"
      class="sticky top-0 z-10 rounded-lg bg-n-teal-2 p-3"
    >
      {{ progress.label }}
      <progress
        class="w-full accent-emerald-600"
        :value="progress.total ? progress.done : undefined"
        :max="progress.total || 1"
      />
    </div>
    <fieldset v-if="draft" class="space-y-4" :disabled="busy">
      <div class="card grid gap-3 md:grid-cols-3">
        <label>
          {{ tr('name') }}
          <input v-model.trim="draft.name" />
        </label>
        <label>
          {{ tr('list') }}
          <select v-model="draft.list_id">
            <option value="">{{ tr('choose') }}</option>
            <option
              v-for="item in metadata.sanitized_lists"
              :key="item.id"
              :value="item.id"
            >
              {{ item.name }}
            </option>
          </select>
        </label>
        <label>
          {{ tr('inbox') }}
          <select
            v-model="draft.inbox_id"
            @change="phases.forEach(p => select(p))"
          >
            <option value="">{{ tr('choose') }}</option>
            <option v-for="item in boxes" :key="item.id" :value="item.id">
              {{ item.name }}
            </option>
          </select>
        </label>
      </div>
      <div class="card space-y-3">
        <h3>{{ tr('calendar') }}</h3>
        <label>
          {{ tr('excel') }}
          <input type="file" accept=".xlsx" @change="importFile" />
        </label>
        <div
          v-if="issues.length"
          role="alert"
          class="rounded-lg bg-n-ruby-3 p-3 text-n-ruby-11"
        >
          {{ tr('issues', { count: issues.length }) }}
          <ul>
            <li v-for="(issue, k) in issues.slice(0, 20)" :key="k">
              {{ issue }}
            </li>
          </ul>
          <button @click="issues = []">{{ tr('keepCalendar') }}</button>
        </div>
        <p>{{ tr('columns') }} {{ tr('pending') }}</p>
        <p>{{ tr('offerCount', { total: draft.offers.length }) }}</p>
        <div v-if="draft.offers.length > 60" class="flex items-center gap-2">
          <button :disabled="busy || !page" @click="page--">
            {{ tr('previous') }}
          </button>
          {{
            tr('page', {
              current: page + 1,
              total: Math.ceil(draft.offers.length / 60),
            })
          }}
          <button
            :disabled="busy || (page + 1) * 60 >= draft.offers.length"
            @click="page++"
          >
            {{ tr('next') }}
          </button>
        </div>
        <div
          v-for="{ offer, i } in visible(draft.offers, page)"
          :key="i"
          class="border-t border-n-weak pt-3"
        >
          <strong>{{ tr('offerNumber', { number: i + 1 }) }}</strong>
          <SequenceOffer :offer="offer" @change="draft.offers[i] = $event" />
          <button
            v-if="draft.offers.length > 1"
            class="mt-2 text-n-ruby-11"
            @click="removeOffer(i)"
          >
            {{ tr('remove') }}
          </button>
        </div>
        <button :disabled="draft.offers.length >= LIMIT" @click="addOffer()">
          {{ tr('add') }}
        </button>
      </div>
      <div class="card space-y-3">
        <h3>{{ tr('models') }}</h3>
        <WhatsappApiChoice v-model="draft.settings.whatsapp_api" />
        <p>{{ tr('linkHelp') }}</p>
        <div class="grid gap-4 md:grid-cols-2">
          <label>
            {{ tr('time') }}
            <input v-model="draft.settings.time" type="time" />
          </label>
          <label>
            {{ tr('minutes') }}
            <input v-model="draft.settings.minutes" type="number" min="1" />
          </label>
          <div
            v-for="phase in phases"
            :key="phase"
            class="min-w-0 rounded-xl border border-n-weak p-3"
          >
            <label>
              {{ tr(phase) }}
              <select
                :value="models.indexOf(modelFor(phase))"
                @change="select(phase, models[$event.target.value])"
              >
                <option value="-1">
                  {{
                    tr(
                      ['invite', 'open'].includes(phase) ? 'choose' : 'optional'
                    )
                  }}
                </option>
                <option v-for="(model, i) in models" :key="i" :value="i">
                  {{ model.name }} · {{ model.language }}
                </option>
              </select>
            </label>
            <template v-if="modelFor(phase)">
              <p
                class="my-2 whitespace-pre-line break-words rounded-lg bg-n-teal-2 p-3"
              >
                {{ component(phase, 'BODY')?.text }}
              </p>
              <div class="grid gap-2 sm:grid-cols-3">
                <label v-for="key in keys(phase)" :key="key">
                  {{ tr('variable', { key }) }}
                  <select v-model="draft.settings[phase]['v' + key]">
                    <option
                      v-for="v in variables"
                      :key="v"
                      :value="v === 'contact' ? 'name' : v"
                    >
                      {{ tr(v) }}
                    </option>
                  </select>
                </label>
              </div>
              <label v-if="media(phase)">
                {{ tr('media') }}
                <input type="file" @change="upload($event, phase)" />
                <span v-if="draft.settings[phase].asset">
                  {{ tr('selected') }}
                </span>
              </label>
            </template>
          </div>
        </div>
      </div>
      <div class="card space-y-2">
        <h3>{{ tr('rules') }}</h3>
        <p>{{ tr('rule1') }}</p>
        <p>{{ tr('rule2') }}</p>
        <label>
          {{ tr('benefit') }}
          <input v-model.trim="draft.settings.benefit" maxlength="400" />
        </label>
        <label class="flex items-center gap-2">
          <input
            v-model="draft.settings.nico"
            type="checkbox"
            class="!w-auto"
          />
          {{ tr('nico') }}
        </label>
        <p>{{ tr('nicoHelp') }}</p>
      </div>
      <footer class="flex justify-end gap-3">
        <button @click="draft = null">{{ tr('cancel') }}</button>
        <button
          class="primary"
          :disabled="
            issues.length ||
            !draft.name ||
            !draft.inbox_id ||
            !draft.list_id ||
            !modelFor('invite') ||
            !modelFor('open')
          "
          @click="save()"
        >
          {{ tr('save') }}
        </button>
      </footer>
    </fieldset>
    <template v-else>
      <p class="rounded-lg bg-n-teal-2 p-3">{{ tr('rule3') }}</p>
      <p v-if="!busy && !rows.length">{{ tr('empty') }}</p>
      <article v-for="row in rows" :key="row.id" class="card space-y-3">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h3>{{ row.name }}</h3>
          <WhatsappApiChoice
            readonly
            :model-value="row.settings.whatsapp_api"
          />
          <button @click="edit(row)">{{ tr('copy') }}</button>
        </div>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <span>{{ tr(row.settings.nico ? 'nicoOn' : 'nicoOff') }}</span>
          <button
            :disabled="busy"
            :title="tr('nicoHelp')"
            @click="toggleNico(row)"
          >
            {{ tr(row.settings.nico ? 'nicoStop' : 'nicoStart') }}
          </button>
        </div>
        <details>
          <summary>{{ tr('stops') }} · {{ row.stops.length }}</summary>
          {{ row.stops.join(', ') }}
        </details>
        <p>{{ tr('offerCount', { total: row.offers.length }) }}</p>
        <div v-if="row.offers.length > 60" class="flex items-center gap-2">
          <button
            :disabled="busy || !row.page"
            @click="changePage(row, row.page - 1)"
          >
            {{ tr('previous') }}
          </button>
          {{
            tr('page', {
              current: row.page + 1,
              total: Math.ceil(row.offers.length / 60),
            })
          }}
          <button
            :disabled="busy || (row.page + 1) * 60 >= row.offers.length"
            @click="changePage(row, row.page + 1)"
          >
            {{ tr('next') }}
          </button>
        </div>
        <div
          v-for="{ offer, i } in visible(row.offers, row.page)"
          :key="i"
          class="border-t border-n-weak pt-3"
        >
          <h4 class="mb-2 font-semibold">
            {{ offer.product || tr('noOffer') }} ·
            {{ offer.date.split('-').reverse().join('/') }} ·
            {{ offer.start }}–{{ offer.end }}
          </h4>
          <template v-if="!stages(row, i).length">
            <SequenceOffer :offer="offer" @change="row.offers[i] = $event" />
            <button
              :disabled="busy || !offer.product || !offer.url"
              @click="save(row, i)"
            >
              {{ tr('finish') }}
            </button>
          </template>
          <template v-else>
            <details class="mb-2 text-n-teal-11">
              <summary>
                {{ tr('interests') }} · {{ people(row, i).length }}
              </summary>
              {{ people(row, i).join(', ') }}
            </details>
            <div
              v-for="stage in stages(row, i)"
              :key="stage.id"
              class="flex flex-wrap items-center gap-3 border-t border-n-weak py-2"
            >
              <strong class="w-32">{{ tr(stage.phase) }}</strong>
              <span>
                {{ tr('when') }} {{ dateTime(stage.scheduled_at) }}
                {{ tr('until') }} {{ dateTime(stage.deadline) }}
              </span>
              <span>
                {{ tr(stage.phase === 'invite' ? 'audience' : 'interests') }}
              </span>
              <span class="rounded-full bg-n-alpha-2 px-2 py-1">
                {{ t('JRC_CAMPAIGNS.STATUS.' + stage.status) }}
              </span>
              <span v-if="stage.approval_valid">
                {{ tr('approved') }} · {{ stage.reviewed }}
              </span>
              <span v-if="stage.last_error" class="text-n-ruby-11">
                {{ stage.last_error }}
              </span>
              <div class="ms-auto flex flex-wrap gap-2">
                <template v-if="['draft', 'scheduled'].includes(stage.status)">
                  <span v-if="stage.expired">{{ tr('expired') }}</span>
                  <span v-else-if="early(stage)">{{ tr('later') }}</span>
                  <span
                    v-else-if="
                      stage.phase !== 'invite' && !people(row, i).length
                    "
                  >
                    {{ tr('waiting') }}
                  </span>
                  <template v-else>
                    <button @click="review(stage)">
                      {{ tr('review') }}
                    </button>
                    <button
                      v-if="stage.approval_valid && stage.status === 'draft'"
                      class="primary"
                      @click="launch(stage)"
                    >
                      {{ tr(future(stage) ? 'schedule' : 'send') }}
                    </button>
                  </template>
                </template>
                <button @click="emit('report', stage)">
                  {{ tr('report') }}
                </button>
              </div>
            </div>
          </template>
        </div>
      </article>
    </template>
  </section>
</template>

<style scoped>
.card {
  @apply rounded-xl border border-n-weak p-4;
}
h3 {
  @apply text-base font-semibold;
}
summary {
  @apply cursor-pointer font-medium;
}
button {
  @apply rounded-lg border border-n-weak px-3 py-2 font-medium disabled:opacity-50;
}
.primary {
  @apply bg-emerald-700 text-white;
}
input,
select {
  @apply mb-0 mt-1 w-full rounded-lg border border-n-weak p-2;
}
</style>
