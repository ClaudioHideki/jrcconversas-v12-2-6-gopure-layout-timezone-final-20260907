# Acesso automático de novos usuários ao Service Desk

A política é opcional por conta e não é ativada pelo build ou pelo início da aplicação. Usar somente após atualização autorizada dos serviços Rails e Sidekiq para a nova imagem.

No console administrativo, montar `native_context` com os registros nativos conferidos da conta e de seu administrador operacional confirmado. Uma conta técnica SuperAdmin não se torna autora estrutural por possuir acesso ao módulo.

```ruby
receipt = JrcServiceDesk::AutomaticAccessPolicyService.new(user_context: native_context).call(
  unit_id: unit.id, enabled: true, confirmed: true,
  reason: authorization_reference, idempotency_key: stable_request_key
)
account.account_users.find_each { |member| JrcServiceDesk::AutomaticMembershipService.new.call(member.id) }
```

Conferir que a unidade/operadora são ativas e pertencem à conta, e validar os contextos do módulo. A reconciliação mantém os vínculos atuais e não restaura os revogados. Novos AccountUsers confirmados entram automaticamente pela fila `default`; convites entram após a confirmação nativa. Perfis personalizados continuam limitados às suas capacidades existentes.

Para desativar somente a inscrição futura, chamar o mesmo serviço com `enabled: false`, confirmação, motivo e uma nova chave. Isso não remove concessões já existentes. Para revogar acesso de uma pessoa, usar o StructureService normal com revisão e auditoria. Jobs repetidos não reativam vínculos revogados. O cadastro de pessoa em outra conta não recebe a política da GoPure.

Não há alteração de schema neste incremento. Para rollback, retornar web/worker à imagem anterior preservada; se desejado, desativar a política antes da troca. Os vínculos nativos já criados continuam sujeitos às permissões e à revogação comuns. Não apagar dados de identidade ou histórico de auditoria.
