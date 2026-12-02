import { flushPromises, mount } from '@vue/test-utils';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import ConnectaConversationStatus from '../ConnectaConversationStatus.vue';

const { showScope, showBotOptout, conversationsById } = vi.hoisted(() => ({
  showScope: vi.fn(),
  showBotOptout: vi.fn(),
  conversationsById: { current: null },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('dashboard/composables/store', async () => {
  const { computed, ref } = await vi.importActual('vue');
  const state = ref({});
  conversationsById.current = state;
  return {
    useMapGetter: () => computed(() => id => state.value[id]),
  };
});

vi.mock('dashboard/api/connecta', () => ({
  default: { showScope, showBotOptout },
}));

const deferred = () => {
  let resolve;
  const promise = new Promise(res => {
    resolve = res;
  });
  return { promise, resolve };
};

describe('ConnectaConversationStatus', () => {
  let wrapper;

  const mountBanner = (props = {}) => {
    wrapper = mount(ConnectaConversationStatus, {
      props: { conversationId: 1, ...props },
      global: { stubs: { ConnectaProtocolDrawer: true } },
    });
    return wrapper;
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.chatwootConfig = { connectaHumanNumberEnabled: 'true' };
    conversationsById.current.value = {};
    showBotOptout.mockResolvedValue({ data: { disabled: false } });
  });

  afterEach(() => {
    wrapper?.unmount();
    wrapper = null;
  });

  it('refetches open conversation without protocol on update and renders protocol', async () => {
    showScope
      .mockResolvedValueOnce({
        data: { state: 'reception', case_protocol: null },
      })
      .mockResolvedValueOnce({
        data: { state: 'active', case_protocol: 'PROT-100' },
      });

    mountBanner({ conversationId: 1 });
    await flushPromises();

    expect(showScope).toHaveBeenCalledTimes(1);
    expect(wrapper.text()).not.toContain('PROT-100');

    emitter.emit(BUS_EVENTS.CONVERSATION_UPDATED, { id: 1 });
    await flushPromises();

    expect(showScope).toHaveBeenCalledTimes(2);
    expect(wrapper.text()).toContain('PROT-100');

    // Once active with a protocol, unrelated updates do not trigger refetch.
    emitter.emit(BUS_EVENTS.CONVERSATION_UPDATED, { id: 1 });
    await flushPromises();

    expect(showScope).toHaveBeenCalledTimes(2);
  });

  it('refetches open conversation when assignee changes even if protocol is known', async () => {
    showScope
      .mockResolvedValueOnce({
        data: { state: 'active', case_protocol: 'PROT-100' },
      })
      .mockResolvedValueOnce({
        data: { state: 'active', case_protocol: 'PROT-100' },
      });

    mountBanner({ conversationId: 1 });
    await flushPromises();
    expect(showScope).toHaveBeenCalledTimes(1);

    conversationsById.current.value = {
      1: {
        id: 1,
        meta: { assignee: { id: 9 }, assignee_type: 'User' },
      },
    };
    emitter.emit(BUS_EVENTS.CONVERSATION_UPDATED, { id: 1 });
    await flushPromises();

    expect(showScope).toHaveBeenCalledTimes(2);
  });

  it('does not refetch the banner when a different conversation is updated', async () => {
    showScope.mockResolvedValue({
      data: { state: 'reception', case_protocol: null },
    });

    mountBanner({ conversationId: 1 });
    await flushPromises();
    expect(showScope).toHaveBeenCalledTimes(1);

    emitter.emit(BUS_EVENTS.CONVERSATION_UPDATED, { id: 2 });
    await flushPromises();

    expect(showScope).toHaveBeenCalledTimes(1);
  });

  it('ignores stale scope response after switching conversations', async () => {
    const first = deferred();
    const second = deferred();
    showScope
      .mockReturnValueOnce(first.promise)
      .mockReturnValueOnce(second.promise);

    mountBanner({ conversationId: 1 });
    await wrapper.setProps({ conversationId: 2 });

    second.resolve({
      data: { state: 'active', case_protocol: 'PROT-2' },
    });
    await flushPromises();
    expect(wrapper.text()).toContain('PROT-2');

    first.resolve({
      data: { state: 'active', case_protocol: 'PROT-1' },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('PROT-2');
    expect(wrapper.text()).not.toContain('PROT-1');
  });
});
