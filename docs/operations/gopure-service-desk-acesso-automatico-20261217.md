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


## Comando da GoPure após atualização manual autorizada

Executar no contêiner web somente depois de atualizar web e worker para a mesma imagem consolidada. Este comando não deve ser executado durante a publicação da imagem. O administrador operacional de autoria é o vínculo 3; o JRC Admin continua agente. O comando foi validado com identidades sintéticas equivalentes, inclusive repetição e cadastro posterior.

```sh
cd /app && RAILS_ENV=production bundle exec rails runner - <<'RUBY'
conta = Account.find(2)
abort("Conta diferente da GoPure") unless conta.name.to_s.casecmp?("gopure")
abort("Atualize primeiro a imagem do web e do worker") unless defined?(JrcServiceDesk::AutomaticAccessPolicyService)
ator = conta.account_users.includes(:user).find(3)
unidade = JrcServiceDesk::Unit.find_by!(account_id: conta.id, code: "GOPURE-GERAL", active: true)

resultado = conta.with_lock do
  recibo = JrcServiceDesk::AutomaticAccessPolicyService.new(
    user_context: { account: conta, user: ator.user, account_user: ator }
  ).call(
    unit_id: unidade.id, enabled: true, confirmed: true,
    reason: "Acesso automatico dos novos usuarios da GoPure autorizado em 2026-12-17",
    idempotency_key: "gopure-sd-acesso-automatico-20261217"
  )
  politica = conta.reload.internal_attributes.fetch(JrcServiceDesk::AutomaticAccessPolicyService::KEY)
  raise "A politica atual difere desta autorizacao" unless politica["authorization_audit_id"] == recibo.id
  conta.account_users.find_each { |v| JrcServiceDesk::AutomaticMembershipService.new.call(v.id) }
  usuarios = conta.account_users.includes(:user).order(:id).map do |v|
    contexto = JrcServiceDesk::UiContextService.new(
      user_context: { account: conta, user: v.user, account_user: v }
    ).call
    { nome: v.user.name, perfil: v.role,
      liberado: contexto[:available] && contexto[:units].any? { |item| item[:id] == unidade.id.to_s } }
  end
  { novos_usuarios_automaticos: true, unidade: unidade.name, auditoria_id: recibo.id, usuarios: usuarios }
end
puts JSON.pretty_generate(resultado)
RUBY
```

A política não cria permissões de perfil. Os usuários confirmados que já têm permissão de módulo recebem o vínculo da unidade; perfis restritivos e revogações continuam sendo respeitados. A conferência não modifica campanhas, propostas ou outras contas.
