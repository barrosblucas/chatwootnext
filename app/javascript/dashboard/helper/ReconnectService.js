import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { differenceInSeconds } from 'date-fns';
import { isConnectaDashboardParams } from 'dashboard/helper/connectaDashboardTabs';
import {
  isAConversationRoute,
  isAInboxViewRoute,
} from 'dashboard/helper/routeHelpers';

const MAX_DISCONNECT_SECONDS = 10800;

// The disconnect delay threshold is added to account for delays in identifying
// disconnections (for example, the websocket disconnection takes up to 3 seconds)
// while fetching the latest updated conversations or messages.
const DISCONNECT_DELAY_THRESHOLD = 15;

class ReconnectService {
  constructor(store, router) {
    this.store = store;
    this.router = router;
    this.disconnectTime = null;

    this.setupEventListeners();
  }

  disconnect = () => this.removeEventListeners();

  setupEventListeners = () => {
    window.addEventListener('online', this.handleOnlineEvent);
    emitter.on(BUS_EVENTS.WEBSOCKET_RECONNECT, this.onReconnect);
    emitter.on(BUS_EVENTS.WEBSOCKET_DISCONNECT, this.onDisconnect);
  };

  removeEventListeners = () => {
    window.removeEventListener('online', this.handleOnlineEvent);
    emitter.off(BUS_EVENTS.WEBSOCKET_RECONNECT, this.onReconnect);
    emitter.off(BUS_EVENTS.WEBSOCKET_DISCONNECT, this.onDisconnect);
  };

  getSecondsSinceDisconnect = () =>
    this.disconnectTime
      ? Math.max(differenceInSeconds(new Date(), this.disconnectTime), 0)
      : 0;

  // Force reload if the user is disconnected for more than 3 hours
  handleOnlineEvent = () => {
    if (this.getSecondsSinceDisconnect() >= MAX_DISCONNECT_SECONDS) {
      window.location.reload();
    }
  };

  fetchConversations = async () => {
    const filters = this.store.getters.getChatListFilters;
    const isConnectaTab = isConnectaDashboardParams(filters);
    const isBotTab =
      filters?.conversationType === 'bot' ||
      (isConnectaTab && filters?.connectaTab === 'bot');
    // Connecta tabs are server membership replaced on page 1: a partial
    // updatedWithin refetch would arrive with meta.all_count for the whole
    // tab but an empty payload, wiping the visible list until F5. Refetch
    // the full page 1 instead so active threads stay while departed ones
    // leave cleanly; pagination restarts at page 1.
    if (isBotTab) {
      await this.store.dispatch('updateChatListFilters', {
        page: 1,
        updatedWithin: null,
      });
      const botFilters = {
        ...this.store.getters.getChatListFilters,
        page: 1,
      };
      delete botFilters.updatedWithin;
      await this.store.dispatch('fetchBotConversations', botFilters);
    } else if (isConnectaTab) {
      await this.store.dispatch('updateChatListFilters', {
        page: 1,
        updatedWithin: null,
      });
      await this.store.dispatch('fetchAllConversations');
    } else {
      await this.store.dispatch('updateChatListFilters', {
        page: null,
        updatedWithin:
          this.getSecondsSinceDisconnect() + DISCONNECT_DELAY_THRESHOLD,
      });
      await this.store.dispatch('fetchAllConversations');
    }
    // Reset the updatedWithin in the store chat list filter after fetching conversations when the user is reconnected
    await this.store.dispatch('updateChatListFilters', {
      updatedWithin: null,
    });
    await this.reconcileConversationTab();
    // Badges (including Bot while another tab is selected) refresh through
    // the same debounced queue signal as live cable events.
    emitter.emit('fetch_conversation_stats');
  };

  // The fetch above asks for one tab, so a conversation that LEFT that tab while the socket was
  // down is not in the answer, and the merge that applies it only ever adds or replaces. The stale
  // copy stays on the list.
  //
  // The list watcher normally catches that, but only when the list ends up longer than the tab's
  // count, which needs the whole tab to fit in what the agent has loaded. On a tab of several
  // pages the residue hides inside the count and nothing on screen contradicts anything, so the
  // one moment we know events were missed is the moment to ask outright.
  reconcileConversationTab = async () => {
    await this.store.dispatch(
      'reconcileConversationTab',
      this.store.getters.getChatListFilters
    );
  };

  fetchFilteredOrSavedConversations = async queryData => {
    try {
      await this.store.dispatch('fetchFilteredConversations', {
        queryData,
        page: 1,
      });
    } catch (error) {
      // Ignore error, reconnect flow should continue
    }
  };

  fetchConversationsOnReconnect = async () => {
    const {
      getAppliedConversationFiltersQuery,
      'customViews/getActiveConversationFolder': activeFolder,
    } = this.store.getters;
    const query = getAppliedConversationFiltersQuery?.payload?.length
      ? getAppliedConversationFiltersQuery
      : activeFolder?.query;
    if (query) {
      await this.fetchFilteredOrSavedConversations(query);
    } else {
      await this.fetchConversations();
    }
  };

  fetchConversationMessagesOnReconnect = async () => {
    const { conversation_id: conversationId } =
      this.router.currentRoute.value.params;
    if (conversationId) {
      await this.store.dispatch('syncActiveConversationMessages', {
        conversationId: Number(conversationId),
      });
    }
  };

  fetchNotificationsOnReconnect = async filter => {
    await this.store.dispatch('notifications/index', { ...filter, page: 1 });
  };

  revalidateCaches = async () => {
    const { label, inbox, team } = await this.store.dispatch(
      'accounts/getCacheKeys'
    );
    await Promise.all([
      this.store.dispatch('labels/revalidate', { newKey: label }),
      this.store.dispatch('inboxes/revalidate', { newKey: inbox }),
      this.store.dispatch('teams/revalidate', { newKey: team }),
    ]);
  };

  handleRouteSpecificFetch = async () => {
    const currentRoute = this.router.currentRoute.value.name;
    if (isAConversationRoute(currentRoute, true)) {
      await this.fetchConversationsOnReconnect();
      await this.fetchConversationMessagesOnReconnect();
    } else if (isAInboxViewRoute(currentRoute, true)) {
      await this.fetchNotificationsOnReconnect(
        this.store.getters['notifications/getNotificationFilters']
      );
    }
  };

  setConversationLastMessageId = async () => {
    const { conversation_id: conversationId } =
      this.router.currentRoute.value.params;
    if (conversationId) {
      await this.store.dispatch('setConversationLastMessageId', {
        conversationId: Number(conversationId),
      });
    }
  };

  onDisconnect = () => {
    this.disconnectTime = new Date();
    this.setConversationLastMessageId();
  };

  onReconnect = async () => {
    await this.handleRouteSpecificFetch();
    await this.revalidateCaches();
    // Pin events that fired while the socket was down are lost, so the map is rebuilt from the server.
    await this.store.dispatch('conversationPins/fetch');
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);
  };
}

export default ReconnectService;
