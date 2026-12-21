<script setup>
import { useI18n } from 'vue-i18n';
import { fields } from '../sequenceCalendar';
const props = defineProps({ offer: { type: Object, required: true } });
const emit = defineEmits(['change']);
const { t } = useI18n();
</script>

<template>
  <div class="grid gap-3 sm:grid-cols-3 lg:grid-cols-6">
    <label
      v-for="(type, field) in fields"
      :key="field"
      class="min-w-0 text-sm"
      :class="{
        'sm:col-span-3': ['url', 'instagram', 'product'].includes(field),
      }"
    >
      {{ t('JRC_CAMPAIGNS.SEQUENCE.' + field) }}
      <input
        :type="type"
        :value="props.offer[field]"
        class="mb-0 mt-1 w-full rounded-lg border border-n-weak p-2"
        @input="
          emit('change', { ...props.offer, [field]: $event.target.value })
        "
      />
    </label>
  </div>
</template>
