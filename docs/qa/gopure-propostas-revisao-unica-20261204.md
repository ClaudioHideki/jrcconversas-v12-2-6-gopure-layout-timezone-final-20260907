# QA — Proposta única com histórico de revisões

Data: 2026-12-04. Base: `bb9afe4ab3d32e21ccd8bbadad0639d0a1ff9a49`.
Branch: `codex/gopure-propostas-revisao-unica-20261204`.

## Critério de aceite

Uma linha por linhagem de proposta, com a versão atual e seu status. Histórico e documentos anteriores preservados. Revisões passam novamente pelas aprovações existentes. Conversão reutiliza o pedido da família, sem gerar outro ou reescrever valores aceitos/contratados. Propostas independentes e contas diferentes permanecem separadas.

## Validação local

QA utiliza PostgreSQL/Redis descartáveis em rede Docker interna, sem portas expostas e sem dados de clientes. Nenhum worker ou provedor real foi acionado.

- 111 exemplos backend aprovados: propostas, histórico, homologação, proteção comercial consolidada, exclusão de pedidos, cálculos/documentos e perfil GoPure, mais cinco verificações locais de linhagem/listagem/pedido em `.codex/qa/proposal_revision_spec.rb` (ignorada no Git).
- Confirmados: uma linha após reabrir a lista; histórico com original aceita e revisão; filtro de status sem trazer de volta a versão anterior; duas propostas independentes com mesmo título; ramificações legadas; isolamento por conta e responsável; bloqueio da revisão de um ancestral obsoleto; aprovação pendente sem conversão; reutilização idempotente do mesmo ID de pedido, preservando itens e valores; bloqueio para pedido cancelado na família.
- 39 testes frontend aprovados em quatro arquivos, cobrindo a lista, ações de versões, envio simplificado e API.
- ESLint e Prettier da interface aprovados; serviço de agrupamento sem infrações no RuboCop. A execução completa de RuboCop nos serviços de revisão/conversão ainda aponta métricas/estilo; não é registrada como aprovada.
- Build Vite em modo test aprovado em 2m20s com heap de 6 GB, como na CI. A tentativa inicial com heap padrão de 2 GB esgotou memória. Avisos existentes de sourcemap, Browserslist, asset de marca e chunks grandes foram preservados.
- Diferença de arquivos conferida: nenhuma mudança em campanhas, banco, Compose, Dockerfile ou workflows.

A configuração inicial de assets do container precisou ser corrigida somente no ambiente de QA: autobuild desativado e assets locais disponibilizados. Configurações de produção e arquivos de workflow não foram modificados.

## Limites

- Sem CI remota, publicação de imagem ou deploy nesta etapa.
- Nenhuma migration nova; nenhum dado produtivo consultado ou modificado.
- O pedido conserva seus itens e valores históricos. Ajustes de pedido aceito/contratado dependem de seu fluxo operacional próprio; a revisão da proposta não os sobrescreve.
- Nenhum arquivo de campanhas alterado.
