# QA — Concessão técnica de Service Desk na GoPure

Base publicada: 6fffa8aab1b09fb3532a546f37fd3f4f86e9b921. Branch isolada: codex/gopure-service-desk-technical-access-20261216.

O proprietário escolheu manter o perfil de agente da conta técnica e corrigir somente o Service Desk com uma nova imagem. A necessidade foi confirmada pela ausência de unidades autorizadas para esse perfil, mesmo após a configuração dos demais operadores.

## Escopo

Operação de manutenção explícita, com confirmação, motivo, autoridade estrutural nativa, recorte por conta/unidade, idempotência e auditoria. Tipo global, perfis, CustomRole, configurações dos demais módulos e API comum preservados. O componente de autoridade mantém os locks e as verificações anteriores compartilhados entre os dois serviços.

## Evidências em andamento

- Regressão inicial reproduzida antes da implementação: classe de concessão técnica ausente.
- Primeira implementação: 20 exemplos de concessão, estrutura e API aprovados.
- Cenários ampliados incluem os doze perfis equivalentes ao caso real, repetição, revogação, falta de confirmação, conta/unidade estrangeiras, identidade não confirmada, capacidade ausente e injeção de opt-in na API comum.
- Logs completos locais em `.codex/qa`, ignorados pelo Git; todos os dados são sintéticos.

Não há migrations novas. Campanhas, propostas, Compose, Dockerfiles e workflows habituais de publicação não são alterados. CI completa e imagem devem aprovar o mesmo SHA antes da publicação; a atualização do cliente e a concessão efetiva permanecem separadas e não são executadas automaticamente.

A rodada ampliada passou em 25 exemplos, sem falhas ou pendências, incluindo a liberação dos doze perfis com identidades equivalentes ao caso real. O teste também preserva o perfil de agente, a identidade SuperAdmin, o recorte de unidades e as feature flags da conta estrangeira. Nenhuma migração ou disparo real foi executado.

Lint: os dois novos serviços e o novo arquivo de regressão passaram sem ocorrências. Nas linhas alteradas dos adaptadores existentes não há ocorrências; métricas herdadas desses adaptadores permanecem documentadas no relatório local, sem desabilitar regras. Integridade de diff e preservação de campanhas, propostas, Compose, Dockerfiles e schema conferidas.
