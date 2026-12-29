<script setup>
import { ref } from 'vue';
import ReportRecipients from './ReportRecipients.vue';

defineProps({ campaigns: { type: Array, required: true } });
const emit = defineEmits(['export']);
const views = [
  {
    key: 'performance',
    icon: 'i-lucide-chart-no-axes-column-increasing',
    title: 'JRC_CAMPAIGNS.REPORT_LAYOUT.PERFORMANCE',
    subtitle: 'JRC_CAMPAIGNS.REPORT_LAYOUT.SUBTITLE',
  },
  {
    key: 'recipients',
    icon: 'i-lucide-users',
    title: 'JRC_CAMPAIGNS.REPORT_AUDIENCE.TITLE',
    subtitle: 'JRC_CAMPAIGNS.REPORT_AUDIENCE.SUBTITLE',
  },
];
const currentView = ref(views[0]);
</script>

<template>
  <div class="mb-4 flex flex-wrap items-start justify-between gap-3">
    <div>
      <h2 class="text-2xl font-semibold text-n-slate-12">
        {{ $t('JRC_CAMPAIGNS.REPORT_LAYOUT.TITLE') }}
      </h2>
      <p class="mb-0 mt-1 text-sm text-n-slate-11">
        {{ $t(currentView.subtitle) }}
      </p>
    </div>
    <button
      v-if="currentView.key === 'performance'"
      type="button"
      class="flex items-center gap-2 rounded-xl border border-n-teal-7 bg-n-background px-4 py-2.5 text-sm font-semibold text-n-teal-11 hover:bg-n-teal-2"
      @click="emit('export')"
    >
      <span class="i-lucide-download size-4" />
      {{ $t('JRC_CAMPAIGNS.EXPORT') }}
    </button>
  </div>
  <div
    role="group"
    :aria-label="$t('JRC_CAMPAIGNS.REPORT_LAYOUT.TITLE')"
    class="mb-4 inline-flex flex-wrap gap-1 rounded-xl border border-n-weak bg-n-background p-1"
  >
    <button
      v-for="view in views"
      :key="view.key"
      type="button"
      class="flex items-center gap-2 rounded-lg px-3 py-2 text-sm font-semibold"
      :class="
        currentView.key === view.key
          ? 'bg-emerald-700 text-white'
          : 'text-n-slate-11 hover:bg-n-alpha-2'
      "
      :aria-pressed="currentView.key === view.key"
      @click="currentView = view"
    >
      <span class="size-4" :class="view.icon" />
      {{ $t(view.title) }}
    </button>
  </div>
  <ReportRecipients
    v-if="currentView.key === 'recipients'"
    :campaigns="campaigns"
  />
  <slot v-else />
</template>
