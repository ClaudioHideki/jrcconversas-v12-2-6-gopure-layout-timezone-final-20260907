<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import wootConstants from 'dashboard/constants/globals';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  CHANNEL_TYPES,
  getInboxChannelKey,
  INBOX_CHANNEL_PRESENTATION,
} from 'dashboard/helper/inbox';
import JrcContactCenterAPI from 'dashboard/api/jrcContactCenter';

import HoyaInboxWorkspace from './HoyaInboxWorkspace.vue';
import {
  ASSIGNEE_FILTERS,
  canManageAssigneeFilters,
  assigneeFilterOptions as buildAssigneeFilterOptions,
  resolveAssigneeFilter as resolveAssigneeFilterValue,
} from './omnichannelFilters';

const route = useRoute();
const router = useRouter();
const store = useStore();
const { t } = useI18n();

const page = ref(1);
const channelFilter = ref(route.query.channel || 'all');
const assigneeFilter = ref(ASSIGNEE_FILTERS.ME);
const voiceCalls = ref([]);
const voiceLoading = ref(false);
const contactCenterContext = ref(null);
const voiceError = ref(false);
const isInitializing = ref(true);
let accountGeneration = 0;
let voiceGeneration = 0;

const accountId = computed(() => Number(route.params.accountId));
const currentUser = useMapGetter('getCurrentUser');
const inboxes = useMapGetter('inboxes/getAllInboxes');
const inboxById = useMapGetter('inboxes/getInboxById');
const allOpenConversations = useMapGetter('getAllStatusChats');
const isLoading = useMapGetter('getChatListLoadingStatus');
const conversationError = useMapGetter('getChatListErrorStatus');
const hasEndReached = useMapGetter('conversationPage/getHasEndReached');
const isFeatureEnabledOnAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const currentAccount = computed(() =>
  currentUser.value?.accounts?.find(
    account => Number(account.id) === accountId.value
  )
);

const accountPermissions = computed(
  () => currentAccount.value?.permissions || []
);

const canManageAssignments = computed(() =>
  canManageAssigneeFilters({
    role: store.getters.getCurrentRole,
    customRoleId: store.getters.getCurrentCustomRoleId,
    permissions: accountPermissions.value,
  })
);

const hasContactCenter = computed(
  () =>
    isFeatureEnabledOnAccount.value(
      accountId.value,
      FEATURE_FLAGS.JRC_CONTACT_CENTER
    ) === true &&
    accountPermissions.value.some(permission =>
      ['administrator', 'agent', 'jrc_contact_center_view'].includes(permission)
    )
);

const assigneeFilterOptions = computed(() =>
  buildAssigneeFilterOptions(canManageAssignments.value).map(option => ({
    ...option,
    label: {
      me: t('JRC_CONTACT_CENTER.INBOX.ASSIGNEE.ME'),
      unassigned: t('JRC_CONTACT_CENTER.INBOX.ASSIGNEE.UNASSIGNED'),
      all: t('JRC_CONTACT_CENTER.INBOX.ASSIGNEE.ALL'),
    }[option.key],
  }))
);

const resolveAssigneeFilter = value =>
  resolveAssigneeFilterValue(value, canManageAssignments.value);

const statusFilter = computed(() =>
  route.query.status === wootConstants.STATUS_TYPE.PENDING
    ? wootConstants.STATUS_TYPE.PENDING
    : wootConstants.STATUS_TYPE.OPEN
);
const pending = computed(
  () => statusFilter.value === wootConstants.STATUS_TYPE.PENDING
);

const socialChannelKeys = [
  CHANNEL_TYPES.FACEBOOK,
  CHANNEL_TYPES.INSTAGRAM,
  CHANNEL_TYPES.TIKTOK,
];

const accountInboxes = computed(() =>
  (inboxes.value || []).filter(inbox => {
    const owner = inbox.account_id ?? inbox.accountId;
    return owner == null || Number(owner) === accountId.value;
  })
);

const configuredChannelKeys = computed(() => [
  ...new Set(accountInboxes.value.map(getInboxChannelKey)),
]);

const whatsappOptions = computed(() => {
  const boxes = accountInboxes.value.filter(
    box =>
      getInboxChannelKey(box) === CHANNEL_TYPES.WHATSAPP &&
      Number.isSafeInteger(Number(box.id)) &&
      Number(box.id) > 0
  );
  if (boxes.length === 1 && !boxes[0].name?.trim()) return [];
  const presentation = INBOX_CHANNEL_PRESENTATION[CHANNEL_TYPES.WHATSAPP];
  return boxes.map(box => ({
    ...presentation,
    key: `whatsapp-${box.id}`,
    inboxId: Number(box.id),
    label: box.name?.trim() || `${presentation.label} #${box.id}`,
  }));
});

const selectedInboxId = computed(
  () =>
    whatsappOptions.value.find(option => option.key === channelFilter.value)
      ?.inboxId
);

const conversationFilters = computed(() => ({
  assigneeType: assigneeFilter.value,
  status: statusFilter.value,
  // The shared store merges filters. Clear a previous inbox on "all".
  inboxId: selectedInboxId.value,
  sortBy: wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC,
  page: page.value,
}));

const hasSocialChannels = computed(() =>
  configuredChannelKeys.value.some(key => socialChannelKeys.includes(key))
);

const individualChannelKeys = computed(() =>
  configuredChannelKeys.value.filter(key => !socialChannelKeys.includes(key))
);

const channelFilterOptions = computed(() => [
  {
    key: 'all',
    label: t('JRC_CONTACT_CENTER.INBOX.CHANNELS.ALL'),
    icon: 'i-lucide-inbox',
    iconClass: 'text-n-blue-10',
  },
  ...(hasContactCenter.value && !pending.value
    ? [
        {
          key: 'voice',
          label: t('JRC_CONTACT_CENTER.INBOX.CHANNELS.VOICE'),
          icon: 'i-lucide-phone-call',
          iconClass: 'text-n-teal-10',
        },
      ]
    : []),
  ...(hasSocialChannels.value
    ? [
        {
          key: 'social',
          label: t('JRC_CONTACT_CENTER.INBOX.CHANNELS.SOCIAL'),
          icon: 'i-lucide-share-2',
          iconClass: 'text-n-ruby-10',
        },
      ]
    : []),
  ...individualChannelKeys.value.map(key => ({
    key,
    ...(INBOX_CHANNEL_PRESENTATION[key] || INBOX_CHANNEL_PRESENTATION.api),
  })),
  ...whatsappOptions.value,
]);

const conversations = computed(() => {
  const items = allOpenConversations.value({
    assigneeType: assigneeFilter.value,
    status: statusFilter.value,
  });

  if (channelFilter.value === 'all') return items;
  if (channelFilter.value === 'voice') return [];
  if (selectedInboxId.value) {
    return items.filter(
      item => Number(item.inbox_id) === selectedInboxId.value
    );
  }

  return items.filter(conversation => {
    const inbox = inboxById.value(conversation.inbox_id);
    const channelKey = getInboxChannelKey(inbox);
    if (channelFilter.value === 'social') {
      return socialChannelKeys.includes(channelKey);
    }
    return channelKey === channelFilter.value;
  });
});

const currentConversationId = computed(() =>
  route.params.type === 'conversation' ? Number(route.params.id) : null
);
const currentCallId = computed(() =>
  route.params.type === 'call' ? Number(route.params.id) : null
);
const isCurrentListLoading = computed(() =>
  channelFilter.value === 'voice'
    ? voiceLoading.value
    : isLoading.value || (channelFilter.value === 'all' && voiceLoading.value)
);

const canLoadMore = computed(
  () =>
    channelFilter.value !== 'voice' &&
    !isLoading.value &&
    !conversationError.value &&
    !hasEndReached.value(assigneeFilter.value)
);

const fetchConversations = async ({ reset = false } = {}) => {
  if (reset) {
    page.value = 1;
    store.dispatch('conversationPage/reset');
    store.dispatch('emptyAllConversations');
  }
  store.dispatch('updateChatListFilters', conversationFilters.value);
  await store.dispatch('fetchAllConversations');
};

const fetchVoiceCalls = async () => {
  voiceGeneration += 1;
  const version = voiceGeneration;
  voiceError.value = false;
  if (!hasContactCenter.value || pending.value) {
    voiceCalls.value = [];
    contactCenterContext.value = null;
    voiceLoading.value = false;
    return;
  }

  voiceLoading.value = true;
  try {
    const [callsResponse, contextResponse] = await Promise.all([
      JrcContactCenterAPI.calls(accountId.value, {
        limit: 50,
        assignee_type: assigneeFilter.value,
      }),
      JrcContactCenterAPI.context(accountId.value),
    ]);
    if (version !== voiceGeneration) return;
    voiceCalls.value = callsResponse.data.items || [];
    contactCenterContext.value = contextResponse.data;
  } catch {
    if (version === voiceGeneration) {
      voiceCalls.value = [];
      contactCenterContext.value = null;
      voiceError.value = true;
    }
  } finally {
    if (version === voiceGeneration) voiceLoading.value = false;
  }
};

const replaceInboxRoute = query =>
  router.replace({
    name: 'inbox_view',
    params: { accountId: route.params.accountId },
    query,
  });

const setChannelFilter = async key => {
  channelFilter.value = key;
  await replaceInboxRoute({
    ...route.query,
    channel: key === 'all' ? undefined : key,
    assignee: assigneeFilter.value,
  });
};

const setStatusFilter = key =>
  replaceInboxRoute({
    ...route.query,
    status: key === wootConstants.STATUS_TYPE.PENDING ? key : undefined,
    channel: channelFilter.value === 'voice' ? undefined : route.query.channel,
    assignee: assigneeFilter.value,
  });

const setAssigneeFilter = async key => {
  const resolved = resolveAssigneeFilter(key);
  if (resolved === assigneeFilter.value) return;

  assigneeFilter.value = resolved;
  await replaceInboxRoute({
    ...route.query,
    assignee: resolved,
    channel: channelFilter.value === 'all' ? undefined : channelFilter.value,
  });
};

const openConversation = conversation => {
  if (currentConversationId.value === conversation.id) return;
  router.push({
    name: 'inbox_view_conversation',
    params: {
      accountId: route.params.accountId,
      type: 'conversation',
      id: conversation.id,
    },
    query: route.query,
  });
};

const openVoiceCall = call => {
  if (currentCallId.value === call.id) return;
  router.push({
    name: 'inbox_view_conversation',
    params: {
      accountId: route.params.accountId,
      type: 'call',
      id: call.id,
    },
    query: route.query,
  });
};

const loadMore = async () => {
  if (!canLoadMore.value) return;
  page.value += 1;
  await fetchConversations();
};

const inboxFor = conversation => inboxById.value(conversation.inbox_id) || {};

watch(
  () => route.query.channel,
  key => {
    const available = channelFilterOptions.value.some(
      option => option.key === key
    );
    channelFilter.value = available ? key : 'all';
  }
);

watch(
  [
    accountId,
    () => route.query.assignee,
    statusFilter,
    () =>
      /^whatsapp-\d+$/.test(route.query.channel) ? route.query.channel : null,
    canManageAssignments,
    hasContactCenter,
  ],
  async () => {
    accountGeneration += 1;
    const version = accountGeneration;
    isInitializing.value = true;
    voiceGeneration += 1;
    page.value = 1;
    voiceCalls.value = [];
    contactCenterContext.value = null;
    voiceError.value = false;
    store.dispatch('clearSelectedState');
    store.dispatch('emptyAllConversations');

    if (!inboxes.value?.length) await store.dispatch('inboxes/get');
    if (version !== accountGeneration) return;

    assigneeFilter.value = resolveAssigneeFilter(route.query.assignee);
    channelFilter.value = channelFilterOptions.value.some(
      option => option.key === route.query.channel
    )
      ? route.query.channel
      : 'all';

    await Promise.all([
      fetchConversations({ reset: true }).finally(() => {
        if (version === accountGeneration) isInitializing.value = false;
      }),
      fetchVoiceCalls(),
    ]);
  },
  { immediate: true }
);

onBeforeUnmount(() => {
  accountGeneration += 1;
  voiceGeneration += 1;
});
</script>

<template>
  <HoyaInboxWorkspace
    :key="accountId"
    :account-id="accountId"
    :calls="voiceCalls"
    :conversations="conversations"
    :channels="channelFilterOptions"
    :assignees="assigneeFilterOptions"
    :assignee-filter="assigneeFilter"
    :status-filter="statusFilter"
    :channel-filter="channelFilter"
    :current-call-id="currentCallId"
    :current-conversation-id="currentConversationId"
    :inbox-for="inboxFor"
    :context="contactCenterContext"
    :loading="isCurrentListLoading"
    :ready="!isInitializing"
    :voice-error="voiceError"
    :conversation-error="channelFilter !== 'voice' && conversationError"
    :can-load-more="canLoadMore"
    @select-call="openVoiceCall"
    @select-conversation="openConversation"
    @channel-change="setChannelFilter"
    @assignee-change="setAssigneeFilter"
    @status-change="setStatusFilter"
    @load-more="loadMore"
    @refresh="fetchVoiceCalls"
    @retry-conversations="fetchConversations({ reset: true })"
  />
</template>
