import { shallowMount } from '@vue/test-utils';
import ConversationCardExpanded from '../ConversationCardExpanded.vue';

const defaultChat = {
  id: 1,
  labels: [],
  messages: [],
  priority: null,
  unread_count: 0,
  timestamp: 1700000000,
  created_at: 1700000000,
};

const mountComponent = (chat, currentContact = {}, props = {}) =>
  shallowMount(ConversationCardExpanded, {
    props: {
      chat: { ...defaultChat, ...chat },
      currentContact: {
        name: 'Jane Doe',
        thumbnail: '',
        availability_status: 'offline',
        ...currentContact,
      },
      inbox: { id: 1 },
      ...props,
    },
  });

describe('ConversationCardExpanded', () => {
  it('passes chat.protocol_opened_at to TimeAgo when present', () => {
    const protocolOpenedAt = 1700000000;
    const wrapper = mountComponent({
      created_at: protocolOpenedAt - 11 * 24 * 60 * 60,
      protocol_opened_at: protocolOpenedAt,
    });

    const timeAgo = wrapper.findComponent({ name: 'TimeAgo' });
    expect(timeAgo.props('createdAtTimestamp')).toBe(protocolOpenedAt);
    expect(timeAgo.props('isProtocolOpened')).toBe(true);
  });

  it('falls back to connecta.protocol_opened_at when chat has none', () => {
    const wrapper = mountComponent(
      { created_at: 1700000000 },
      {},
      { connecta: { protocol_opened_at: 1700001000 } }
    );

    const timeAgo = wrapper.findComponent({ name: 'TimeAgo' });
    expect(timeAgo.props('createdAtTimestamp')).toBe(1700001000);
    expect(timeAgo.props('isProtocolOpened')).toBe(true);
  });

  it('falls back to chat.created_at without a protocol', () => {
    const wrapper = mountComponent({ created_at: 1700000000 }, {}, {});

    const timeAgo = wrapper.findComponent({ name: 'TimeAgo' });
    expect(timeAgo.props('createdAtTimestamp')).toBe(1700000000);
    expect(timeAgo.props('isProtocolOpened')).toBe(false);
  });
});
