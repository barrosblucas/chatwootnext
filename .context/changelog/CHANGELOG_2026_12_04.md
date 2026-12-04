# Changelog — 2026-12-04

## Intenção da feature
- Intenção: (1) eliminar o chamado "fantasma" da lista após reconexão do bot/websocket — ao reconectar, refazer o fetch completo da página 1 e mesclar com defesa em profundidade; (2) mostrar a abertura real do protocolo (`protocol_opened_at` = menor `activated_at` entre as etapas do mesmo `(account_id, case_protocol)`) em vez da data de criação da conversa.
- Regras de negócio afetadas: reconexão do ActionCable/refetch da lista de conversas; abertura do protocolo considerada no momento em que o chamado ganha protocolo (escolha de departamento), preservada entre transferências; ordenação `created_at`/`priority` por abertura do protocolo (COALESCE); tooltip/cards/busca exibindo a abertura.
- Não deve mudar: regras de visibilidade/ACL e escopo Connecta, payloads para o contato, comportamento de inboxes não Connecta, schema do banco (sem migration).
- Já feito: Fix 1 (ReconnectService com refetch integral da página 1 + merge defensivo no store, specs Vitest); Fix 2 (`ProtocolOpenedAt`, `activated_at` gravado em `LocalTransaction#activate!`, serialização em lote em Jbuilder/ActionCable/metadata, ordenação via `ConversationFinderHook`, UI TimeAgo/cards/busca + i18n fork `fazer-ai`); 4 correções de revisão (Arel.sql, spec `transferred_out`, helper `**opts`, typo `TIME_STAMP.CREATED`).
- Pendente: CI run `47375000135` passou todos os jobs de código/lint/testes/Brakeman; `security-scan` (`bundle-audit`) falhou apenas em advisories preexistentes do `Gemfile.lock` (`grpc 1.72.0` GHSA-p3vr-xp4c-r8fh, `image_processing 1.12.2` GHSA-jm85-wxjw-3vv5/GHSA-v99p-m5vm-fqqc, `oauth2 2.0.22` GHSA-h4fh-g8xf-8255) idênticos ao `origin/main` (`313dcdad9`), delegados a uma frente separada de dependências; branch em merge para `main` para release EE de produção.
- Etapa atual: changelog finalizado para o merge em `main` e release EE de produção.

## Base e produção
- BASE_SHA: `313dcdad9b3a75bf00b719d3e8a253a00d95e023` (`origin/main` == produção `chatwootnext-rails-1` `/app/.git_sha`)
- BRANCH: `fix/connecta-reconnect-protocol-opened-at`

## Fixed
- `app/javascript/dashboard/helper/ReconnectService.js` + `app/javascript/dashboard/store/modules/conversations/` (`actions.js`, `helpers.js`, `index.js`): no reconnect do bot/websocket, refetch integral da página 1 e merge com defesa em profundidade para o chamado não sumir da lista (problema 1 — chamado some ao minimizar/voltar, volta só com F5).
- `app/services/connecta/scope/protocol_opened_at.rb` (novo): `protocol_opened_at` = menor `activated_at` por `(account_id, case_protocol)` em no máximo 2 consultas, sem migration; retorna vazio/nil quando as tabelas/coluna não existem (OSS/G0 intactos).
- `app/services/connecta/transfer/local_transaction.rb`: `activate!` grava `activated_at` no destino.
- `app/services/connecta/scope/conversation_metadata.rb`, `app/presenters/conversations/event_data_presenter.rb`, jbuilders (`index`, `filter`, `sync`, `_conversation`, contatos, busca): serialização em lote de `protocol_opened_at` (omitido na recepção e no push do contato).
- `app/finders/conversation_finder.rb` + `app/services/connecta/scope/conversation_finder_hook.rb`: ordenação `sort_on_created_at`/`sort_on_priority_created_at` por abertura do protocolo (COALESCE com fallback).
- `TimeAgo.vue`, `ConversationCard*.vue`, `SearchResultConversationsList.vue` + i18n fork (`fazer-ai/locale/{en,es,pt_BR}/chatlist.json`): tooltip/cards/busca exibem a abertura do protocolo.
- Revisão pré-CI: `Arel.sql(...)` em `group`/`pluck` (`protocol_opened_at.rb:58-59`); spec `activate!` usa origem `transferred_out` (índice parcial `idx_connecta_scopes_open_inbox_contact`); helper `open_conversation` com `**opts` (RuboCop `Metrics/ParameterLists`); typo `TIME_STAMP.CREATED` (`TimeAgo.spec.js:38`).

## Tests
- `spec/connecta/protocol_opened_at_spec.rb` (novo): recepção sem protocolo, `activated_at` vs `created_at` (caso 11d), preservação entre transferências, herança de etapa legada, isolamento entre contas, inbox fora de escopo, metadata/push_data, `activate!`, ordenação COALESCE. (Execução local não realizada — sem `bundle`/`rspec` nesta VM; validação via GitHub Actions.)
- `ReconnectService.spec.js`, `connectaMembership.spec.js`, `connectaTabs.spec.js`, `helpers.spec.js`, `ConversationCard.spec.js`, `TimeAgo.spec.js`: cobertura Vitest do Fix 1 e Fix 2. (Execução via GitHub Actions.)

## Docs
- `.context/changelog/CHANGELOG_2026_12_04.md`: este registro (base SHA + intenção da feature).

## Fixed (CI run 47370444849 — lint/spec follow-up)
- `protocol_opened_at.rb`: `resolve` simplificado (`pluck(:account_id/:protocol).uniq`, sem `reject` redundante — callers já filtram; elimina `Metrics/CyclomaticComplexity` 8/7 e `Rails/Pluck`).
- `protocol_opened_at_spec.rb`: removidos `# rubocop:disable/enable RSpec/MultipleMemoizedHelpers, RSpec/LetSetup`.
- `ReconnectService.spec.js`: formatação Prettier (3 expects `updateChatListFilters` multilinha, 80 cols).
- `connectaMembership.spec.js`: fechamento `});` de `#SET_BOT_CONVERSATIONS` + objetos 3-chaves multilinha.
- `actions.js` + `connectaTabs.spec.js`: `merge: true` só com `updatedWithin` truthy (spread condicional); specs normais sem `merge`, preservando `botTab.spec.js`.
- `helpers.spec.js`: `sortComparator` com `toBeGreaterThan(0)`/`toBeLessThan(0)` (deltas numéricos, não `1`/`-1`).
- Alinhamento `Layout/HashAlignment` nos jbuilders (`sync`, `filter`, contatos: `protocol_opened_at_map:` na mesma coluna de `formats:`) + `helpers.spec.js:225` em linha única (79 cols, Prettier).

## CI (run 47375000135)
- Resultado: todos os jobs de código/lint/testes/Brakeman passaram; apenas `security-scan` (`bundle-audit`) falhou.
- Falha `security-scan` restrita a advisories preexistentes do `Gemfile.lock`, byte-idênticos ao `origin/main` (`313dcdad9`): `grpc 1.72.0` (GHSA-p3vr-xp4c-r8fh), `image_processing 1.12.2` (GHSA-jm85-wxjw-3vv5/GHSA-v99p-m5vm-fqqc), `oauth2 2.0.22` (GHSA-h4fh-g8xf-8255) — delegados a frente separada de dependências, sem alteração neste branch.
- Sem diff em `db/`, `Gemfile.lock`, `.github/`, `enterprise/`, `script/` vs `origin/main`; `313dcdad9` ancestral do HEAD; `origin/main` == produção (`chatwootnext-rails-1` `/app/.git_sha`).
