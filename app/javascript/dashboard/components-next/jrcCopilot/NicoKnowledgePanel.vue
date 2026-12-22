<script setup>
import { computed, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/jrcNicoKnowledge';
import { extractSource } from './nicoSource';

const props = defineProps({
  accountId: { type: [Number, String], required: true },
});
const uid = useId();
const { t } = useI18n();

const audiences = {
  internal: 'Bonequinho',
  campaigns: 'Campanhas',
  both: 'Ambos',
};
function sourceStatus(doc) {
  if (doc.archived_at) return 'Histórico';
  if (doc.disabled_at) return 'Desativada';
  if (!doc.approved_at) return 'Rascunho';
  return doc.expired ? 'Vencida' : 'Ativa';
}
function sourceLabel(doc) {
  const status = sourceStatus(doc);
  return t('JRC_NICO.SOURCES.ITEM', {
    title: doc.title,
    id: doc.id,
    audience: audiences[doc.audience],
    status,
  });
}
const documents = ref([]);
const selected = ref(null);
const draft = ref({});
const busy = ref(false);
const error = ref('');
const reviewed = ref(false);
const removing = ref(false);
const test = ref('');
let controller;
const fields = doc => ({
  title: doc?.title || '',
  body: doc?.body || '',
  audience: doc?.audience || 'internal',
  campaign_answers: doc?.campaign_answers || '',
  expires_on: doc?.expires_on || '',
  source_name: doc?.source_name || '',
});
const changed = computed(
  () => JSON.stringify(draft.value) !== JSON.stringify(fields(selected.value))
);
const pending = computed(
  () =>
    selected.value &&
    documents.value.find(d => d.previous_id === selected.value.id)
);
const locked = computed(
  () => busy.value || !!pending.value || !!selected.value?.archived_at
);
const publicSource = computed(() => draft.value.audience !== 'internal');
const normalize = text =>
  text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[\p{P}\p{S}]/gu, ' ')
    .trim()
    .replace(/\s+/g, ' ');
const preview = computed(
  () =>
    draft.value.campaign_answers
      .split('\n')
      .map(line => line.split('=>'))
      .find(([q]) => normalize(q) === normalize(test.value))?.[1]
);
function select(doc) {
  selected.value = doc;
  draft.value = fields(doc);
  reviewed.value = false;
  removing.value = false;
  error.value = '';
  test.value = '';
}
async function run(action) {
  const { signal } = controller;
  busy.value = true;
  error.value = '';
  try {
    await action(signal);
  } catch (e) {
    if (!signal.aborted)
      error.value =
        e.response?.data?.error ||
        'Não foi possível concluir. Confira os dados e tente novamente.';
  } finally {
    if (!signal.aborted) busy.value = false;
  }
}
async function load(signal, id) {
  const { data } = await api.index(props.accountId, signal);
  if (signal.aborted) return;
  documents.value = data;
  select(data.find(doc => doc.id === id));
}
function upload(event) {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file) return;
  run(async signal => {
    try {
      const content = await extractSource(file);
      if (signal.aborted) return;
      draft.value.body = content;
      draft.value.title ||= file.name.slice(0, 200);
      draft.value.source_name = file.name;
      const pairs = content
        .split('\n')
        .filter(line => line.includes('=>'))
        .join('\n');
      draft.value.campaign_answers = pairs.length <= 10000 ? pairs : '';
      if (pairs.length > 10000)
        error.value =
          'Separe as respostas públicas em fontes de até 10.000 caracteres.';
      reviewed.value = false;
    } catch {
      if (!signal.aborted)
        error.value =
          'Confira o formato e o limite de 5 MB e 20.000 caracteres. Use PDF com texto (até 100 páginas) ou TXT/CSV em UTF-8.';
    }
  });
}
function save() {
  run(async signal => {
    const doc = selected.value;
    const data = { ...draft.value, expected_digest: doc?.digest };
    const method = doc?.approved_at ? api.replace : api.update;
    const result = doc
      ? await method(props.accountId, doc.id, data, signal)
      : await api.create(props.accountId, data, signal);
    if (!signal.aborted) await load(signal, result.data.id);
  });
}
function act(action) {
  run(async signal => {
    const doc = selected.value;
    const data =
      action === 'approve'
        ? doc.digest
        : { expected_digest: doc.digest, enabled: !!doc.disabled_at };
    await api[action](props.accountId, doc.id, data, signal);
    if (!signal.aborted)
      await load(signal, action === 'remove' ? doc.previous_id : doc.id);
  });
}
watch(
  () => props.accountId,
  () => {
    controller?.abort();
    controller = new AbortController();
    documents.value = [];
    select(null);
    run(load);
  },
  { immediate: true }
);
onBeforeUnmount(() => controller?.abort());
</script>

<template>
  <section class="space-y-3 rounded-xl border border-n-weak p-3 text-sm">
    <div class="flex items-center justify-between">
      <strong>{{ t('JRC_NICO.SOURCES.TITLE') }}</strong>
      <button
        type="button"
        class="text-n-blue-11"
        :disabled="busy"
        @click="select(null)"
      >
        {{ t('JRC_NICO.SOURCES.NEW') }}
      </button>
    </div>
    <div>
      <label :for="uid + '-1'">{{ t('JRC_NICO.SOURCES.LIST') }}</label>
      <select
        :id="uid + '-1'"
        class="w-full"
        :disabled="busy"
        :value="selected?.id || ''"
        @change="
          select(documents.find(doc => doc.id === Number($event.target.value)))
        "
      >
        <option value="">{{ t('JRC_NICO.SOURCES.EMPTY') }}</option>
        <option v-for="doc in documents" :key="doc.id" :value="doc.id">
          {{ sourceLabel(doc) }}
        </option>
      </select>
    </div>
    <div v-if="pending" class="space-y-2 text-xs">
      <button
        type="button"
        class="text-n-blue-11"
        :disabled="busy"
        @click="select(pending)"
      >
        {{ t('JRC_NICO.SOURCES.PENDING', { id: pending.id }) }}
      </button>
      <button
        v-if="!selected.archived_at"
        type="button"
        class="block text-n-blue-11"
        :disabled="busy"
        @click="act('toggle')"
      >
        {{
          selected.disabled_at
            ? t('JRC_NICO.SOURCES.ENABLE')
            : t('JRC_NICO.SOURCES.DISABLE')
        }}
      </button>
    </div>
    <p v-if="error" role="alert" class="text-n-ruby-11">{{ error }}</p>
    <form @submit.prevent="save">
      <fieldset :disabled="locked" class="space-y-3">
        <div>
          <label :for="uid + '-2'">{{
            draft.source_name || 'Importar arquivo ou digitar abaixo'
          }}</label>
          <input
            :id="uid + '-2'"
            class="block w-full text-xs"
            type="file"
            accept=".docx,.pdf,.xlsx,.csv,.txt"
            @change="upload"
          />
        </div>
        <p class="text-xs text-n-slate-11">
          {{ t('JRC_NICO.SOURCES.IMPORT') }}
        </p>
        <div>
          <label :for="uid + '-3'">{{ t('JRC_NICO.SOURCES.NAME') }}</label>
          <input
            :id="uid + '-3'"
            v-model.trim="draft.title"
            class="w-full"
            required
            maxlength="200"
          />
        </div>
        <div>
          <label :for="uid + '-4'">{{ t('JRC_NICO.SOURCES.SCOPE') }}</label>
          <select :id="uid + '-4'" v-model="draft.audience" class="w-full">
            <option v-for="(name, key) in audiences" :key="key" :value="key">
              {{ name }}
            </option>
          </select>
        </div>
        <div>
          <label :for="uid + '-5'">{{ t('JRC_NICO.SOURCES.EXPIRY') }}</label>
          <input
            :id="uid + '-5'"
            v-model="draft.expires_on"
            class="w-full"
            type="date"
          />
        </div>
        <div>
          <label :for="uid + '-6'">{{
            t('JRC_NICO.SOURCES.BODY', { count: draft.body.length })
          }}</label>
          <textarea
            :id="uid + '-6'"
            v-model="draft.body"
            class="w-full"
            required
            rows="6"
            maxlength="20000"
          />
        </div>
        <template v-if="publicSource">
          <div>
            <label :for="uid + '-7'">{{ t('JRC_NICO.SOURCES.FAQ') }}</label>
            <textarea
              :id="uid + '-7'"
              v-model="draft.campaign_answers"
              class="w-full"
              rows="4"
              required
              maxlength="10000"
              :placeholder="t('JRC_NICO.SOURCES.EXAMPLE')"
            />
          </div>
          <p class="text-xs">
            {{ t('JRC_NICO.SOURCES.HELP') }}
          </p>
          <input
            v-model="test"
            class="w-full"
            :placeholder="t('JRC_NICO.SOURCES.TEST')"
          />
          <p v-if="test" class="text-xs">
            {{ preview || 'Sem resposta correspondente.' }}
          </p>
        </template>
        <button
          type="submit"
          class="rounded bg-n-blue-10 px-3 py-2 text-white disabled:opacity-40"
          :disabled="!changed || !draft.title || !draft.body.trim()"
        >
          {{
            selected?.approved_at
              ? t('JRC_NICO.SOURCES.SAVE_REPLACEMENT')
              : t('JRC_NICO.SOURCES.SAVE_DRAFT')
          }}
        </button>
      </fieldset>
    </form>
    <div v-if="selected && !pending && !selected.archived_at" class="space-y-2">
      <p v-if="selected.previous_id" class="text-xs">
        {{ t('JRC_NICO.SOURCES.PREVIOUS', { id: selected.previous_id }) }}
      </p>
      <template v-if="!selected.approved_at && !changed">
        <div class="flex gap-2">
          <input
            :id="uid + '-review'"
            v-model="reviewed"
            type="checkbox"
          /><label :for="uid + '-review'">{{
            t('JRC_NICO.SOURCES.REVIEW')
          }}</label>
        </div>
        <button
          type="button"
          class="text-n-teal-11 disabled:opacity-40"
          :disabled="busy || !reviewed"
          @click="act('approve')"
        >
          {{ t('JRC_NICO.SOURCES.APPROVE') }}
        </button>
      </template>
      <button
        v-if="selected.approved_at"
        class="text-n-blue-11"
        type="button"
        :disabled="busy"
        @click="act('toggle')"
      >
        {{
          selected.disabled_at
            ? t('JRC_NICO.SOURCES.ENABLE')
            : t('JRC_NICO.SOURCES.DISABLE')
        }}
      </button>
      <button
        v-if="!removing"
        type="button"
        class="block text-n-ruby-11"
        :disabled="busy"
        @click="removing = true"
      >
        {{ t('JRC_NICO.SOURCES.DELETE') }}
      </button>
      <div v-else class="space-x-3">
        <p>
          {{
            selected.approved_at
              ? t('JRC_NICO.SOURCES.DELETE_ALL')
              : t('JRC_NICO.SOURCES.DELETE_DRAFT')
          }}
        </p>
        <button type="button" :disabled="busy" @click="removing = false">
          {{ t('JRC_NICO.SOURCES.CANCEL') }}
        </button>
        <button
          type="button"
          class="text-n-ruby-11"
          :disabled="busy"
          @click="act('remove')"
        >
          {{ t('JRC_NICO.SOURCES.CONFIRM') }}
        </button>
      </div>
    </div>
  </section>
</template>
