import { mount } from '@vue/test-utils';
import TimeAgo from '../TimeAgo.vue';

const NOW_SECONDS = Math.floor(Date.now() / 1000);
const RECENT_TIMESTAMP = NOW_SECONDS - 60;
const OLD_TIMESTAMP = NOW_SECONDS - 40 * 24 * 60 * 60;

const mountTimeAgo = (props = {}) =>
  mount(TimeAgo, {
    props: {
      lastActivityTimestamp: RECENT_TIMESTAMP,
      createdAtTimestamp: RECENT_TIMESTAMP,
      ...props,
    },
    global: {
      mocks: {
        $t: key => key,
      },
    },
  });

describe('TimeAgo', () => {
  it('uses the CREATED tooltip key by default', () => {
    const wrapper = mountTimeAgo();

    expect(wrapper.vm.createdAt).toContain(
      'CHAT_LIST.CHAT_TIME_STAMP.CREATED.LATEST'
    );
    expect(wrapper.vm.createdAt).not.toContain('PROTOCOL_OPENED');
  });

  it('uses the PROTOCOL_OPENED tooltip key when isProtocolOpened is true', () => {
    const wrapper = mountTimeAgo({ isProtocolOpened: true });

    expect(wrapper.vm.createdAt).toContain(
      'CHAT_LIST.CHAT_TIME_STAMP.PROTOCOL_OPENED.LATEST'
    );
    expect(wrapper.vm.createdAt).not.toContain('TIME_STAMP.CREATED');
  });

  it('uses the PROTOCOL_OPENED OLDEST key for old protocol timestamps', () => {
    const wrapper = mountTimeAgo({
      createdAtTimestamp: OLD_TIMESTAMP,
      isProtocolOpened: true,
    });

    expect(wrapper.vm.createdAt).toContain(
      'CHAT_LIST.CHAT_TIME_STAMP.PROTOCOL_OPENED.OLDEST'
    );
  });

  it('keeps the CREATED OLDEST key for old timestamps without a protocol', () => {
    const wrapper = mountTimeAgo({ createdAtTimestamp: OLD_TIMESTAMP });

    expect(wrapper.vm.createdAt).toContain(
      'CHAT_LIST.CHAT_TIME_STAMP.CREATED.OLDEST'
    );
    expect(wrapper.vm.createdAt).not.toContain('PROTOCOL_OPENED');
  });
});
