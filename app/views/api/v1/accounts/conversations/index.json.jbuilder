json.data do
  json.meta do
    json.mine_count @conversations_count[:mine_count]
    json.assigned_count @conversations_count[:assigned_count]
    json.unassigned_count @conversations_count[:unassigned_count]
    json.all_count @conversations_count[:all_count]
    json.bot_classification_unavailable @bot_classification_unavailable unless @bot_classification_unavailable.nil?
  end
  json.payload do
    protocol_opened_at_map = Connecta::Scope::ProtocolOpenedAt.for_conversations(@conversations)
    json.array! @conversations do |conversation|
      json.partial! 'api/v1/conversations/partials/conversation', formats: [:json], conversation: conversation,
                                                                  protocol_opened_at_map: protocol_opened_at_map
    end
  end
end
