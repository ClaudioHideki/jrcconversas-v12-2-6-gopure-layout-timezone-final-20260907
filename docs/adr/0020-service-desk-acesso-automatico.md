# 0020 — Acesso automático ao Service Desk para novos vínculos da conta

Data: 2026-12-17. Estado: implementado e validado localmente; CI e publicação pendentes.

## Problema e decisão

A imagem anterior permite conceder explicitamente uma unidade a uma conta técnica mantendo seu perfil. A GoPure solicitou também o acesso automático dos usuários futuros, preservando as permissões nativas, campanhas e propostas.

Adicionar uma política de adesão opcional por conta, configurada exclusivamente por manutenção autenticada e auditada com a autoridade estrutural existente. A política fica em `Account.internal_attributes`, aponta uma unidade ativa da própria conta e referencia o recibo da autorização. Não há conta, nome de empresa ou unidade fixa no código de produção. Outras contas permanecem sem adesão automática.

Após a criação confirmada do AccountUser, enfileirar a concessão da unidade. Para convites ainda não confirmados, aguardar a confirmação nativa do User e enfileirar os vínculos das contas que aderiram. A operação reconsulta conta, feature flag, política, unidade, operadora, usuário confirmado e AccountUser vigente; não cria identidades nem confirma e-mails. A inscrição não altera perfis, CustomRole, permissões, equipes, filas ou disponibilidade operacional.

A UnitMembership não armazena capacidades. Um perfil personalizado sem `module_view` continua impedido de usar o módulo mesmo com vínculo de unidade; mudanças futuras no perfil continuam sendo interpretadas pelo motor nativo. Um SuperAdmin agente permanece agente, sem autoridade estrutural operacional implícita. A disponibilidade inicial permanece `unavailable`.

## Repetição, concorrência e revogação

Serializar configuração e inscrição pelo lock da conta, preservando a ordem de locks de identidade. Criação e confirmação simultâneas geram um único vínculo e recibo. Vínculos operacionais existentes, inclusive inativos/revogados, não são alterados. O recibo impede recriar um vínculo automático posteriormente removido. Desativar a política impede novas inscrições, inclusive jobs já enfileirados; os vínculos existentes devem ser revogados pelo fluxo normal quando necessário.

A configuração exige confirmação, motivo e chave idempotente. Repetir a configuração original após desativação não reativa a política. A inscrição automática é registrada como operação do sistema com referência à autorização, sem atribuir falsamente sua autoria ao destinatário.

## Implantação e validação

Não há migration nova, endpoint público, alteração de Compose ou deploy automático. A imagem deriva de `03079bf1a69d285d9a68153a9d50acf050fe6bbd`, última imagem publicada nesta conversa. Após a atualização manual dos serviços web e worker, executar uma única ativação da política da GoPure e reconciliar os vínculos atuais. Os próximos cadastros e confirmações serão processados automaticamente pelo worker.

Validar cadastro, confirmação de convite, agente comum/técnico, administrador, perfil personalizado restritivo, isolamento, idempotência, desativação e concorrência com revogação. Evidências: [QA](../qa/gopure-service-desk-acesso-automatico-20261217.md). Procedimento: [operação](../operations/gopure-service-desk-acesso-automatico-20261217.md).
