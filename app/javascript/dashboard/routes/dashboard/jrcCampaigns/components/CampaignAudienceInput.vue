<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/jrcCampaigns';
import { readContacts } from '../excelContacts';
import { importContacts } from '../importContacts';
import { parseContactFile } from '../contactListParser';

const props = defineProps({
  mode: { type: String, required: true },
  campaignName: { type: String, default: '' },
});
const emit = defineEmits(['selected']);
const { t } = useI18n();
const text = ref('');
const error = ref('');
const busy = ref(false);
const excelExample = '{{1}}, {{2}}, {{3}}';
const excel = ref(null);
const progress = ref(null);
const parsed = computed(() => {
  if (excel.value) return excel.value;
  try {
    return parseContactFile(text.value);
  } catch {
    return { entries: [], failed: true };
  }
});
const loadFile = async event => {
  const file = event.target.files?.[0];
  if (!file) return;
  error.value = '';
  try {
    excel.value = null;
    text.value = '';
    busy.value = true;
    if (/\.xlsx$/i.test(file.name)) excel.value = await readContacts(file);
    else {
      const csv = await file.text();
      const data = parseContactFile(csv);
      if (data.entries.some(row => row.excel_variables) || data.skipped.length)
        excel.value = data;
      else text.value = csv;
    }
  } catch (failure) {
    if (failure.message === 'contact_limit') {
      error.value = t('JRC_CAMPAIGNS.META.CONTACT_LIMIT');
    } else {
      error.value = /\.xlsx$/i.test(file.name)
        ? t('JRC_CAMPAIGNS.META.EXCEL_ERROR')
        : t('JRC_CAMPAIGNS.SANITIZE.FILE_ERROR');
    }
  } finally {
    busy.value = false;
    event.target.value = '';
  }
};
const addList = async () => {
  if (busy.value || !props.campaignName.trim() || !parsed.value.entries.length)
    return;
  busy.value = true;
  error.value = '';
  try {
    const { data } = await importContacts(
      api,
      {
        name: props.campaignName.trim(),
        entries: parsed.value.entries,
      },
      progress
    );
    emit('selected', data);
  } catch (failure) {
    error.value =
      failure?.response?.data?.errors?.join(', ') ||
      t('JRC_CAMPAIGNS.ALERTS.ACTION_FAILED');
  } finally {
    busy.value = false;
  }
};
</script>

<template>
  <section
    class="mt-4 space-y-3 rounded-xl border border-n-weak p-4"
    :aria-busy="busy"
  >
    <label v-if="mode === 'csv'" class="block text-sm text-n-slate-12">
      {{ t('JRC_CAMPAIGNS.SANITIZE.CSV') }}
      <span class="block text-sm font-normal">
        {{ t('JRC_CAMPAIGNS.META.EXCEL_HELP', { example: excelExample }) }}
      </span>
      <input
        type="file"
        accept=".xlsx,.csv,text/csv"
        :disabled="busy"
        class="mt-2 block w-full text-sm"
        @change="loadFile"
      />
    </label>
    <label v-else class="block text-sm text-n-slate-12">
      {{ t('JRC_CAMPAIGNS.WIZARD.MANUAL_NUMBERS_HELP') }}
      <textarea
        v-model="text"
        rows="5"
        :disabled="busy"
        class="mt-2 w-full rounded-lg border border-n-weak bg-n-background p-3 font-mono text-sm"
      />
    </label>
    <div v-if="progress" role="status">
      {{ t('JRC_CAMPAIGNS.META.IMPORT_PROGRESS', progress) }}
      <progress
        class="w-full"
        :max="progress.total"
        :value="progress.done"
        :aria-label="t('JRC_CAMPAIGNS.META.IMPORT_PROGRESS', progress)"
      />
    </div>
    <p v-if="excel?.skipped.length" class="text-sm text-n-ruby-11" role="alert">
      {{ t('JRC_CAMPAIGNS.META.SKIPPED', { rows: excel.skipped.join(', ') }) }}
    </p>
    <p
      v-if="parsed.failed || error"
      role="alert"
      class="text-sm text-n-ruby-11"
    >
      {{ parsed.failed ? t('JRC_CAMPAIGNS.SANITIZE.PARSE_ERROR') : error }}
    </p>
    <p
      v-else-if="parsed.entries.length"
      role="status"
      class="text-sm text-n-slate-12"
    >
      {{ t('JRC_CAMPAIGNS.SANITIZE.PARSED', { count: parsed.entries.length }) }}
    </p>
    <button
      type="button"
      :disabled="busy || !campaignName.trim() || !parsed.entries.length"
      class="rounded-lg bg-n-brand px-4 py-2 text-sm font-medium text-white disabled:opacity-40"
      @click="addList"
    >
      {{ t('JRC_CAMPAIGNS.WIZARD.ADD_LIST') }}
    </button>
  </section>
</template>
