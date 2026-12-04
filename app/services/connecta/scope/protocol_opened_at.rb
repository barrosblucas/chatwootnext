# Abertura original do protocolo: o menor activated_at entre todas as etapas
# do mesmo (account_id, case_protocol), preservado entre transferências.
# Só leitura, em lote (duas consultas no máximo); sem as tabelas Connecta ou
# sem a coluna activated_at devolve vazio/nil para OSS e G0 ficarem intactos.
class Connecta::Scope::ProtocolOpenedAt
  class << self
    def scope_table_ready?
      Connecta::Scope::ConversationScope.table_exists? &&
        Connecta::Scope::ScopedInbox.table_exists? &&
        Connecta::Scope::ConversationScope.column_names.include?('activated_at')
    rescue ActiveRecord::NoDatabaseError, ActiveRecord::StatementInvalid
      false
    end

    def for_conversations(conversations)
      records = Array(conversations).compact
      return {} if records.empty? || !scope_table_ready?

      resolve(scope_pairs(account_by_id(records)))
    end

    def for_scopes(scopes, account_by_conversation_id:)
      return {} unless scope_table_ready?

      pairs = Array(scopes).compact.each_with_object([]) do |scope, result|
        account_id = account_by_conversation_id[scope.conversation_id]
        next if account_id.nil? || scope.case_protocol.blank?

        result << pair(scope.conversation_id, account_id, scope.case_protocol)
      end
      resolve(pairs)
    end

    def for_conversation(conversation)
      return nil if conversation.nil?

      for_conversations([conversation])[conversation.id]
    end

    def apply_sort(relation, sort_by, sort_order)
      direction = sort_direction(sort_order)
      if sort_by == 'sort_on_created_at'
        relation.order(Arel.sql("#{sort_expression} #{direction}"))
      elsif sort_by == 'sort_on_priority_created_at'
        relation.order(Arel.sql("priority #{direction} NULLS LAST, #{sort_expression} ASC"))
      else
        raise ArgumentError, "invalid sort column: #{sort_by}"
      end
    end

    def earliest_by_account_protocol(account_ids, protocols)
      scope_table = Connecta::Scope::ConversationScope.quoted_table_name
      rows = Connecta::Scope::ConversationScope
             .joins("INNER JOIN conversations ON conversations.id = #{scope_table}.conversation_id")
             .where(conversations: { account_id: account_ids, inbox_id: scoped_inboxes })
             .where("LOWER(#{scope_table}.case_protocol) IN (?)", protocols)
             .where.not(activated_at: nil)
             .group('conversations.account_id', Arel.sql("LOWER(#{scope_table}.case_protocol)"))
             .pluck('conversations.account_id', Arel.sql("LOWER(#{scope_table}.case_protocol)"), Arel.sql("MIN(#{scope_table}.activated_at)"))
      rows.each_with_object({}) { |(account_id, protocol, opened_at), result| result[[account_id, protocol]] = opened_at }
    end

    private

    def account_by_id(records)
      records.each_with_object({}) { |record, result| result[record.id] = record.account_id if record.id }
    end

    def pair(conversation_id, account_id, protocol)
      { conversation_id: conversation_id, account_id: account_id, protocol: protocol.to_s.downcase }
    end

    def scope_pairs(account_by_id)
      return [] if account_by_id.empty?

      rows = Connecta::Scope::ConversationScope
             .where(conversation_id: account_by_id.keys, inbox_id: scoped_inboxes)
             .where.not(case_protocol: [nil, ''])
             .pluck(:conversation_id, :case_protocol)
      rows.each_with_object([]) do |(conversation_id, protocol), result|
        account_id = account_by_id[conversation_id]
        result << pair(conversation_id, account_id, protocol) unless account_id.nil?
      end
    end

    def resolve(pairs)
      pairs = pairs.reject { |entry| entry[:account_id].nil? || entry[:protocol].blank? }
      return {} if pairs.empty?

      earliest = earliest_by_account_protocol(pairs.map { |entry| entry[:account_id] }.uniq,
                                              pairs.map { |entry| entry[:protocol] }.uniq)
      pairs.each_with_object({}) do |entry, result|
        opened_at = earliest[[entry[:account_id], entry[:protocol]]]
        result[entry[:conversation_id]] = opened_at if opened_at
      end
    end

    def scoped_inboxes
      Connecta::Scope::ScopedInbox.select(:inbox_id)
    end

    def sort_direction(sort_order)
      direction = sort_order.to_s.upcase
      raise ArgumentError, "invalid sort direction: #{sort_order}" unless %w[ASC DESC].include?(direction)

      direction
    end

    def sort_expression
      scope_table = Connecta::Scope::ConversationScope.quoted_table_name
      inbox_table = Connecta::Scope::ScopedInbox.quoted_table_name
      "COALESCE((SELECT MIN(po.activated_at) FROM #{scope_table} cs " \
        "INNER JOIN #{scope_table} po ON LOWER(po.case_protocol) = LOWER(cs.case_protocol) " \
        'AND po.activated_at IS NOT NULL ' \
        'INNER JOIN conversations po_conv ON po_conv.id = po.conversation_id ' \
        'AND po_conv.account_id = conversations.account_id ' \
        "WHERE cs.conversation_id = conversations.id AND cs.inbox_id IN (SELECT inbox_id FROM #{inbox_table}) " \
        "AND po_conv.inbox_id IN (SELECT inbox_id FROM #{inbox_table}) " \
        "AND cs.case_protocol IS NOT NULL AND cs.case_protocol <> ''), conversations.created_at)"
    end
  end
end
