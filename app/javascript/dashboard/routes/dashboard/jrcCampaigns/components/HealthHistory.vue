<script setup>
import { computed, ref } from 'vue';
import QualityTimeline from './QualityTimeline.vue';
import HealthAssessment from './HealthAssessment.vue';
import {
  useHealthLabels,
  statusLabel,
  tierLabel,
  date,
  qualityLabels,
  dots,
  ink,
} from './healthPresentation';
const props = defineProps({
  data: { type: Object, required: true },
  now: { type: Number, required: true },
  unavailable: Boolean,
});
const labelFor = useHealthLabels();
const selected = ref({});
const focus = ref('');
const activityPanel = ref(null);
const days = ref(7);
const range = history =>
  history.filter(
    point =>
      !point.error &&
      point.at * 1000 >= props.now - days.value * 86400000 &&
      point.at * 1000 <= props.now + 60000
  );
const historyBox = ref('');
const historyModel = ref({});
const historyNames = history =>
  [
    ...new Set(
      range(history).flatMap(point => Object.keys(point.templates || {}))
    ),
  ].sort();
const rate = (count, total) =>
  total
    ? (count / total).toLocaleString('pt-BR', {
        style: 'percent',
        minimumFractionDigits: 1,
        maximumFractionDigits: 1,
      })
    : '—';
const expired = sample =>
  props.unavailable ||
  sample.error ||
  props.now / 1000 - sample.at > 1800 ||
  sample.at > props.now / 1000 + 60;

const rows = computed(() =>
  [
    ...new Set([
      ...Object.keys(props.data.inboxes),
      ...Object.keys(props.data.samples),
    ]),
  ]
    .filter(id => !historyBox.value || id === historyBox.value)
    .map(id => {
      const history = props.data.samples[id] || [];
      const points = range(history);
      const latest = history[0];
      const box = props.data.catalog?.[id];
      const fresh =
        latest && !expired(latest) && box?.fresh !== false && points.length;
      let current = fresh ? latest.number : 'UNKNOWN';
      if (!props.unavailable && box?.number.color === 'RED') current = 'RED';
      return {
        id,
        history,
        points,
        current,
        name: props.data.inboxes[id] || labelFor('REMOVED'),
      };
    })
);
const chosen = computed(
  () =>
    rows.value.find(r => r.id === focus.value) ||
    rows.value.find(r => r.points.length) ||
    rows.value[0]
);
const sample = computed(
  () =>
    chosen.value?.points.find(p => p.at === selected.value[chosen.value.id]) ||
    chosen.value?.points[0]
);
const id = computed(() => chosen.value?.id);
function pick(key, at) {
  focus.value = key;
  selected.value[key] = at;
}
function seeActivity() {
  activityPanel.value.open = true;
  activityPanel.value.scrollIntoView?.({ block: 'nearest' });
}
</script>

<template>
  <section
    class="min-w-0 rounded-xl border border-n-weak bg-n-background p-4 shadow-sm"
  >
    <div class="mb-4 flex flex-wrap items-center gap-3">
      <div class="mr-auto">
        <h3 class="text-lg font-bold">{{ labelFor('EVOLUTION') }}</h3>
        <p class="text-n-slate-11">{{ labelFor('TIMELINE') }}</p>
      </div>
      <select
        v-model="historyBox"
        :aria-label="labelFor('NUMBER_HISTORY')"
        class="!m-0 !h-10 !w-auto max-w-full !rounded-lg !border !border-n-weak !bg-n-background !pl-3 !pr-8"
      >
        <option value="">{{ labelFor('ALL_NUMBERS') }}</option>
        <option v-for="(name, key) in data.inboxes" :key="key" :value="key">
          {{ name }}
        </option>
      </select>
      <div class="flex rounded-lg border border-n-weak bg-n-alpha-1 p-0.5">
        <button
          v-for="n in [7, 15, 30]"
          :key="n"
          type="button"
          :aria-pressed="days === n"
          class="rounded-md px-4 py-2 font-medium"
          :class="days === n && 'bg-emerald-800 text-white'"
          @click="
            days = n;
            selected = {};
            historyModel = {};
          "
        >
          {{ n }} {{ labelFor('DAYS') }}
        </button>
      </div>
    </div>
    <div class="overflow-hidden rounded-lg border border-n-weak">
      <div
        class="hidden grid-cols-[22%_1fr_20%] bg-n-alpha-1 text-xs font-semibold sm:grid"
      >
        <span class="p-3">{{ labelFor('LINE') }}</span>
        <span class="p-3">{{ labelFor('RECORDED') }}</span>
        <span class="p-3">{{ labelFor('CURRENT') }}</span>
      </div>
      <div
        v-for="r in rows"
        :key="r.id"
        class="grid items-center border-t border-n-weak sm:grid-cols-[22%_minmax(0,1fr)_20%]"
        :class="r.id === id && 'bg-emerald-50/60 dark:bg-emerald-950/30'"
      >
        <button
          class="break-words p-3 text-left font-bold"
          type="button"
          @click="pick(r.id, r.points[0]?.at)"
        >
          {{ r.name }}
        </button>
        <div class="min-w-0 border-n-weak px-3 py-2 sm:border-x">
          <QualityTimeline
            v-if="r.points.length"
            :history="r.points"
            :selected="r.id === id ? sample?.at : null"
            @select="pick(r.id, $event)"
          />
          <p v-else>{{ labelFor('NO_POINTS') }}</p>
          <p v-if="r.history[0]?.error" class="text-amber-700">
            {{ r.history[0].reason || labelFor('ERROR') }}
          </p>
        </div>
        <button
          type="button"
          class="flex items-center gap-2 p-3 text-left"
          @click="pick(r.id, r.points[0]?.at)"
        >
          <span
            class="size-2.5 shrink-0 rounded-full"
            :class="dots[r.current]"
          />
          {{
            r.current === 'UNKNOWN'
              ? labelFor('UNKNOWN_NOW')
              : qualityLabels[r.current]
          }}
          <span class="i-lucide-chevron-right ml-auto size-4 shrink-0" />
        </button>
      </div>
      <p v-if="!rows.length" class="p-3">{{ labelFor('EMPTY') }}</p>
    </div>
    <div
      v-if="rows.some(r => r.points.length)"
      class="mt-3 flex flex-wrap gap-4 text-xs"
    >
      <span
        v-for="(title, key) in qualityLabels"
        :key="key"
        class="flex items-center gap-1"
      >
        <span class="size-2.5 rounded-full" :class="dots[key]" />
        {{ title }}
      </span>
    </div>
  </section>
  <template v-if="sample">
    <section
      class="rounded-xl border border-n-weak bg-n-background px-4 shadow-sm"
    >
      <div
        class="flex flex-wrap items-center justify-between gap-2 border-b border-n-weak py-3"
      >
        <h3 class="border-l-4 border-emerald-700 pl-3 text-base font-bold">
          {{ chosen.name }} · {{ labelFor('PICKED') }}
        </h3>
        <select
          :value="sample.at"
          :aria-label="labelFor('PICKED')"
          class="!m-0 !h-9 !w-auto max-w-full !rounded-lg !pl-2 !pr-8"
          @change="pick(id, Number($event.target.value))"
        >
          <option
            v-for="(point, index) in chosen.points"
            :key="point.at"
            :value="point.at"
          >
            {{ date(point.at) }} ·
            {{
              index
                ? qualityLabels[point.number]
                : labelFor(
                    point === chosen.history[0] && !expired(point)
                      ? 'LATEST'
                      : 'HISTORY_READING'
                  )
            }}
          </option>
        </select>
      </div>
      <div class="flex flex-wrap justify-between gap-3 py-4">
        <p>
          {{ labelFor('NUMBER') }}
          <strong :class="ink[sample.number]">
            {{ qualityLabels[sample.number] }}
          </strong>
        </p>
        <p>
          {{ labelFor('CONNECTION') }} ·
          <strong>{{ statusLabel(sample.status) }}</strong>
        </p>
        <p>
          {{ labelFor('TIER') }} ·
          <strong>{{ tierLabel(sample.tier) }}</strong>
        </p>
        <button
          type="button"
          class="font-semibold text-emerald-700 dark:text-emerald-300"
          @click="seeActivity"
        >
          {{ labelFor('JRC_DETAILS') }}
        </button>
      </div>
      <p
        v-if="sample === chosen.history[0] && expired(sample)"
        class="text-amber-700"
      >
        {{ sample.reason || labelFor('ERROR') }}
      </p>
      <p class="border-t border-n-weak py-2 text-xs text-n-slate-11">
        {{ labelFor('RESUME_NOTE') }}
      </p>
    </section>
    <details
      ref="activityPanel"
      class="rounded-xl border border-n-weak bg-n-background p-3"
    >
      <summary class="cursor-pointer font-semibold">
        {{ labelFor('ACTIVITY') }}
      </summary>
      <HealthAssessment expanded :activity="sample.activity" />
      <div v-if="sample.activity" class="mt-3 space-y-1 text-xs">
        <p>
          {{ labelFor('ACTIVE') }} ·
          {{ sample.activity.active?.join(', ') || '—' }}
        </p>
        <p>
          {{ labelFor('REPEATED') }} · {{ sample.activity.repeated }} ·
          {{ labelFor('WITHDRAWALS') }} ·
          {{ sample.activity.withdrawals }}
        </p>
        <article
          v-for="row in sample.activity.rows"
          :key="row.campaign + '-' + row.template"
          class="rounded-lg border border-n-weak p-3"
        >
          <strong class="break-words text-sm">
            {{
              labelFor('REPORT_ROW', {
                id: row.campaign,
                template: row.template,
              })
            }}
          </strong>
          <dl class="mt-2 grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-5">
            <div
              v-for="key in ['sent', 'delivered', 'read', 'replied', 'failed']"
              :key="key"
            >
              <dt class="text-n-slate-11 first-letter:uppercase">
                {{ labelFor(key.toUpperCase()) }}
              </dt>
              <dd class="font-semibold">
                {{
                  key === 'sent' || key === 'failed'
                    ? row[key]
                    : labelFor('PERCENT_COUNT', {
                        count: row[key],
                        percent: rate(row[key], row.sent),
                      })
                }}
              </dd>
              <span v-if="key === 'sent'">
                {{ labelFor('HOUR_COUNT', { count: row.hour }) }}
              </span>
            </div>
          </dl>
          <span
            v-for="(n, code) in row.errors"
            :key="code"
            class="mr-2 mt-2 inline-flex rounded bg-n-alpha-1 px-2 py-1"
          >
            {{ labelFor('CODE_COUNT', { code, count: n }) }}
          </span>
        </article>
        <p>
          {{ labelFor('CAUTION') }}
        </p>
      </div>
    </details>
    <details
      class="min-w-0 rounded-xl border border-n-weak bg-n-background p-3"
    >
      <summary class="cursor-pointer font-semibold">
        {{ labelFor('READ_MODELS') }}
      </summary>
      <p v-if="!historyNames(chosen.history).length">
        {{ labelFor('NO_MODELS') }}
      </p>
      <div
        v-if="historyNames(chosen.history).length"
        class="mt-4 border-t border-n-weak pt-3"
      >
        <label>
          {{ labelFor('HISTORY_MODELS') }}
          <select v-model="historyModel[id]" class="max-w-full">
            <option :value="undefined">
              {{ labelFor('ALL_MODELS') }}
            </option>
            <option
              v-for="name in historyNames(chosen.history)"
              :key="name"
              :value="name"
            >
              {{ name }}
            </option>
          </select>
        </label>
        <div v-if="historyModel[id]">
          <strong>{{ labelFor('MODEL_OFFICIAL') }}</strong>
          <QualityTimeline
            :history="chosen.points"
            :model="historyModel[id]"
            :selected="sample.at"
            @select="selected[id] = $event"
          />
          <p v-if="!sample.templates?.[historyModel[id]]">
            {{ labelFor('MODEL_NO_POINT') }}
          </p>
          <h3 class="font-semibold">
            {{ labelFor('MODEL_INTERNAL') }}
          </h3>
          <HealthAssessment
            expanded
            :activity="sample.activity"
            :model="historyModel[id]"
          />
        </div>
        <div
          v-for="(score, name) in sample.templates"
          v-show="!historyModel[id] || historyModel[id] === name"
          :key="name"
          class="my-2 flex flex-wrap justify-between gap-2 border-t border-n-weak pt-2"
        >
          <button
            type="button"
            class="text-n-blue-11"
            @click="historyModel[id] = name"
          >
            {{ name }}
          </button>
          <span>
            {{ statusLabel(sample.details?.[name]?.category) }} ·
            {{ statusLabel(sample.details?.[name]?.status) }} ·
            {{
              score === 'UNKNOWN'
                ? labelFor('MODEL_UNKNOWN')
                : qualityLabels[score]
            }}
          </span>
        </div>
      </div>
    </details>
  </template>
</template>
