<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
defineProps({ readonly: Boolean });
const mode = defineModel({ type: String, default: 'cloud' });
const { t } = useI18n();
const labels = computed(() => ({
  cloud: t('JRC_CAMPAIGNS.WHATSAPP_API.CLOUD'),
  auto: t('JRC_CAMPAIGNS.WHATSAPP_API.AUTO'),
  marketing: t('JRC_CAMPAIGNS.WHATSAPP_API.MARKETING'),
}));
</script>

<template>
  <p v-if="readonly" class="text-sm text-n-slate-11">
    {{ t('JRC_CAMPAIGNS.WHATSAPP_API.LABEL') + ' · ' + labels[mode] }}
  </p>
  <label v-else class="block space-y-2 rounded-xl border border-n-weak p-4">
    <span class="font-semibold">
      {{ t('JRC_CAMPAIGNS.WHATSAPP_API.LABEL') }}
    </span>
    <select
      v-model="mode"
      class="mb-0 w-full rounded-lg border border-n-weak p-2"
    >
      <option v-for="(label, value) in labels" :key="value" :value="value">
        {{ label }}
      </option>
    </select>
    <span class="block text-sm text-n-slate-11">
      {{ t('JRC_CAMPAIGNS.WHATSAPP_API.HELP') }}
    </span>
  </label>
</template>
