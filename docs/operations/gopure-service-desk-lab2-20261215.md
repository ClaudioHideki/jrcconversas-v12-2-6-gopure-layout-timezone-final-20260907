# Instalação futura do Service Desk Lab2 na GoPure

Esta integração é de código. Nenhum passo deste documento foi executado em ambiente de cliente. Origem e limites: [ADR 0018](../adr/0018-integrar-service-desk-lab2.md). Evidências: [QA](../qa/gopure-service-desk-lab2-20261215.md).

## Preparação da versão

A branch `codex/gopure-service-desk-lab2-20261215` parte da base GoPure `f5f4ac0f36bcd5f745b6b01613ff30c3a9e587ae` e integra o módulo da main Lab2 `1acf551d1f357ee8a02422647390b4fc7cededd7`. As branches Lab2 ainda separadas, inclusive Control Desk, não fazem parte dessa origem.

Push desta branch, CI e publicação de nova tag foram autorizados em 2026-12-15. Implantação e migrations em cliente exigem autorização própria. Não executar scripts agregados de backup, restore ou deploy para testar esta branch. Docker Compose, workflows de publicação, campanhas e telas de propostas não foram substituídos; a CI do Service Desk foi adicionada em arquivo próprio.

## Configuração operacional necessária

- Aplicar as migrations pendentes da versão somente em uma atualização autorizada. Existem 25 novas migrations; testar a atualização sobre uma cópia sintética da estrutura antes da implantação.
- Manter armazenamento privado. Os downloads do Service Desk exigem autorização vigente; não tornar o bucket público para contornar bloqueios.
- Configurar o scanner local ClamAV INSTREAM em um socket Unix sob `/run/` ou `/var/run/`, por `JRC_SD_CLAMAV_SOCKET`. Scanner ausente, indisponível ou arquivo infectado mantém o arquivo bloqueado. Não retirar essa proteção para liberar anexos.
- Preservar a flag existente `jrc_service_desk`. A integração não habilita contas automaticamente. Um administrador autorizado deve configurar operador, unidade, serviços, filas e perfis dentro da conta GoPure pelo fluxo de inicialização/estrutura do módulo.
- Conceder acesso ao portal somente aos usuários/solicitantes e estabelecimentos autorizados da respectiva conta. Não copiar usuários, grants, IDs, catálogos publicados ou configurações da Lab2.
- Pesquisas automáticas exigem configuração explícita da conta/unidade e canais autorizados. A migration de ativação específica da unidade JRC da origem foi excluída. Blacklist, bloqueios e recusas existentes continuam aplicáveis nos fluxos próprios.
- Respostas por e-mail e anexos pela API oficial Meta usam seus transportes nativos. Arquivos protegidos não são encaminhados por URL pública ao conector API/Broker: essa modalidade permanece bloqueada enquanto não houver transporte autenticado de upload.

## Verificações depois de uma implantação autorizada

Conferir acesso com administrador, operador e solicitante de escopos diferentes; abrir um chamado sintético; validar catálogo, atribuição, SLA/OLA, histórico, portal, pesquisas, relatórios e ativos. Testes de envio devem usar fixtures ou destinatários de homologação explicitamente autorizados. Conferir também seleção manual de campanhas, propostas/versionamento e endereço completo do cadastro mestre.

## Compatibilidade de retorno

Não executar `db:rollback` em lote. Algumas migrations preservam histórico e são irreversíveis, incluindo as pesquisas automáticas sem vencimento. Retornar apenas a imagem anterior não desfaz dados e pode ser incompatível com registros criados pela nova versão. Qualquer retorno operacional deve ser planejado para a versão e estrutura efetivamente implantadas.

## Migrations adicionadas

- [`20261024120000_create_relationship_survey_model_drafts.rb`](../../db/migrate/20261024120000_create_relationship_survey_model_drafts.rb)
- [`20261024220000_add_display_fields_to_sd_notification_versions.rb`](../../db/migrate/20261024220000_add_display_fields_to_sd_notification_versions.rb)
- [`20261024230000_add_incident_problem_workspaces.rb`](../../db/migrate/20261024230000_add_incident_problem_workspaces.rb)
- [`20261024235000_version_service_desk_queue_policies.rb`](../../db/migrate/20261024235000_version_service_desk_queue_policies.rb)
- [`20261024235500_extend_service_desk_notification_controls.rb`](../../db/migrate/20261024235500_extend_service_desk_notification_controls.rb)
- [`20261024235800_link_service_desk_cases_to_native_resources.rb`](../../db/migrate/20261024235800_link_service_desk_cases_to_native_resources.rb)
- [`20261024235900_record_service_desk_clock_alert_executions.rb`](../../db/migrate/20261024235900_record_service_desk_clock_alert_executions.rb)
- [`20261024235901_preserve_native_case_resource_deletion.rb`](../../db/migrate/20261024235901_preserve_native_case_resource_deletion.rb)
- [`20261025110000_coordinate_service_desk_automation_publications.rb`](../../db/migrate/20261025110000_coordinate_service_desk_automation_publications.rb)
- [`20261025130000_add_explicit_automatic_assignment_eligibility.rb`](../../db/migrate/20261025130000_add_explicit_automatic_assignment_eligibility.rb)
- [`20261025131000_extend_service_desk_operational_memberships.rb`](../../db/migrate/20261025131000_extend_service_desk_operational_memberships.rb)
- [`20261025140000_add_service_desk_requester_portal_grants.rb`](../../db/migrate/20261025140000_add_service_desk_requester_portal_grants.rb)
- [`20261102090000_create_jrc_broker_webhook_obligations.rb`](../../db/migrate/20261102090000_create_jrc_broker_webhook_obligations.rb)
- [`20261102130000_create_jrc_migration_center.rb`](../../db/migrate/20261102130000_create_jrc_migration_center.rb)
- [`20261102202000_create_jrc_migration_events.rb`](../../db/migrate/20261102202000_create_jrc_migration_events.rb)
- [`20261103100000_add_customer_segment_definitions.rb`](../../db/migrate/20261103100000_add_customer_segment_definitions.rb)
- [`20261109160000_add_projects_and_portal_establishments.rb`](../../db/migrate/20261109160000_add_projects_and_portal_establishments.rb)
- [`20261111170000_create_jrc_broker_history_receipts.rb`](../../db/migrate/20261111170000_create_jrc_broker_history_receipts.rb)
- [`20261112000000_create_service_desk_report_exports.rb`](../../db/migrate/20261112000000_create_service_desk_report_exports.rb)
- [`20261116190000_create_jrc_broker_live_receipts.rb`](../../db/migrate/20261116190000_create_jrc_broker_live_receipts.rb)
- [`20261208140000_create_service_desk_reply_identities.rb`](../../db/migrate/20261208140000_create_service_desk_reply_identities.rb)
- [`20261208160000_add_automatic_service_desk_surveys.rb`](../../db/migrate/20261208160000_add_automatic_service_desk_surveys.rb)
- [`20261209200000_add_service_desk_asset_categories.rb`](../../db/migrate/20261209200000_add_service_desk_asset_categories.rb)
- [`20261209210000_create_service_desk_asset_import_batches.rb`](../../db/migrate/20261209210000_create_service_desk_asset_import_batches.rb)
- [`20261209220000_add_status_transitions_to_service_desk_asset_categories.rb`](../../db/migrate/20261209220000_add_status_transitions_to_service_desk_asset_categories.rb)
