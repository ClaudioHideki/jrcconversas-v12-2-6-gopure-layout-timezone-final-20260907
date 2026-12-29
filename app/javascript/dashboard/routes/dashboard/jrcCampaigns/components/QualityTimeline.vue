<script setup>
import { computed } from 'vue';
import { useHealthLabels } from './healthPresentation';
const props = defineProps({
  history: { type: Array, required: true },
  model: { type: String, default: '' },
  selected: { type: Number, default: null },
});
defineEmits(['select']);
const l = useHealthLabels();
const points = computed(() =>
  props.history.filter(p =>
    props.model ? p.templates?.[props.model] : p.number
  )
);
const colors = {
  GREEN: ['bg-emerald-400', 'Saudável'],
  YELLOW: ['bg-amber-400', 'Atenção'],
  RED: ['bg-rose-400', 'Crítico'],
  UNKNOWN: ['bg-slate-300', 'Sem classificação'],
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
  <div v-if="points.length" class="min-w-0">
    <div
      class="flex flex-wrap justify-between gap-1 text-[11px] text-n-slate-11"
    >
      <span>{{ date(points.at(-1).at) }}</span>
      <span>
        {{
          points.length === 1
            ? l('ONE_POINT')
            : l('MANY_POINTS', { count: points.length })
        }}
      </span>
      <span v-if="points.length > 1">{{ date(points[0].at) }}</span>
    </div>
    <div class="mt-1 flex gap-1 overflow-x-auto py-1" dir="rtl">
      <button
        v-for="point in points"
        :key="point.at"
        type="button"
        class="h-5 min-w-3 max-w-10 flex-1 rounded hover:ring-2 hover:ring-inset hover:ring-emerald-900"
        :aria-pressed="selected === point.at"
        :class="[
          reading(point)[0],
          selected === point.at && 'ring-2 ring-inset ring-slate-900',
        ]"
        :title="date(point.at) + ' · ' + reading(point)[1]"
        :aria-label="date(point.at) + ' · ' + reading(point)[1]"
        @click="$emit('select', point.at)"
      />
    </div>
  </div>
  <p v-else>{{ l('NO_VALID') }}</p>
</template>
