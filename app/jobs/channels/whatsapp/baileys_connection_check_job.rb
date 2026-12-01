class Channels::Whatsapp::BaileysConnectionCheckJob < ApplicationJob
  queue_as :low

  def perform(whatsapp_channel)
    health = fetch_connection_health(whatsapp_channel)
    setup_channel_provider_unless_present(whatsapp_channel, health)
    reconcile_connection(whatsapp_channel, health)
    check_send_health(whatsapp_channel, health)
    refresh_reachout_time_lock(whatsapp_channel)
    refresh_new_chat_cap(whatsapp_channel)
  end

  private

  # Single presence probe for this cycle. POST /connections reuses a live socket but
  # force-acquires a new lease epoch and flaps presence, so it runs ONLY when the
  # provider does not know the phone (present == false). When the provider knows the
  # phone — socket up or down — there is nothing to recreate; a down socket is reported
  # by check_send_health below and recovered by the provider itself.
  def fetch_connection_health(whatsapp_channel)
    whatsapp_channel.provider_service.fetch_send_health
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP][BAILEYS] connection health probe failed for ##{whatsapp_channel.id}: #{e.message}")
    nil
  end

  def setup_channel_provider_unless_present(whatsapp_channel, health)
    if health.nil?
      Rails.logger.warn("[WHATSAPP][BAILEYS] skipping setup for ##{whatsapp_channel.id}: health unknown")
      return
    end
    return if health[:present]

    whatsapp_channel.setup_channel_provider
  end

  # Connection webhooks replace the hash, removing this marker; unrelated cap/lock
  # refreshes can change updated_at, so it cannot measure the connection's age.
  def reconcile_connection(whatsapp_channel, health)
    return unless health&.slice(:present, :connected) == { present: true, connected: true }

    whatsapp_channel.with_lock do
      connection = whatsapp_channel.provider_connection.to_h
      next unless reconcile_candidate?(connection)

      observed_at = Time.zone.parse(connection['reconcile_observed_at'].to_s)
      next open_reconciled_connection(whatsapp_channel, connection) if observed_at && observed_at < 10.minutes.ago
      next if observed_at

      whatsapp_channel.update_provider_connection!(connection.merge('reconcile_observed_at' => Time.current.iso8601))
    end
  end

  def reconcile_candidate?(connection)
    connection['connection'] == 'reconnecting' && connection['qr_data_url'].blank?
  end

  def open_reconciled_connection(whatsapp_channel, connection)
    whatsapp_channel.update_provider_connection!(
      connection.except('reconcile_observed_at').merge('connection' => 'open', 'qr_data_url' => nil, 'error' => nil, 'send_stall' => nil)
    )
    Rails.logger.info("[WHATSAPP][BAILEYS] reconciled stale connection for ##{whatsapp_channel.id}")
  end

  # A setup POST does NOT prove this connection can send: for an
  # already-registered connection it only sends a presence update, which does not go
  # through the provider's keystore and therefore succeeds against a wedged socket. This
  # is the part of the check that can actually tell.
  #
  # Reports rather than acts: the provider recovers a stall on its own, and a second
  # actor racing it would only recreate sockets the provider had already replaced.
  # 'unknown' is not a problem — it means no send has been observed on that connection.
  # Takes the snapshot fetched once in perform so this cycle issues a single GET.
  def check_send_health(whatsapp_channel, health)
    return if health.nil? || health[:send_state] != 'stalled'

    Rails.logger.error(
      "[WHATSAPP][BAILEYS] send stall on ##{whatsapp_channel.id}: " \
      "consecutive_timeouts=#{health[:consecutive_send_timeouts]} " \
      "last_send_completed_ago_ms=#{health[:last_send_completed_ago_ms] || 'never'} " \
      "last_outgoing_ack_ago_ms=#{health[:last_outgoing_ack_ago_ms] || 'never'}"
    )
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP][BAILEYS] send health check failed for ##{whatsapp_channel.id}: #{e.message}")
  end

  # Best-effort: a failed time-lock fetch must not abort the rest of the connection check.
  # nil means "unknown" (404/error) — skip so we never clear a banner
  # that a webhook push legitimately set; the banner then falls back to push-driven state.
  def refresh_reachout_time_lock(whatsapp_channel)
    lock = whatsapp_channel.provider_service.fetch_reachout_timelock
    whatsapp_channel.update_reachout_time_lock!(lock) unless lock.nil?
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP][BAILEYS] reachout timelock refresh failed for ##{whatsapp_channel.id}: #{e.message}")
  end

  # Same best-effort contract as refresh_reachout_time_lock: nil (404/error) leaves the last known
  # cap untouched so a transient blip doesn't clear a legitimately-set banner.
  def refresh_new_chat_cap(whatsapp_channel)
    cap = whatsapp_channel.provider_service.fetch_new_chat_cap
    whatsapp_channel.update_new_chat_cap!(cap) unless cap.nil?
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP][BAILEYS] new-chat cap refresh failed for ##{whatsapp_channel.id}: #{e.message}")
  end
end
