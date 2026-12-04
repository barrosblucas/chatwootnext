import {
  findPendingMessageIndex,
  applyPageFilters,
  filterByInbox,
  filterByTeam,
  filterByLabel,
  filterByUnattended,
  effectiveCreatedAt,
  sortComparator,
} from '../../conversations/helpers';

const conversationList = [
  {
    id: 1,
    inbox_id: 2,
    status: 'open',
    meta: {},
    labels: ['sales', 'dev'],
  },
  {
    id: 2,
    inbox_id: 2,
    status: 'open',
    meta: {},
    labels: ['dev'],
  },
  {
    id: 11,
    inbox_id: 3,
    status: 'resolved',
    meta: { team: { id: 5 } },
    labels: [],
  },
  {
    id: 22,
    inbox_id: 4,
    status: 'pending',
    meta: { team: { id: 5 } },
    labels: ['sales'],
  },
];

describe('#findPendingMessageIndex', () => {
  it('returns the correct index of pending message with id', () => {
    const chat = {
      messages: [{ id: 1, status: 'progress' }],
    };
    const message = { echo_id: 1 };
    expect(findPendingMessageIndex(chat, message)).toEqual(0);
  });

  it('returns -1 if pending message with id is not present', () => {
    const chat = {
      messages: [{ id: 1, status: 'progress' }],
    };
    const message = { echo_id: 2 };
    expect(findPendingMessageIndex(chat, message)).toEqual(-1);
  });
});

describe('#applyPageFilters', () => {
  describe('#filter-team', () => {
    it('returns true if conversation has team and team filter is active', () => {
      const filters = {
        status: 'resolved',
        teamId: 5,
      };
      expect(applyPageFilters(conversationList[2], filters)).toEqual(true);
    });
    it('returns true if conversation has no team and team filter is active', () => {
      const filters = {
        status: 'open',
        teamId: 5,
      };
      expect(applyPageFilters(conversationList[0], filters)).toEqual(false);
    });
  });

  describe('#filter-inbox', () => {
    it('returns true if conversation has inbox and inbox filter is active', () => {
      const filters = {
        status: 'pending',
        inboxId: 4,
      };
      expect(applyPageFilters(conversationList[3], filters)).toEqual(true);
    });
    it('returns true if conversation has no inbox and inbox filter is active', () => {
      const filters = {
        status: 'open',
        inboxId: 5,
      };
      expect(applyPageFilters(conversationList[0], filters)).toEqual(false);
    });
  });

  describe('#filter-labels', () => {
    it('returns true if conversation has labels and labels filter is active', () => {
      const filters = {
        status: 'open',
        labels: ['dev'],
      };
      expect(applyPageFilters(conversationList[0], filters)).toEqual(true);
    });
    it('returns true if conversation has no inbox and inbox filter is active', () => {
      const filters = {
        status: 'open',
        labels: ['dev'],
      };
      expect(applyPageFilters(conversationList[2], filters)).toEqual(false);
    });
  });

  describe('#filter-group-type', () => {
    const individual = { ...conversationList[0], group_type: 'individual' };
    const group = { ...conversationList[0], group_type: 'group' };

    it('keeps only the type the filter names', () => {
      const filters = { status: 'open', groupType: 'group' };
      expect(applyPageFilters(group, filters)).toEqual(true);
      expect(applyPageFilters(individual, filters)).toEqual(false);
    });

    it('keeps both when the filter is unset or set to all, like the server does', () => {
      expect(applyPageFilters(individual, { status: 'open' })).toEqual(true);
      expect(
        applyPageFilters(individual, { status: 'open', groupType: 'all' })
      ).toEqual(true);
      expect(
        applyPageFilters(group, { status: 'open', groupType: 'all' })
      ).toEqual(true);
    });
  });

  describe('#filter-status', () => {
    it('returns true if conversation has status and status filter is active', () => {
      const filters = {
        status: 'open',
      };
      expect(applyPageFilters(conversationList[1], filters)).toEqual(true);
    });
    it('returns true if conversation has status and status filter is all', () => {
      const filters = {
        status: 'all',
      };
      expect(applyPageFilters(conversationList[1], filters)).toEqual(true);
    });
  });
});

describe('#filterByInbox', () => {
  it('returns true if conversation has inbox filter active', () => {
    const inboxId = '1';
    const chatInboxId = 1;
    expect(filterByInbox(true, inboxId, chatInboxId)).toEqual(true);
  });
  it('returns false if inbox filter is not active', () => {
    const inboxId = '1';
    const chatInboxId = 13;
    expect(filterByInbox(true, inboxId, chatInboxId)).toEqual(false);
  });
});

describe('#filterByTeam', () => {
  it('returns true if conversation has team and team filter is active', () => {
    const [teamId, chatTeamId] = ['1', 1];
    expect(filterByTeam(true, teamId, chatTeamId)).toEqual(true);
  });
  it('returns false if team filter is not active', () => {
    const [teamId, chatTeamId] = ['1', 12];
    expect(filterByTeam(true, teamId, chatTeamId)).toEqual(false);
  });
});

describe('#filterByLabel', () => {
  it('returns true if conversation has labels and labels filter is active', () => {
    const labels = ['dev', 'cs'];
    const chatLabels = ['dev', 'cs', 'sales'];
    expect(filterByLabel(true, labels, chatLabels)).toEqual(true);
  });
  it('returns false if conversation has not all labels', () => {
    const labels = ['dev', 'cs', 'sales'];
    const chatLabels = ['cs', 'sales'];
    expect(filterByLabel(true, labels, chatLabels)).toEqual(false);
  });
});

describe('#filterByUnattended', () => {
  it('returns true if conversation type is unattended and has no first reply', () => {
    expect(filterByUnattended(true, 'unattended', undefined)).toEqual(true);
  });
  it('returns false if conversation type is not unattended and has no first reply', () => {
    expect(filterByUnattended(false, 'mentions', undefined)).toEqual(false);
  });
  it('returns true if conversation type is unattended and has first reply', () => {
    expect(filterByUnattended(true, 'mentions', 123)).toEqual(true);
  });
});

describe('#effectiveCreatedAt', () => {
  it('returns protocol_opened_at when present', () => {
    expect(
      effectiveCreatedAt({ created_at: 100, protocol_opened_at: 300 })
    ).toEqual(300);
  });
  it('falls back to created_at when absent', () => {
    expect(effectiveCreatedAt({ created_at: 100 })).toEqual(100);
  });
});

describe('#sortComparator with protocol_opened_at', () => {
  it('sorts by protocol_opened_at on created_at_asc', () => {
    const olderCreated = { id: 1, created_at: 100, protocol_opened_at: 300 };
    const newerCreated = { id: 2, created_at: 200 };
    expect(
      sortComparator(olderCreated, newerCreated, 'created_at_asc')
    ).toBeGreaterThan(0);
    expect(
      sortComparator(newerCreated, olderCreated, 'created_at_asc')
    ).toBeLessThan(0);
  });

  it('falls back to created_at on created_at_desc when neither has a protocol', () => {
    const older = { id: 1, created_at: 100 };
    const newer = { id: 2, created_at: 200 };
    expect(sortComparator(older, newer, 'created_at_desc')).toBeGreaterThan(
      0
    );
    expect(sortComparator(newer, older, 'created_at_desc')).toBeLessThan(0);
  });

  it('breaks equal-priority ties by protocol_opened_at', () => {
    const earlierProtocol = {
      id: 1,
      priority: 'high',
      created_at: 100,
      protocol_opened_at: 150,
    };
    const laterProtocol = {
      id: 2,
      priority: 'high',
      created_at: 100,
      protocol_opened_at: 250,
    };
    expect(
      sortComparator(
        earlierProtocol,
        laterProtocol,
        'priority_desc_created_at_asc'
      )
    ).toBeLessThan(0);
    expect(
      sortComparator(
        laterProtocol,
        earlierProtocol,
        'priority_desc_created_at_asc'
      )
    ).toBeGreaterThan(0);
  });

  it('falls back to created_at for the waiting_since tie-breaker', () => {
    const olderCreated = { id: 1, created_at: 100, protocol_opened_at: 300 };
    const newerCreated = { id: 2, created_at: 200 };
    expect(
      sortComparator(olderCreated, newerCreated, 'waiting_since_asc')
    ).toBeGreaterThan(0);
    expect(
      sortComparator(newerCreated, olderCreated, 'waiting_since_asc')
    ).toBeLessThan(0);
  });
});
