<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/jrcCampaigns';

const props = defineProps({ campaigns: { type: Array, required: true } });
const options = computed(() =>
  props.campaigns.filter(item => item.delivery_channel === 'whatsapp')
);
const { t } = useI18n();
const label = (key, params) =>
  t('JRC_CAMPAIGNS.REPORT_AUDIENCE.' + key, params);
const columns = [
  'RECIPIENT',
  'RESULT',
  'SENT_AT',
  'SITUATION',
  'TOTALS',
  'LAST_DELIVERY',
];
const campaign = ref('');
const report = ref(null);
const loading = ref(false);
const error = ref('');
const recipients = computed(() => {
  const contacts = new Map(
    report.value.insights?.rows.map(row => [row.phone, row])
  );
  return report.value.recipients.map(row => ({
    ...row,
    history: contacts.get(row.phone_number),
  }));
});
const date = value =>
  value
    ? new Date(value).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
    : '—';
const situation = row => {
  if (!row) return label('NO_HISTORY');
  if (row.blocked) return label('BLOCKED');
  if (row.refused) return label('REFUSED');
  if (row.recent_streak)
    return label('RESTRICTIONS', { count: row.recent_streak });
  return label('NO_RESTRICTION');
};
async function load(page) {
  report.value = null;
  error.value = '';
  if (!campaign.value) return;
  loading.value = true;
  try {
    const response = await api.report(campaign.value, {
      page,
      per_page: 25,
      audience_health: '1',
    });
    report.value = response.data;
  } catch {
    error.value = label('ERROR');
  } finally {
    loading.value = false;
  }
}
</script>

<template>
  <section
    class="grid min-w-0 gap-4 rounded-2xl border border-n-weak bg-n-background p-4 text-sm"
  >
    <div class="flex min-w-0 flex-wrap items-end gap-3">
      <label class="min-w-0 flex-1 basis-72 font-medium text-n-slate-11">
        {{ label('CAMPAIGN') }}
        <select
          v-model="campaign"
          class="mb-0 mt-1.5 w-full rounded-xl border border-n-weak bg-n-background px-3 py-2.5 text-sm text-n-slate-12"
          :disabled="loading || !options.length"
          @change="load(1)"
        >
          <option value="">
            {{ label(options.length ? 'SELECT' : 'NO_CAMPAIGNS') }}
          </option>
          <option v-for="item in options" :key="item.id" :value="item.id">
            #{{ item.id }} · {{ item.name }}
          </option>
        </select>
      </label>
      <button
        v-if="campaign"
        type="button"
        class="inline-flex items-center gap-2 rounded-xl border border-n-teal-7 px-4 py-2.5 font-semibold text-n-teal-11 hover:bg-n-teal-2 disabled:opacity-50"
        :disabled="loading"
        @click="load(report?.pagination.page || 1)"
      >
        <span
          class="i-lucide-refresh-cw size-4"
          :class="{ 'animate-spin': loading }"
        />
        {{ label('REFRESH') }}
      </button>
    </div>
    <p v-if="loading || error" role="status" class="m-0">
      {{ loading ? label('LOADING') : error }}
    </p>
    <template v-if="report">
      <div>
        <strong>
          {{ label('COUNT', { count: report.pagination.total }) }}
        </strong>
        <p class="mb-0 mt-1 text-n-slate-11">{{ label('HISTORY') }}</p>
      </div>
      <p v-if="!report.recipients.length" class="m-0">
        {{ label('EMPTY') }}
      </p>
      <div v-else class="min-w-0 overflow-auto rounded-xl border border-n-weak">
        <table
          class="block w-full text-left text-sm md:table"
          :aria-label="label('TITLE')"
        >
          <thead
            class="sr-only bg-n-alpha-1 md:not-sr-only md:table-header-group"
          >
            <tr>
              <th v-for="title in columns" :key="title" scope="col" class="p-3">
                {{ label(title) }}
              </th>
            </tr>
          </thead>
          <tbody class="block md:table-row-group">
            <tr
              v-for="row in recipients"
              :key="row.id"
              class="grid grid-cols-2 border-b border-n-weak last:border-0 md:table-row"
            >
              <td
                class="col-span-2 break-words bg-n-alpha-1 p-3 md:bg-transparent"
              >
                <strong>{{ row.name }}</strong>
                <div class="text-n-slate-11">
                  {{ row.phone_number || row.destination }}
                </div>
              </td>
              <td class="p-3">
                <div
                  aria-hidden="true"
                  class="text-xs text-n-slate-11 md:hidden"
                >
                  {{ label('RESULT') }}
                </div>
                {{ t('JRC_CAMPAIGNS.RECIPIENT_STATUS.' + row.status) }}
                <div v-if="row.error_code" class="text-xs text-n-slate-11">
                  {{ label('CODE', { code: row.error_code }) }}
                </div>
              </td>
              <td class="p-3">
                <div
                  aria-hidden="true"
                  class="text-xs text-n-slate-11 md:hidden"
                >
                  {{ label('SENT_AT') }}
                </div>
                {{ date(row.sent_at) }}
              </td>
              <td class="col-span-2 p-3">
                <div
                  aria-hidden="true"
                  class="text-xs text-n-slate-11 md:hidden"
                >
                  {{ label('SITUATION') }}
                </div>
                <span
                  :class="{
                    'font-semibold text-n-ruby-11':
                      row.history?.blocked || row.history?.refused,
                    'font-medium text-n-amber-11':
                      row.history?.recent_streak &&
                      !row.history.blocked &&
                      !row.history.refused,
                  }"
                >
                  {{ situation(row.history) }}
                </span>
              </td>
              <td class="p-3">
                <div
                  aria-hidden="true"
                  class="text-xs text-n-slate-11 md:hidden"
                >
                  {{ label('TOTALS') }}
                </div>
                {{
                  ['delivered', 'read', 'replied']
                    .map(key => row.history?.[key] ?? '—')
                    .join(' / ')
                }}
              </td>
              <td class="p-3">
                <div
                  aria-hidden="true"
                  class="text-xs text-n-slate-11 md:hidden"
                >
                  {{ label('LAST_DELIVERY') }}
                </div>
                {{ date(row.history?.last_delivery) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div
        v-if="report.pagination.pages > 1"
        class="flex items-center justify-center gap-3"
      >
        <button
          type="button"
          class="rounded-lg border border-n-weak px-3 py-2 disabled:opacity-50"
          :disabled="report.pagination.page <= 1"
          @click="load(report.pagination.page - 1)"
        >
          {{ t('JRC_CAMPAIGNS.REPORT_LAYOUT.PREVIOUS_PAGE') }}
        </button>
        {{ report.pagination.page }} / {{ report.pagination.pages }}
        <button
          type="button"
          class="rounded-lg border border-n-weak px-3 py-2 disabled:opacity-50"
          :disabled="report.pagination.page >= report.pagination.pages"
          @click="load(report.pagination.page + 1)"
        >
          {{ t('JRC_CAMPAIGNS.REPORT_LAYOUT.NEXT_PAGE') }}
        </button>
      </div>
    </template>
  </section>
</template>
