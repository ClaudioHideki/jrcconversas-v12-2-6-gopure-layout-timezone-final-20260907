# 0021 — Atualização seletiva do Service Desk publicado no Lab2

Data: 2026-12-17. Estado: implementado; validação consolidada em andamento.

## Decisão

Comparar o módulo completo com `b08825272990fbef5220c5f9917935b9363cd87a`, publicado no Lab2, e verificar branches e imagens posteriores. Integrar as doze diferenças aplicáveis à Visão Geral/SLA, preservando os ajustes da GoPure e o acesso automático da ADR 0020. Não realizar merge integral nem substituir a imagem GoPure pela imagem Lab2.

A Visão Geral abre listas de atenção na própria tela, com filtros e paginação de dez registros. A consulta exige permissões nativas e considera somente o ciclo vigente, sem multiplicar chamados por relógio. O SLA usa cartões compactos, médias em horas/minutos úteis e os sete últimos registros com expansão. A exportação continua em minutos e o payload continua em segundos.

Preservar a autoridade técnica explícita, a adesão automática opcional por conta, os perfis, as traduções do portal e os eventos de confirmação de destinatário da GoPure. Os adaptadores do Migration Center, a configuração Bemtevi e a evolução independente do NICO/Meet/Cultura não pertencem a esta atualização. O NICO nativo GoPure continua integrado pelo presenter existente e recebe regressões próprias.

## Validação e operação

Testar API direta, conta/unidade/equipe, capacidades, revogação, ciclo de SLA, paginação e cancelamento de respostas atrasadas. Comparar no navegador os assets exatos da imagem Lab2 com os assets da CI GoPure, usando backend sintético compatível e o mesmo perfil/dados/resolução. Esta comparação não representa acesso à produção do Lab2.

Executar CIs no SHA final antes de uma única publicação consolidada. Sem migration nova, mudança em campanhas/propostas/Compose, deploy ou ativação de política em produção. Evidências e limites: [QA](../qa/gopure-service-desk-paridade-lab2-20261217.md).


## Complemento da validação no navegador

O detalhe dependia de uma tradução do CRM ausente na GoPure; o rótulo passa a pertencer exclusivamente ao dicionário do Service Desk, sem modificar telas ou traduções do CRM. A base de conhecimento tinha endpoint e tela, mas não projetava a capacidade de navegação. A projeção passa a reutilizar o mesmo predicado da consulta nativa: vínculo operacional, permissão ArticlePolicy e feature help_center. Não se habilita essa feature em produção nem se publicam artigos automaticamente. Os testes reproduziram as falhas antes da correção e cobrem feature desativada e revogação.
