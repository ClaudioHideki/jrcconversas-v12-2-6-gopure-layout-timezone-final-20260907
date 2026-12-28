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
import ConversationApi from 'dashboard/api/inbox/conversation';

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
const queueLoading = ref(false);
const queueError = ref(false);
const queueHasMore = ref(false);
let accountGeneration = 0;
let voiceGeneration = 0;

const accountId = computed(() => Number(route.params.accountId));
const currentUser = useMapGetter('getCurrentUser');
const inboxes = useMapGetter('inboxes/getAllInboxes');
const inboxById = useMapGetter('inboxes/getInboxById');
const allOpenConversations = useMapGetter('getAllStatusChats');
const listLoading = useMapGetter('getChatListLoadingStatus');
const listError = useMapGetter('getChatListErrorStatus');
const isLoading = computed(() => listLoading.value || queueLoading.value);
const conversationError = computed(() => listError.value || queueError.value);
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

const conversationFilters = computed(() => ({
  assigneeType: assigneeFilter.value,
  inboxId: undefined,
  status: wootConstants.STATUS_TYPE.OPEN,
  sortBy: wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC,
  page: page.value,
}));

const socialChannelKeys = [
  CHANNEL_TYPES.FACEBOOK,
  CHANNEL_TYPES.INSTAGRAM,
  CHANNEL_TYPES.TIKTOK,
];

const configuredChannelKeys = computed(() => [
  ...new Set((inboxes.value || []).map(getInboxChannelKey)),
]);

// Only the named, authorized WhatsApp inbox gets a shared waiting queue.
const constructionId = computed(() => {
  const box = inboxes.value?.find(inbox => {
    const owner = inbox.account_id ?? inbox.accountId;
    return (
      (owner == null || Number(owner) === accountId.value) &&
      getInboxChannelKey(inbox) === CHANNEL_TYPES.WHATSAPP &&
      inbox.name?.trim() === 'Construtora JRC - WhatsApp Oficial'
    );
  });
  return box ? Number(box.id) : null;
});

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
  ...(hasContactCenter.value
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
    constructionId:
      key === CHANNEL_TYPES.WHATSAPP ? constructionId.value : null,
    ...(INBOX_CHANNEL_PRESENTATION[key] || INBOX_CHANNEL_PRESENTATION.api),
  })),
]);

const isVisibleInQueue = chat => {
  // A bot handles the URA while the conversation still awaits a person.
  const agent =
    chat.meta?.assignee_type === 'AgentBot'
      ? chat.assignee_id
      : (chat.meta?.assignee?.id ?? chat.assignee_id);
  if (assigneeFilter.value === ASSIGNEE_FILTERS.UNASSIGNED) return !agent;
  return (
    assigneeFilter.value === ASSIGNEE_FILTERS.ALL ||
    !agent ||
    agent === currentUser.value.id
  );
};

const conversations = computed(() => {
  let items = allOpenConversations.value({
    assigneeType: assigneeFilter.value,
    status: wootConstants.STATUS_TYPE.OPEN,
  });

  if (constructionId.value) {
    const queue = allOpenConversations
      .value({
        inboxId: constructionId.value,
        status: wootConstants.STATUS_TYPE.ALL,
      })
      .filter(
        chat =>
          Number(chat.inbox_id) === constructionId.value &&
          ['open', 'pending'].includes(chat.status) &&
          isVisibleInQueue(chat)
      );
    const rest = items.filter(
      chat => Number(chat.inbox_id) !== constructionId.value
    );
    const distinct = new Map(queue.map(chat => [chat.id, chat]));
    items = rest.concat(
      [...distinct.values()].sort(
        (a, b) => b.last_activity_at - a.last_activity_at
      )
    );
  }

  if (channelFilter.value === 'all') return items;
  if (channelFilter.value === 'voice') return [];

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
    (!hasEndReached.value(assigneeFilter.value) || queueHasMore.value)
);

const fetchQueue = async (inboxId, version) => {
  queueError.value = false;
  queueHasMore.value = false;
  if (!inboxId) return;
  queueLoading.value = true;
  try {
    const pages = await Promise.all(
      ['open', 'pending'].map(status =>
        ConversationApi.get({
          ...conversationFilters.value,
          inboxId,
          status,
          assigneeType:
            assigneeFilter.value === ASSIGNEE_FILTERS.UNASSIGNED
              ? ASSIGNEE_FILTERS.UNASSIGNED
              : ASSIGNEE_FILTERS.ALL,
        })
      )
    );
    if (version !== accountGeneration || constructionId.value !== inboxId)
      return;
    const chats = pages.flatMap(response => response.data.data.payload);
    queueHasMore.value = chats.length > 0;
    const visible = chats.filter(
      chat =>
        Number(chat.inbox_id) === inboxId &&
        (chat.account_id == null ||
          Number(chat.account_id) === accountId.value) &&
        isVisibleInQueue(chat)
    );
    store.commit('SET_ALL_CONVERSATION', visible);
  } catch {
    if (version === accountGeneration) queueError.value = true;
  } finally {
    if (version === accountGeneration) queueLoading.value = false;
  }
};

const fetchConversations = async ({ reset = false } = {}) => {
  if (reset) {
    page.value = 1;
    store.dispatch('conversationPage/reset');
    store.dispatch('emptyAllConversations');
  }
  store.dispatch('updateChatListFilters', conversationFilters.value);
  await Promise.all([
    store.dispatch('fetchAllConversations'),
    reset || queueHasMore.value
      ? fetchQueue(constructionId.value, accountGeneration)
      : null,
  ]);
};

const fetchVoiceCalls = async () => {
  voiceGeneration += 1;
  const version = voiceGeneration;
  voiceError.value = false;
  if (!hasContactCenter.value) {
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
    canManageAssignments,
    hasContactCenter,
    constructionId,
  ],
  async () => {
    accountGeneration += 1;
    const version = accountGeneration;
    isInitializing.value = true;
    queueLoading.value = false;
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
    @load-more="loadMore"
    @refresh="fetchVoiceCalls"
    @retry-conversations="fetchConversations({ reset: true })"
  />
</template>
