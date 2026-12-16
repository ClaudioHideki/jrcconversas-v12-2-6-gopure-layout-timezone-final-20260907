# 0019 — Concessão explícita de unidade Service Desk para contas técnicas

Data: 2026-12-16. Estado: implementado; validação e liberação em andamento.

## Problema e decisão

Uma conta habilitada e sua unidade não dão acesso operacional a um SuperAdmin cujo vínculo nativo é de agente. O proprietário da GoPure solicitou acesso para todos e escolheu preservar esse perfil, com alteração exclusiva no Service Desk e uma nova imagem.

Adicionar `TechnicalMembershipService`, uma operação administrativa de manutenção com confirmação explícita, motivo, idempotência e auditoria. Ela concede uma única `UnitMembership` ativa a um SuperAdmin confirmado que já pertence à conta e já possui a capacidade funcional do módulo. Não altera `User.type`, `AccountUser.role`, CustomRole, feature flags ou configurações de outros módulos.

Compartilhar a autoridade estrutural bloqueada com o serviço nativo existente, mantendo a ordem Account → User → AccountUser → CustomRole e revalidando a autoridade. O autor continua sendo um administrador operacional autorizado da conta; contas técnicas não passam a administrar a estrutura por esse caminho.

## Limites

A API estrutural comum continua limitada a usuários operacionais. Não há novo endpoint, flag de formulário ou campo público de opt-in. A concessão técnica exige a operação específica e fica marcada com `grant_kind: technical_membership` na auditoria existente.

Conta, unidade, operadora e destinatário são consultados no recorte autenticado. Unidade/operadora inativa, identidade não confirmada, capacidade ausente, conta estrangeira ou autor sem autoridade impedem a gravação. Não há concessão automática para outros SuperAdmins ou outras unidades.

O vínculo inicia indisponível para distribuição automática, conforme os defaults existentes. A revogação usa a operação estrutural normal com revisão e auditoria. Repetir a solicitação original não reativa um vínculo revogado. Chaves de outros comandos não podem ser reutilizadas como concessão técnica.

## Validação e implantação

Cobrir acesso dos doze perfis equivalentes ao caso real, preservação de identidades/perfis, isolamento por conta/unidade, confirmação, auditoria, repetição e revogação. Conferir que a API comum rejeita o destinatário técnico e campos de opt-in injetados.

Não há migrations novas. A imagem incorpora as 25 migrations da integração anterior; em uma instância já atualizada, esse ajuste não exige nova alteração de schema. A nova imagem não concede acesso automaticamente. O comando explícito deve ser executado após uma atualização autorizada. Campanhas, propostas, Compose, Dockerfiles, workflows habituais e tags anteriores permanecem preservados; sem deploy automático.
