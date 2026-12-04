# 0015 — Uma proposta na lista, com revisões no histórico

Data: 2026-12-04. Estado: Aceita para implementação local.

## Contexto

A revisão preserva o documento anterior em outro registro interno. A listagem exibia cada revisão como uma proposta independente. A conversão em pedido consultava somente os pedidos da versão selecionada, permitindo outro pedido para a mesma família.

## Decisão

- Mostrar somente a maior versão visível de cada linhagem, antes dos filtros por status. Históricos legados com ramificações também são agrupados. Propostas independentes com mesmo título ou cliente permanecem separadas.
- Preservar registros, documentos, aceites e eventos anteriores no histórico; não reescrever nem excluir dados existentes. A revisão conserva o título da proposta original.
- Exigir que uma nova revisão parta da versão atual, sob o bloqueio da raiz da família. Repetir uma solicitação obsoleta não cria outra revisão.
- Manter sem mudanças o fluxo existente de rascunho, aprovação interna, envio e aceite. As aprovações da revisão continuam reinicializadas pelo serviço existente. Não adicionar etapa de aceite nem reaproveitar a aprovação anterior.
- Serializar a conversão em pedido pelo mesmo bloqueio da família e procurar o pedido em todas as versões. Reutilizar seu ID, registrar o vínculo no histórico e informar na resposta que nenhum pedido foi criado.
- Não sobrescrever condições, itens ou valores históricos de um pedido aceito/contratado. A revisão da proposta não é uma autorização para alterar documentos financeiros anteriores. Ajustes operacionais/contratuais do pedido continuam no fluxo próprio existente.
- Não criar outro pedido ao encontrar cancelamento, exclusão administrativa ou múltiplos pedidos legados na família; exigir revisão dos vínculos. Preservar o isolamento por conta e as permissões de visibilidade.

## Consequências e limites

Sem migration ou limpeza de dados. Duplicatas independentes sem vínculo de revisão não são mescladas por semelhança de nome. Os status anteriores ficam no histórico, e a coluna Status da lista representa a versão atual. Campanhas, workflows, Compose e produção não fazem parte desta alteração.

Evidências: [QA](../qa/gopure-propostas-revisao-unica-20261204.md).
