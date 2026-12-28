<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
const props = defineProps({ report: { type: Object, required: true } });
const { t } = useI18n();
const label = (key, values = {}) => t('JRC_CAMPAIGNS.INSIGHTS.' + key, values);
const hours = ref(24);
const page = ref(0);
const rows = computed(() => props.report.rows);
const resting = computed(
  () => rows.value.filter(row => row.rest.includes(hours.value)).length
);
const date = value =>
  value
    ? new Date(value).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
    : '—';
</script>

<template>
  <details class="mb-4 rounded-xl border border-n-weak p-4">
    <summary class="cursor-pointer font-semibold">
      {{ label('TITLE') }}
    </summary>
    <p class="my-2">
      {{ label('REF', { at: date(report.at), count: report.blocked }) }}
    </p>
    <label>
      {{ label('REST') }}
      <select v-model="hours" class="ml-2 rounded-lg border border-n-weak p-2">
        <option v-for="n in report.hours" :key="n" :value="n">
          {{ n > 72 ? n / 24 + ' dias' : n + 'h' }}
        </option>
      </select>
    </label>
    <p class="my-2">
      {{ label('INFO', { count: resting, total: rows.length }) }}
    </p>
    <div class="max-h-64 overflow-auto">
      <table class="w-full text-left text-sm">
        <thead>
          <tr>
            <th
              v-for="title in [
                'Telefone',
                'Entregas',
                'Leituras',
                'Respostas',
                'Restrições seguidas',
                'Última tentativa',
                'Última entrega',
                'Recusa',
                'Bloqueio',
                'Descanso',
              ]"
              :key="title"
              class="p-2"
            >
              {{ title }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="row in rows.slice(page * 25, page * 25 + 25)"
            :key="row.phone"
            class="border-t border-n-weak"
          >
            <td
              v-for="(value, index) in [
                row.phone,
                row.delivered,
                row.read,
                row.replied,
                row.restrictions,
                date(row.last_attempt),
                date(row.last_delivery),
                row.refused ? 'Sim' : 'Não',
                row.blocked ? 'Sim' : 'Não',
                row.rest.includes(hours) ? 'Sim' : 'Não',
              ]"
              :key="index"
              class="p-2"
            >
              {{ value }}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <div v-if="rows.length > 25" class="mt-3 flex gap-4">
      <button type="button" :disabled="!page" @click="page--">
        {{ label('PREV') }}
      </button>
      {{ page + 1 }} / {{ Math.ceil(rows.length / 25) }}
      <button
        type="button"
        :disabled="(page + 1) * 25 >= rows.length"
        @click="page++"
      >
        {{ label('NEXT') }}
      </button>
    </div>
  </details>
</template>
