json.payload do
  json.conversations do
    protocol_opened_at_map = Connecta::Scope::ProtocolOpenedAt.for_conversations(@result[:conversations])
    json.array! @result[:conversations] do |conversation|
      json.id conversation.display_id
      json.account_id conversation.account_id
      json.created_at conversation.created_at.to_i
      opened_at = protocol_opened_at_map[conversation.id]
      json.protocol_opened_at opened_at.to_i if opened_at.present?
      json.message do
        first_message = conversation.messages.first
        json.partial! 'message', formats: [:json], message: first_message if first_message.present?
      end
      json.contact do
        json.partial! 'contact', formats: [:json], contact: conversation.contact if conversation.try(:contact).present?
      end
      json.inbox do
        json.partial! 'inbox', formats: [:json], inbox: conversation.inbox if conversation.try(:inbox).present?
      end
      json.agent do
        json.partial! 'agent', formats: [:json], agent: conversation.assignee if conversation.try(:assignee).present?
      end

      json.additional_attributes conversation.additional_attributes
    end
  end
end
