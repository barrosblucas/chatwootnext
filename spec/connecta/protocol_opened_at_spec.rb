require_relative '../support/connecta/g0_target_guard'
Connecta::G0TargetGuard.verify!
require 'rails_helper'
require_relative 'support/g0_product_tables'

# Abertura original do protocolo (problema 2): protocol_opened_at é o menor
# activated_at entre as etapas do mesmo (account_id, case_protocol), preservado
# entre transferências. Segue o padrão de setup do protocol_view_spec (tabelas
# de produto via G0ProductTables + Scope::Installer).
Connecta::G0ProductTables.install!
Connecta::Scope::Installer.install!

# rubocop:disable RSpec/MultipleMemoizedHelpers, RSpec/LetSetup
RSpec.describe 'Connecta · abertura original do protocolo', type: :request do
  let!(:account) { create(:account) }
  let!(:inbox) { create(:inbox, account: account) }
  let!(:plain_inbox) { create(:inbox, account: account) }
  let!(:root_unit) { Connecta::Scope::OrgUnit.create!(name: 'Raiz', path: "/raiz-#{SecureRandom.hex(3)}/") }
  let!(:org_a) { Connecta::Scope::OrgUnit.create!(name: 'Setor A', path: "#{root_unit.path}a/", parent: root_unit) }
  let!(:org_b) { Connecta::Scope::OrgUnit.create!(name: 'Setor B', path: "#{root_unit.path}b/", parent: root_unit) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:other_account) { create(:account) }
  let!(:other_inbox) { create(:inbox, account: other_account) }
  let!(:other_org) { Connecta::Scope::OrgUnit.create!(name: 'Outra', path: "/outra-#{SecureRandom.hex(3)}/") }

  before do
    Connecta::Scope::ScopedInbox.create!(inbox_id: inbox.id, enforcement: 'enforce', maintenance: false)
    Connecta::Scope::ScopedInbox.create!(inbox_id: other_inbox.id, enforcement: 'enforce', maintenance: false)
    Connecta::Scope::AclSyncState.create!(last_version: 1, last_heartbeat_at: Time.current)
    create(:inbox_member, inbox: inbox, user: admin)
    Current.account = account
  end

  after { Current.reset }

  def day(year, month, day_number, hour = 12)
    Time.zone.local(year, month, day_number, hour, 0, 0)
  end

  def open_conversation(protocol:, activated_at:, created_at:, **opts)
    account = opts.fetch(:account, account)
    inbox = opts.fetch(:inbox, inbox)
    conversation = create(:conversation, account: account, inbox: inbox, created_at: created_at, updated_at: created_at)
    Connecta::Scope::ConversationScope.create!(
      conversation_id: conversation.id, inbox_id: inbox.id, contact_id: conversation.contact_id,
      org_unit: opts.fetch(:org_unit, org_a), state: opts.fetch(:state, 'active'),
      case_protocol: protocol, case_version: opts.fetch(:version, 1), activated_at: activated_at
    )
    conversation
  end

  it 'recepção sem protocolo devolve nil (sem protocol_opened_at)' do
    conversation = open_conversation(account: account, inbox: inbox, protocol: nil, state: 'reception',
                                     activated_at: nil, created_at: day(2026, 11, 23), org_unit: org_a, version: 0)

    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(conversation)).to be_nil
    expect(Connecta::Scope::ProtocolOpenedAt.for_conversations([conversation])).to eq({})
  end

  it 'protocolo ativado usa activated_at, não conversation.created_at (caso 11d)' do
    conversation = open_conversation(account: account, inbox: inbox, protocol: 'BND000013', state: 'active',
                                     activated_at: day(2026, 12, 3, 17), created_at: day(2026, 11, 23, 13), org_unit: org_a)

    opened_at = Connecta::Scope::ProtocolOpenedAt.for_conversation(conversation)

    expect(opened_at.to_i).to eq(day(2026, 12, 3, 17).to_i)
    expect(opened_at.to_i).not_to eq(conversation.created_at.to_i)
  end

  it 'transferência preserva a abertura original nas duas etapas' do
    stage1 = open_conversation(account: account, inbox: inbox, protocol: 'PROTO-C', state: 'transferred_out',
                               activated_at: day(2026, 12, 1), created_at: day(2026, 11, 23), org_unit: org_a)
    stage2 = open_conversation(account: account, inbox: inbox, protocol: 'proto-c', state: 'active',
                               activated_at: day(2026, 12, 2), created_at: day(2026, 11, 24), org_unit: org_b)

    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(stage1).to_i).to eq(day(2026, 12, 1).to_i)
    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(stage2).to_i).to eq(day(2026, 12, 1).to_i)
  end

  it 'etapa legada com activated_at nil herda a abertura da primeira etapa' do
    stage1 = open_conversation(account: account, inbox: inbox, protocol: 'PROTO-LEG', state: 'transferred_out',
                               activated_at: day(2026, 12, 1), created_at: day(2026, 11, 23), org_unit: org_a)
    legacy = open_conversation(account: account, inbox: inbox, protocol: 'PROTO-LEG', state: 'active',
                               activated_at: nil, created_at: day(2026, 11, 24), org_unit: org_b)

    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(stage1).to_i).to eq(day(2026, 12, 1).to_i)
    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(legacy).to_i).to eq(day(2026, 12, 1).to_i)
  end

  it 'não vaza abertura entre contas com o mesmo protocolo' do
    conv_a = open_conversation(account: account, inbox: inbox, protocol: 'SHARED', state: 'active',
                               activated_at: day(2026, 12, 1), created_at: day(2026, 11, 23), org_unit: org_a)
    conv_b = open_conversation(account: other_account, inbox: other_inbox, protocol: 'shared', state: 'active',
                               activated_at: day(2026, 12, 2), created_at: day(2026, 11, 24), org_unit: other_org)

    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(conv_a).to_i).to eq(day(2026, 12, 1).to_i)
    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(conv_b).to_i).to eq(day(2026, 12, 2).to_i)
  end

  it 'inbox fora do escopo devolve nil mesmo com protocolo ativado' do
    conversation = open_conversation(account: account, inbox: plain_inbox, protocol: 'BND-X', state: 'active',
                                     activated_at: day(2026, 12, 1), created_at: day(2026, 11, 23), org_unit: org_a)

    expect(Connecta::Scope::ProtocolOpenedAt.for_conversation(conversation)).to be_nil
  end

  it 'ConversationMetadata inclui protocol_opened_at ativado e nil na recepção' do
    active = open_conversation(account: account, inbox: inbox, protocol: 'BND-M', state: 'active',
                               activated_at: day(2026, 12, 3, 17), created_at: day(2026, 11, 23), org_unit: org_a)
    reception = open_conversation(account: account, inbox: inbox, protocol: nil, state: 'reception',
                                  activated_at: nil, created_at: day(2026, 11, 24), org_unit: org_a, version: 0)

    metadata = Connecta::Scope::ConversationMetadata.for_conversations([active, reception])

    expect(metadata[active.id][:protocol_opened_at]).to eq(day(2026, 12, 3, 17).to_i)
    expect(metadata[reception.id][:protocol_opened_at]).to be_nil
  end

  it 'push_data inclui protocol_opened_at no protocolo e omite na recepção; contato nunca recebe' do
    active = open_conversation(account: account, inbox: inbox, protocol: 'BND-P', state: 'active',
                               activated_at: day(2026, 12, 3, 17), created_at: day(2026, 11, 23), org_unit: org_a)
    reception = open_conversation(account: account, inbox: inbox, protocol: nil, state: 'reception',
                                  activated_at: nil, created_at: day(2026, 11, 24), org_unit: org_a, version: 0)

    expect(Conversations::EventDataPresenter.new(active).push_data[:protocol_opened_at]).to eq(day(2026, 12, 3, 17).to_i)
    expect(Conversations::EventDataPresenter.new(reception).push_data).not_to have_key(:protocol_opened_at)
    expect(Conversations::EventDataPresenter.new(active).contact_push_data).not_to have_key(:protocol_opened_at)
    expect(Conversations::EventDataPresenter::CONTACT_PUSH_KEYS).not_to include(:protocol_opened_at)
  end

  it 'activate! grava activated_at no destino quando a coluna existe' do
    origin = open_conversation(account: account, inbox: inbox, protocol: 'BND-T', state: 'transferred_out',
                               activated_at: day(2026, 12, 1), created_at: day(2026, 11, 23), org_unit: org_a)
    origin_scope = Connecta::Scope::ConversationScope.find_by!(conversation_id: origin.id)
    destination = create(:conversation, account: account, inbox: inbox, contact: origin.contact,
                                        created_at: day(2026, 11, 24), updated_at: day(2026, 11, 24))
    destination_scope = Connecta::Scope::ConversationScope.create!(
      conversation_id: destination.id, inbox_id: inbox.id, contact_id: destination.contact_id,
      org_unit: org_b, state: 'pending_activation', case_protocol: 'BND-T', case_version: 0
    )
    Connecta::Transfer::TransferRecord.create!(
      source_conversation_id: origin.id, destination_conversation_id: destination.id,
      destination_org_unit_id: org_b.id, state: 'committed_local', target_case_version: 2
    )

    transaction = Connecta::Transfer::LocalTransaction.new(scope: origin_scope, destination_org_unit: org_b)
    expect { transaction.activate!(case_version: 2) }.not_to raise_error

    expect(destination_scope.reload.state).to eq('active')
    expect(destination_scope.reload.activated_at).to be_within(1.minute).of(Time.current)
  end

  it 'ordena created_at e priority pela abertura do protocolo (COALESCE)' do
    early_created = open_conversation(account: account, inbox: inbox, protocol: 'BND-S1', state: 'active',
                                      activated_at: day(2026, 12, 3, 17), created_at: day(2026, 11, 23, 13), org_unit: org_a)
    late_created = open_conversation(account: account, inbox: inbox, protocol: 'BND-S2', state: 'active',
                                     activated_at: day(2026, 11, 26, 9), created_at: day(2026, 11, 25, 10), org_unit: org_a)

    asc = ConversationFinder.new(admin, { sort_by: 'created_at_asc' }).perform[:conversations].map(&:id)
    expect(asc).to eq([late_created.id, early_created.id])

    desc = ConversationFinder.new(admin, { sort_by: 'created_at_desc' }).perform[:conversations].map(&:id)
    expect(desc).to eq([early_created.id, late_created.id])

    priority = ConversationFinder.new(admin, { sort_by: 'priority_desc_created_at_asc' }).perform[:conversations].map(&:id)
    expect(priority).to eq([late_created.id, early_created.id])
  end
end
# rubocop:enable RSpec/MultipleMemoizedHelpers, RSpec/LetSetup
