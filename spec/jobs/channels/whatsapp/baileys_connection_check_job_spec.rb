require 'rails_helper'

RSpec.describe Channels::Whatsapp::BaileysConnectionCheckJob do
  let(:channel_whatsapp) { create(:channel_whatsapp, provider: 'baileys', sync_templates: false, validate_provider_config: false) }
  let(:provider_service) { instance_double(Whatsapp::Providers::WhatsappBaileysService) }

  before do
    allow(channel_whatsapp).to receive_messages(setup_channel_provider: true, provider_service: provider_service)
    allow(provider_service).to receive_messages(fetch_reachout_timelock: nil, fetch_new_chat_cap: nil, fetch_send_health: nil)
  end

  it 'enqueues the job' do
    expect { described_class.perform_later(channel_whatsapp) }.to have_enqueued_job(described_class)
      .on_queue('low')
  end

  context 'when called' do
    context 'when reconciling the stored connection' do
      let(:healthy) { { present: true, connected: true, send_state: 'ok' } }
      let(:stale_connection) do
        { 'connection' => 'reconnecting', 'epoch' => 87, 'reconcile_observed_at' => 11.minutes.ago.iso8601,
          'error' => 'old error', 'send_stall' => { 'action' => 'old' } }
      end

      before do
        channel_whatsapp.update!(provider_connection: stale_connection)
        allow(provider_service).to receive(:fetch_send_health).and_return(healthy)
      end

      it 'opens a stale connection, preserves its epoch and broadcasts' do
        inbox = create(:inbox, channel: channel_whatsapp, account: channel_whatsapp.account)
        dispatcher = Rails.configuration.dispatcher.sync_dispatcher
        expect(dispatcher).to receive(:dispatch).with(
          Events::Types::INBOX_PROVIDER_CONNECTION_UPDATED, anything,
          inbox: inbox, provider_connection: hash_including('connection' => 'open', 'epoch' => 87)
        )

        described_class.perform_now(channel_whatsapp)

        expect(channel_whatsapp.reload.provider_connection).to include(
          'connection' => 'open', 'epoch' => 87, 'qr_data_url' => nil, 'error' => nil, 'send_stall' => nil
        )
        expect(channel_whatsapp).not_to have_received(:setup_channel_provider)
      end

      it 'leaves a connecting channel with a QR untouched' do
        connection = stale_connection.merge('connection' => 'connecting', 'qr_data_url' => 'data:image/png;base64,example')
        channel_whatsapp.update!(provider_connection: connection)
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp.reload.provider_connection).to eq(connection)
      end

      it 'leaves a reconnecting channel with a QR untouched' do
        connection = stale_connection.merge('qr_data_url' => 'data:image/png;base64,example')
        channel_whatsapp.update!(provider_connection: connection)
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp.reload.provider_connection).to eq(connection)
      end

      it 'leaves a disconnected provider untouched' do
        allow(provider_service).to receive(:fetch_send_health).and_return({ present: true, connected: false })
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp.reload.provider_connection).to eq(stale_connection)
        expect(channel_whatsapp).not_to have_received(:setup_channel_provider)
      end

      it 'POSTs setup for a reconnecting channel only when the provider reports it absent' do
        allow(provider_service).to receive(:fetch_send_health).and_return({ present: false, connected: false })
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp).to have_received(:setup_channel_provider)
        expect(channel_whatsapp.reload.provider_connection).to eq(stale_connection)
      end

      it 'leaves unknown health untouched' do
        allow(provider_service).to receive(:fetch_send_health).and_return(nil)
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp.reload.provider_connection).to eq(stale_connection)
      end

      it 'waits at least ten minutes from the first healthy observation' do
        channel_whatsapp.update!(provider_connection: stale_connection.except('reconcile_observed_at'))
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp.reload.provider_connection).to include('connection' => 'reconnecting')
        travel 9.minutes do
          described_class.perform_now(channel_whatsapp)
          expect(channel_whatsapp.reload.provider_connection).to include('connection' => 'reconnecting')
        end
        travel 11.minutes do
          described_class.perform_now(channel_whatsapp)
          expect(channel_whatsapp.reload.provider_connection).to include('connection' => 'open', 'epoch' => 87)
        end
      end

      it 'leaves an open healthy channel quiet' do
        connection = { 'connection' => 'open', 'epoch' => 87 }
        channel_whatsapp.update!(provider_connection: connection)
        allow(Rails.logger).to receive(:info)
        expect(channel_whatsapp).not_to receive(:update_provider_connection!)
        described_class.perform_now(channel_whatsapp)
        expect(channel_whatsapp.reload.provider_connection).to eq(connection)
        expect(Rails.logger).not_to have_received(:info).with(/reconciled stale connection/)
      end
    end

    # POST /connections reuses a live socket but force-acquires a new lease epoch and
    # flaps presence: it must run only when the provider does not know the phone.
    it 'does not POST setup when the provider knows the phone and the socket is connected' do
      allow(provider_service).to receive(:fetch_send_health)
        .and_return({ present: true, connected: true, send_state: 'ok' })

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).not_to have_received(:setup_channel_provider)
    end

    it 'does not POST setup when the provider knows the phone but the socket is down' do
      allow(provider_service).to receive(:fetch_send_health)
        .and_return({ present: true, connected: false, send_state: 'unknown' })

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).not_to have_received(:setup_channel_provider)
    end

    it 'POSTs setup only when the provider reports the phone as unknown (404)' do
      allow(provider_service).to receive(:fetch_send_health).and_return({ present: false, connected: false })

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).to have_received(:setup_channel_provider)
    end

    it 'never POSTs setup when health is unknown, and warns' do
      allow(Rails.logger).to receive(:warn)

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).not_to have_received(:setup_channel_provider)
      expect(Rails.logger).to have_received(:warn).with(/skipping setup for ##{channel_whatsapp.id}: health unknown/)
    end

    it 'persists the fetched reach-out time-lock' do
      lock = { is_active: true, time_enforcement_ends: '2026-06-19T21:52:39.000Z' }
      allow(provider_service).to receive(:fetch_reachout_timelock).and_return(lock)
      allow(channel_whatsapp).to receive(:update_reachout_time_lock!)

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).to have_received(:update_reachout_time_lock!).with(lock)
    end

    it 'persists the fetched new-chat cap' do
      cap = { capping_status: 'CAPPED', total_quota: 100, used_quota: 100 }
      allow(provider_service).to receive(:fetch_new_chat_cap).and_return(cap)
      allow(channel_whatsapp).to receive(:update_new_chat_cap!)

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).to have_received(:update_new_chat_cap!).with(cap)
    end

    it 'skips persistence when a fetch returns nil (unknown / 404)' do
      allow(channel_whatsapp).to receive(:update_reachout_time_lock!)
      allow(channel_whatsapp).to receive(:update_new_chat_cap!)

      described_class.perform_now(channel_whatsapp)

      expect(channel_whatsapp).not_to have_received(:update_reachout_time_lock!)
      expect(channel_whatsapp).not_to have_received(:update_new_chat_cap!)
    end

    it 'does not let a cap fetch error abort the connection check' do
      allow(provider_service).to receive(:fetch_send_health).and_return({ present: false, connected: false })
      allow(provider_service).to receive(:fetch_new_chat_cap).and_raise(StandardError, 'boom')

      expect { described_class.perform_now(channel_whatsapp) }.not_to raise_error
      expect(channel_whatsapp).to have_received(:setup_channel_provider)
    end

    # setup_channel_provider only sends a presence update on an already-registered
    # connection, which does not touch the provider's keystore — so it passes against a
    # socket whose sends are wedged. This is the part of the check that can tell.
    it 'reports a connection whose sends are stalled' do
      allow(provider_service).to receive(:fetch_send_health).and_return(
        { present: true, connected: true, send_state: 'stalled', consecutive_send_timeouts: 3, last_outgoing_ack_ago_ms: 219_000 }
      )
      allow(Rails.logger).to receive(:error)

      described_class.perform_now(channel_whatsapp)

      expect(Rails.logger).to have_received(:error).with(/send stall on ##{channel_whatsapp.id}/)
    end

    it 'stays quiet for a healthy connection' do
      allow(provider_service).to receive(:fetch_send_health).and_return({ present: true, connected: true, send_state: 'ok' })
      allow(Rails.logger).to receive(:error)

      described_class.perform_now(channel_whatsapp)

      expect(Rails.logger).not_to have_received(:error)
    end

    # 'unknown' means no send has been observed on that connection, which is not a problem.
    it 'stays quiet when the send state is unknown' do
      allow(provider_service).to receive(:fetch_send_health).and_return({ present: true, connected: true, send_state: 'unknown' })
      allow(Rails.logger).to receive(:error)

      described_class.perform_now(channel_whatsapp)

      expect(Rails.logger).not_to have_received(:error)
    end

    it 'does not let a health probe error abort the connection check' do
      allow(provider_service).to receive(:fetch_send_health).and_raise(StandardError, 'boom')
      allow(Rails.logger).to receive(:warn)

      expect { described_class.perform_now(channel_whatsapp) }.not_to raise_error
      expect(channel_whatsapp).not_to have_received(:setup_channel_provider)
      expect(Rails.logger).to have_received(:warn).with(/connection health probe failed for ##{channel_whatsapp.id}/)
    end
  end
end
