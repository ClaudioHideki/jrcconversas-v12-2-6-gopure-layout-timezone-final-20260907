<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import api from 'dashboard/api/jrcCampaigns';
const props = defineProps({ campaigns: { type: Array, required: true } });
const options = computed(() =>
  props.campaigns.filter(item => item.delivery_channel === 'whatsapp')
);
const { t } = useI18n();
const campaign = ref('');
const report = ref(null);
const loading = ref(false);
const error = ref('');
const contacts = computed(
  () => new Map(report.value?.insights?.rows.map(row => [row.phone, row]))
);
const date = value =>
  value
    ? new Date(value).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
    : '—';
const situation = row => {
  if (!row) return 'Sem histórico disponível';
  if (row.blocked) return 'Bloqueado';
  if (row.refused) return 'Histórico de recusa';
  if (row.recent_streak) return 'Restrições recentes · ' + row.recent_streak;
  return 'Sem restrição recente';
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
    error.value =
      'Não foi possível consultar os destinatários. Tente atualizar.';
  } finally {
    loading.value = false;
  }
}
</script>

<template>
  <section class="grid min-w-0 gap-3">
    <label>
      {{ 'Campanha de WhatsApp' }}
      <select v-model="campaign" :disabled="loading" @change="load(1)">
        <option value="">{{ 'Selecione uma campanha' }}</option>
        <option v-for="item in options" :key="item.id" :value="item.id">
          #{{ item.id }} · {{ item.name }}
        </option>
      </select>
    </label>
    <button
      v-if="campaign"
      type="button"
      class="justify-self-start text-n-blue-11"
      :disabled="loading"
      @click="load(report?.pagination.page || 1)"
    >
      {{ 'Atualizar destinatários' }}
    </button>
    <p role="status">{{ loading ? 'Consultando destinatários…' : error }}</p>
    <template v-if="report">
      <p>
        {{ 'Registros da campanha' }} · {{ report.pagination.total }}.
        {{
          'O histórico considera todas as campanhas da conta. A elegibilidade é verificada no envio.'
        }}
      </p>
      <p v-if="!report.recipients.length">
        {{ 'Nenhum destinatário registrado nesta campanha.' }}
      </p>
      <div v-else class="overflow-auto">
        <table class="w-full text-left text-sm">
          <thead class="bg-n-alpha-1">
            <tr>
              <th
                v-for="title in [
                  'Destinatário',
                  'Resultado na campanha',
                  'Enviado em (Brasília)',
                  'Situação do contato',
                  'Entregas / leituras / respostas',
                  'Última entrega (Brasília)',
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
              v-for="row in report.recipients"
              :key="row.id"
              class="border-b border-n-weak"
            >
              <td class="p-3">
                <strong>{{ row.name }}</strong>
                <div>{{ row.phone_number || row.destination }}</div>
              </td>
              <td class="p-3">
                {{ t('JRC_CAMPAIGNS.RECIPIENT_STATUS.' + row.status) }}
                <div v-if="row.error_code">
                  {{ 'Código' }} {{ row.error_code }}
                </div>
              </td>
              <td class="p-3">{{ date(row.sent_at) }}</td>
              <td class="p-3">
                {{ situation(contacts.get(row.phone_number)) }}
              </td>
              <td class="p-3">
                {{
                  ['delivered', 'read', 'replied']
                    .map(key => contacts.get(row.phone_number)?.[key] ?? '—')
                    .join(' / ')
                }}
              </td>
              <td class="p-3">
                {{ date(contacts.get(row.phone_number)?.last_delivery) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <div v-if="report.pagination.pages > 1" class="flex gap-4">
        <button
          type="button"
          :disabled="report.pagination.page <= 1"
          @click="load(report.pagination.page - 1)"
        >
          {{ 'Anterior' }}
        </button>
        {{ report.pagination.page }} / {{ report.pagination.pages }}
        <button
          type="button"
          :disabled="report.pagination.page >= report.pagination.pages"
          @click="load(report.pagination.page + 1)"
        >
          {{ 'Próxima' }}
        </button>
      </div>
    </template>
  </section>
</template>
