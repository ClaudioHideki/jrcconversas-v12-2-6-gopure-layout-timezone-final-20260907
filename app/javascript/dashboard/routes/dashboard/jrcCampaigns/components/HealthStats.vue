<script setup>
defineProps({ cards: { type: Array, required: true }, overview: Boolean });
defineEmits(['choose']);
const palette = {
  green: [
    'border-emerald-200 bg-emerald-50 text-emerald-900',
    'bg-emerald-100 text-emerald-700',
    'border-l-emerald-600',
  ],
  blue: [
    'border-indigo-200 bg-indigo-50 text-indigo-950',
    'bg-indigo-100 text-indigo-700',
    'border-l-indigo-600',
  ],
  amber: [
    'border-amber-200 bg-amber-50 text-amber-950',
    'bg-amber-100 text-amber-700',
    'border-l-amber-500',
  ],
  red: [
    'border-rose-200 bg-rose-50 text-rose-950',
    'bg-rose-100 text-rose-700',
    'border-l-rose-600',
  ],
  gray: [
    'border-slate-200 bg-slate-50 text-slate-900',
    'bg-slate-100 text-slate-700',
    'border-l-slate-400',
  ],
};
</script>

<template>
  <div class="grid grid-cols-2 gap-3 lg:grid-cols-4">
    <component
      :is="action ? 'button' : 'div'"
      v-for="{ label, value, tone, icon, action } in cards"
      :key="label"
      :type="action ? 'button' : undefined"
      class="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border p-3 text-left shadow-sm dark:border-n-weak dark:bg-n-solid-2 dark:text-n-slate-12 xl:p-4"
      :class="[
        palette[tone][0],
        overview ? 'min-h-24' : ['border-l-4', palette[tone][2]],
        !action && '!border-l !border-n-weak !bg-n-background !text-n-slate-12',
        action && 'transition-shadow hover:shadow-md',
      ]"
      @click="action && $emit('choose', action)"
    >
      <span
        class="grid shrink-0 place-items-center"
        :class="[
          palette[tone][1],
          overview ? 'size-10 !bg-transparent' : 'size-9 rounded-full',
        ]"
      >
        <span
          :class="[icon, overview ? 'size-10' : 'size-5']"
          aria-hidden="true"
        />
      </span>
      <span
        class="min-w-0 flex-1 break-words"
        :class="overview && 'border-l border-current/20 pl-3'"
      >
        <span
          class="block font-medium"
          :class="overview ? 'text-sm' : 'text-[13px]'"
        >
          {{ label }}
        </span>
        <strong
          class="mt-0.5 block leading-tight"
          :class="[
            typeof value === 'number' ? 'text-2xl' : 'text-base',
            overview && '!text-3xl',
            !action &&
              {
                red: 'text-rose-700 dark:text-rose-300',
                amber: 'text-amber-800 dark:text-amber-300',
                green: 'text-emerald-700 dark:text-emerald-300',
              }[tone],
          ]"
        >
          {{ value?.toLocaleString('pt-BR') ?? '—' }}
        </strong>
      </span>
    </component>
  </div>
</template>
