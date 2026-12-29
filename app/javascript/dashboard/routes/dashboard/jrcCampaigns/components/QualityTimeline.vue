<script setup>
import { computed } from 'vue';
const props = defineProps({
  history: { type: Array, required: true },
  model: { type: String, default: '' },
  selected: { type: Number, default: null },
});
defineEmits(['select']);
const points = computed(() =>
  props.history
    .filter(p => (props.model ? p.templates?.[props.model] : p.number))
    .slice()
    .reverse()
);
const colors = {
  GREEN: ['#047857', 'Saudável'],
  YELLOW: ['#ca8a04', 'Atenção'],
  RED: ['#be123c', 'Crítico'],
  UNKNOWN: ['#8491a1', 'Sem classificação'],
};
const reading = p =>
  colors[props.model ? p.templates[props.model] : p.number] || colors.UNKNOWN;
const date = at =>
  new Date(at * 1000).toLocaleString('pt-BR', {
    timeZone: 'America/Sao_Paulo',
    dateStyle: 'short',
    timeStyle: 'short',
  });
</script>

<template>
  <div v-if="points.length" class="my-3">
    <div class="flex flex-wrap justify-between gap-2 text-xs">
      <span>{{ date(points[0].at) }}</span>
      <span>
        {{ points.length }}
        {{ points.length === 1 ? 'consulta' : 'consultas' }} · {{ 'Brasília' }}
      </span>
      <span v-if="points.length > 1">{{ date(points.at(-1).at) }}</span>
    </div>
    <div class="my-2 flex gap-1 overflow-x-auto py-1">
      <button
        v-for="point in points"
        :key="point.at"
        type="button"
        class="h-10 min-w-3 flex-1 rounded-md"
        :style="{ backgroundColor: reading(point)[0] }"
        :aria-pressed="selected === point.at"
        :class="selected === point.at ? 'ring-2 ring-inset ring-black' : ''"
        :title="date(point.at) + ' · ' + reading(point)[1]"
        :aria-label="date(point.at) + ' · ' + reading(point)[1]"
        @click="$emit('select', point.at)"
      />
    </div>
  </div>
  <p v-else>{{ 'Sem leituras válidas no período.' }}</p>
</template>
