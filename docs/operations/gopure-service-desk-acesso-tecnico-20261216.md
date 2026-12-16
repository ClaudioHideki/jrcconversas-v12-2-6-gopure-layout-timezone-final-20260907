# Acesso explícito de conta técnica ao Service Desk

Esta operação depende da imagem que contém `JrcServiceDesk::TechnicalMembershipService`. Não há ativação automática no build ou na inicialização. A concessão mantém a identidade SuperAdmin e o perfil funcional existente do destinatário.

## Preparação

Conferir a conta correta, a unidade ativa com sua operadora ativa, o vínculo nativo do destinatário nessa mesma conta e a autorização administrativa explícita. Usar como autor um administrador operacional confirmado com capacidade de administrar vínculos. Um SuperAdmin não recebe autoridade estrutural operacional implicitamente.

O destinatário técnico precisa estar confirmado e já possuir a capacidade funcional `module_view` pelo seu perfil atual. Este fluxo não cria usuários, não confirma e-mails, não modifica perfis e não designa inicializadores da plataforma.

## Operação de manutenção

Com as identidades e a autorização conferidas no console administrativo, usar a operação específica:

```ruby
result = JrcServiceDesk::TechnicalMembershipService.new(user_context: native_context).call(
  attributes: { unit_id: unit.id, account_user_id: recipient.id },
  reason: authorization_reference,
  confirmed: true,
  idempotency_key: request_key
)
```

`native_context` contém os registros nativos da conta, do usuário autor e de seu AccountUser. Não construir essa identidade a partir de parâmetros externos. Registrar o motivo real e uma chave estável para a mesma solicitação. O retorno contém `record` e `audit_id`; a auditoria marca a modalidade técnica e mantém o autor e os valores concedidos.

Conferir `UiContextService` para o destinatário e confirmar a unidade efetivamente liberada. O operador deve atualizar a sessão no navegador. A API estrutural comum continua rejeitando essa concessão e campos extras de opt-in; não há novo endpoint público.

## Revogação e preservação

Revogar pelo `StructureService.update` normal, usando `active: false`, o identificador do vínculo, a revisão vigente, motivo e nova chave de solicitação. Confirmar a remoção da unidade no contexto do destinatário. Reexecutar a concessão original não restaura um vínculo revogado. Uma nova concessão após revogação exige revisão operacional própria; este fluxo não força uma reativação silenciosa.

Sem migrations novas, deploy automático ou alteração em campanhas, propostas, funções nativas e conectores. Outras contas e unidades não recebem acesso. Origem e decisão: [ADR 0019](../adr/0019-service-desk-acesso-tecnico-explicito.md).
