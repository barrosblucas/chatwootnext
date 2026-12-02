# Changelog — 2026-12-02

## Intenção da feature
- Intenção: atualizar ao vivo o banner de protocolo (`ConnectaConversationStatus`) da conversa aberta e o rótulo em cache na lista (`connectaMetadata`) após atribuição ou `conversation.updated`, sem exigir F5.
- Regras de negócio afetadas: atualização de escopo/protocolo da conversa aberta no frontend; invalidação/rebusca seletiva do cache de metadados da lista (`connectaMetadata`) em eventos `conversation.updated`.
- Não deve mudar: payloads backend/ActionCable, regras de visibilidade/ACL, comportamento para inboxes não Connecta, nem o refresh forçado de `connectaMetadata/refresh`.
- Já feito: evento `BUS_EVENTS.CONVERSATION_UPDATED` em `busEvents.js`; leitura direta de `window.chatwootConfig?.connectaHumanNumberEnabled === 'true'` e despacho de `connectaMetadata/refreshIfMissingProtocol` em `actionCable.js`; guarda de protocolo ausente/pré-ativação (`reception`/`pending_activation`) e coalescência em voo no store `connectaMetadata.js`; refetch condicional no banner em `ConnectaConversationStatus.vue` com guarda de resposta obsoleta; specs Vitest cobrindo banner, store e ActionCable.
- Pendente: execução dos testes Vitest e ESLint no GitHub Actions (ambiente local sem `node_modules`).
- Etapa atual: implementação frontend e specs concluídos no worktree `fix/connecta-protocol-live-refresh`, prontos para revisão/CI.

## Base e produção
- BASE_SHA: `d28867dcf` (`d28867dcf474d2e6e61ae9a6b1990c679c2821f2`)
- PROD_SHA: `d28867dcf`

## Fixed
- `app/javascript/dashboard/components/widgets/conversation/ConnectaConversationStatus.vue`: refetch automático do escopo no banner da conversa aberta quando `BUS_EVENTS.CONVERSATION_UPDATED` chega enquanto falta `case_protocol` (ou em `reception`/`pending_activation`) ou quando há troca de responsável, mantendo guarda contra respostas obsoletas na troca de conversa.
- `app/javascript/dashboard/store/modules/connectaMetadata.js`: nova ação `refreshIfMissingProtocol` que só atualiza entradas sem protocolo ou em estado pré-ativo e coalesce chamadas concorrentes por escopo/id em voo.
- `app/javascript/dashboard/helper/actionCable.js`: `onConversationUpdated` lê `window.chatwootConfig?.connectaHumanNumberEnabled === 'true'` fora de componentes, despacha `connectaMetadata/refreshIfMissingProtocol` e emite `BUS_EVENTS.CONVERSATION_UPDATED`.
- `app/javascript/shared/constants/busEvents.js`: adicionado `CONVERSATION_UPDATED`.

## Tests
- `app/javascript/dashboard/components/widgets/conversation/specs/ConnectaConversationStatus.spec.js`: specs do banner para atualização com protocolo ausente, filtro por conversa aberta, troca de responsável e descarte de resposta obsoleta.
- `app/javascript/dashboard/store/modules/specs/connectaMetadata.spec.js`: specs de `refreshIfMissingProtocol` (skip com protocolo em cache, coalescência concorrente e `pending_activation`).
- `app/javascript/dashboard/helper/specs/actionCable.spec.js`: specs de `conversation.updated` com flag habilitada e desabilitada. (Execução local não realizada; pendente de CI.)
- `app/javascript/dashboard/components/widgets/conversation/ConnectaConversationStatus.vue` e `app/javascript/dashboard/store/modules/specs/connectaMetadata.spec.js`: corrigidas 2 quebras de linha Prettier (`lint-frontend` no run `46898902579`) e ajustado o spec de coalescência em `refreshIfMissingProtocol` para aguardar o microtask de `await dispatch('invalidate', id)` (em `connectaMetadata.js:129`) antes de verificar a chamada única de `ConnectaAPI.conversationMetadata`, validando também `expect(second).toBe(first)`.

## Docs
- `.context/gotchas.md`: registrado que o payload de `conversation.updated` não carrega `case_protocol`, sendo buscado separadamente.
