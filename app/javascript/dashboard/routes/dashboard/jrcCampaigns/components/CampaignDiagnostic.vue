<script setup>
import { ref, watch, onBeforeUnmount } from 'vue';
import api from 'dashboard/api/jrcCampaigns';
const props = defineProps({ payload: { type: Object, default: null } });
const title = 'Diagnóstico preventivo da campanha';
const labels = {
  green: '🟢 Aprovada',
  yellow: '🟡 Atenção',
  red: '🔴 Impedimento',
  gray: '⚪ Indisponível',
};
const results = ref([]);
const note = ref('');
let version = 0;
let timer;
const refresh = () => {
  version += 1;
  const id = version;
  clearTimeout(timer);
  results.value = [];
  if (!props.payload) {
    note.value = 'Preencha o público e escolha a caixa.';
    return;
  }
  note.value = 'Verificando…';
  timer = setTimeout(async () => {
    try {
      const response = await api.diagnostic(props.payload);
      if (id !== version) return;
      results.value = response.data;
      note.value = '';
    } catch {
      if (id === version)
        note.value =
          '⚪ Dados indisponíveis. Confira os campos e tente novamente.';
    }
  }, 600);
};
watch(() => props.payload, refresh, { immediate: true, deep: true });
onBeforeUnmount(() => {
  version += 1;
  clearTimeout(timer);
});
const retry = 'Verificar novamente';
</script>

<template>
  <section
    class="my-3 space-y-2 rounded-xl border border-n-weak p-3 text-xs"
    :aria-label="title"
  >
    <strong>{{ title }}</strong>
    <p role="status">{{ note }}</p>
    <p v-for="(item, index) in results" :key="index">
      <b>{{ labels[item.level] }}</b>
      · {{ item.text }}
    </p>
    <button type="button" class="text-n-blue-11" @click="refresh">
      {{ retry }}
    </button>
  </section>
</template>
