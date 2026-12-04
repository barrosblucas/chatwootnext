json.payload do
  protocol_opened_at_map = Connecta::Scope::ProtocolOpenedAt.for_conversations(@conversations)
  json.array! @conversations do |conversation|
    json.partial! 'api/v1/conversations/partials/conversation', formats: [:json], conversation: conversation,
                                                                  protocol_opened_at_map: protocol_opened_at_map
  end
end
