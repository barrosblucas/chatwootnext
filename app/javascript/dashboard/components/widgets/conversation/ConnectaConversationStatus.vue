<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useConfig } from 'dashboard/composables/useConfig';
import { useEmitter } from 'dashboard/composables/emitter';
import { useMapGetter } from 'dashboard/composables/store';
import connectaAPI from 'dashboard/api/connecta';
import ConnectaProtocolDrawer from './ConnectaProtocolDrawer.vue';

const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});
const { t } = useI18n();
const { connectaHumanNumberEnabled } = useConfig();
const getConversationById = useMapGetter('getConversationById');
const scope = ref(null);
const botDisabled = ref(false);
const showProtocol = ref(false);
const protocol = computed(() => scope.value?.case_protocol || '');

const messages = computed(() => {
  if (!scope.value) return [];
  const result = [];
  if (scope.value.state === 'reception')
    result.push(t('CONNECTA.STATUS.RECEPTION'));
  if (scope.value.state === 'pending_activation')
    result.push(t('CONNECTA.STATUS.PENDING_ACTIVATION'));
  if (scope.value.state === 'activation_stuck')
    result.push(t('CONNECTA.STATUS.ACTIVATION_STUCK'));
  if (scope.value.state === 'transferring')
    result.push(t('CONNECTA.STATUS.TRANSFERRING'));
  // Sem transferência, parked é retenção pré-admissão, não transferência.
  if (scope.value.dispatch_state === 'parked') {
    const transferred = [
      'transferring',
      'transferred_out',
      'pending_activation',
      'activation_stuck',
    ].includes(scope.value.state);
    result.push(
      transferred
        ? t('CONNECTA.STATUS.PARKED_TRANSFER')
        : t('CONNECTA.STATUS.PARKED_HELD')
    );
  }
  if (scope.value.dispatch_state === 'uncertain')
    result.push(t('CONNECTA.STATUS.UNCERTAIN'));
  if (botDisabled.value) result.push(t('CONNECTA.BOT_OPTOUT.DISABLED_NOTICE'));
  return result;
});

const PRE_ACTIVE_STATES = ['reception', 'pending_activation'];

const buildAssigneeKey = meta => {
  const assignee = meta?.assignee;
  if (!assignee) return null;
  return `${meta?.assignee_type || ''}:${assignee.id}`;
};

const assigneeKey = computed(() => {
  const conversation = getConversationById.value?.(props.conversationId);
  return buildAssigneeKey(conversation?.meta);
});

const needsScopeRefresh = () =>
  !scope.value ||
  !scope.value.case_protocol ||
  PRE_ACTIVE_STATES.includes(scope.value.state);

let scopeRequestSeq = 0;
let optoutRequestSeq = 0;
let inFlightScopeId = null;
let inFlightRequestSeq = 0;
let queuedScopeRefresh = false;
let lastFetchedAssigneeKey;

const isCurrentConversation = id =>
  String(props.conversationId) === String(id);

const hasAssigneeChanged = data => {
  if (assigneeKey.value !== lastFetchedAssigneeKey) return true;
  if (!data?.meta) return false;
  return buildAssigneeKey(data.meta) !== lastFetchedAssigneeKey;
};

const fetchScope = async id => {
  if (!connectaHumanNumberEnabled || !id) return;
  const targetId = String(id);
  if (inFlightScopeId === targetId) {
    queuedScopeRefresh = true;
    return;
  }

  scopeRequestSeq += 1;
  const requestSeq = scopeRequestSeq;
  inFlightScopeId = targetId;
  inFlightRequestSeq = requestSeq;
  queuedScopeRefresh = false;
  lastFetchedAssigneeKey = assigneeKey.value;

  try {
    const { data } = await connectaAPI.showScope(id);
    if (requestSeq !== scopeRequestSeq || !isCurrentConversation(id)) return;
    scope.value = data;
  } catch (_) {
    if (requestSeq !== scopeRequestSeq || !isCurrentConversation(id)) return;
    scope.value = null;
  } finally {
    if (inFlightRequestSeq === requestSeq) {
      const shouldRefetch =
        queuedScopeRefresh &&
        isCurrentConversation(id) &&
        (needsScopeRefresh() || assigneeKey.value !== lastFetchedAssigneeKey);
      inFlightScopeId = null;
      inFlightRequestSeq = 0;
      queuedScopeRefresh = false;
      if (shouldRefetch) {
        fetchScope(id);
      }
    }
  }
};

const fetchBotOptout = async id => {
  if (!connectaHumanNumberEnabled || !id) return;
  optoutRequestSeq += 1;
  const requestSeq = optoutRequestSeq;
  try {
    const { data } = await connectaAPI.showBotOptout(id);
    if (requestSeq !== optoutRequestSeq || !isCurrentConversation(id)) return;
    botDisabled.value = data.disabled === true;
  } catch (_) {
    if (requestSeq !== optoutRequestSeq || !isCurrentConversation(id)) return;
    botDisabled.value = false;
  }
};

watch(
  [() => props.conversationId, assigneeKey],
  ([id, nextAssignee], [prevId]) => {
    const idChanged =
      prevId === undefined || String(id) !== String(prevId);
    if (idChanged) {
      scope.value = null;
      botDisabled.value = false;
      if (!connectaHumanNumberEnabled || !id) {
        scopeRequestSeq += 1;
        optoutRequestSeq += 1;
        inFlightScopeId = null;
        inFlightRequestSeq = 0;
        queuedScopeRefresh = false;
        lastFetchedAssigneeKey = undefined;
        return;
      }
      fetchScope(id);
      fetchBotOptout(id);
      return;
    }

    if (nextAssignee !== lastFetchedAssigneeKey) {
      fetchScope(id);
    }
  },
  { immediate: true }
);

useEmitter(BUS_EVENTS.CONVERSATION_UPDATED, data => {
  if (
    !props.conversationId ||
    data?.id === undefined ||
    data?.id === null ||
    !isCurrentConversation(data.id)
  ) {
    return;
  }
  if (!needsScopeRefresh() && !hasAssigneeChanged(data)) return;
  fetchScope(props.conversationId);
});
</script>

<template>
  <div v-if="protocol || messages.length" class="border-b border-n-weak">
    <div
      v-if="protocol"
      class="flex flex-wrap items-center gap-2 bg-n-alpha-1 px-4 py-2 text-sm text-n-slate-11"
    >
      <span class="min-w-0 truncate">
        {{ t('CONNECTA.PROTOCOL.PROTOCOL') }}
        <span class="font-mono font-medium text-n-slate-12">
          {{ protocol }}
        </span>
      </span>
      <button
        type="button"
        class="ms-auto rounded-md px-2 py-0.5 text-xs font-medium text-n-brand hover:bg-n-brand/10"
        @click="showProtocol = true"
      >
        {{ t('CONNECTA.PROTOCOL.VIEW_STAGES') }}
      </button>
    </div>
    <div
      v-if="messages.length"
      class="bg-n-amber-3 px-4 py-2 text-sm text-n-amber-11"
    >
      <p v-for="message in messages" :key="message">{{ message }}</p>
    </div>
    <ConnectaProtocolDrawer
      v-if="protocol"
      :show="showProtocol"
      :protocol="protocol"
      :current-conversation-id="conversationId"
      @close="showProtocol = false"
    />
  </div>
</template>
