# 0017 — Produtos compactos e detalhes recolhidos nas propostas

Data: 2026-12-11. Estado: implementada localmente.

## Decisão

Usar dois elementos details nativos, fechados inicialmente, para conteúdo e condições comerciais e para empresa emissora e faturamento. Os campos permanecem montados dentro do mesmo formulário; recolher não descarta alterações. O botão de salvar continua disponível fora dos painéis.

Retirar apenas a interface de gratuidade comercial na criação, inclusão e edição dos produtos. Preservar os campos de payload, declarações existentes, cálculos e regras do servidor. Compactar as linhas mantendo edição de quantidade, preço, desconto e remoção.

## Limites

Parte superior e resumo preservados. Nenhuma alteração em campanhas, serviços, banco, aprovações, envios, aceite, histórico ou pedidos. Nenhuma publicação ou implantação neste incremento.

## Evidências

Ver [QA local](../qa/gopure-propostas-layout-produtos-20261211.md).

## Complemento autorizado

Campo de desconto comercial adicional removido da interface. O valor carregado e enviado permanece preservado, assim como os descontos por produto e o resumo dos descontos existentes. Usuário autorizou push, CI completa e publicação via workflow existente; sem deploy, merge ou alterações em campanhas.
