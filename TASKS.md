<!-- jrc-operational-init:v1 -->
# Backlog operacional — JRC Conversas GoPure

## 29/12 · Destinatários em Relatórios

- [x] Remover a aba Destinatários da Central de Saúde e manter a consulta em Campanhas → Relatórios → Destinatários. Consultar apenas a campanha de WhatsApp selecionada, com 25 registros por página. Manter os filtros de Desempenho independentes.
- [x] Validar localmente os 130 testes de interface de Campanhas em 20 arquivos com `vitest.campaigns.config.ts` e o ESLint dos arquivos alterados. No Chrome com dados sintéticos, conferir as cinco abas da Central, consulta, paginação, atualização, erros, ausência de registros, filtros, ação de exportação e relatório individual. Conferir a leitura em 390 e 1.240 px.
- A mudança é local e de interface. Nenhuma alteração de backend, política de envio ou ambiente de produção.

## 29/12 · Central de Saúde do WhatsApp

- [x] Separar os indicadores de Visão geral, Histórico, Templates e Números conforme as referências. Exibir a qualidade oficial, a avaliação do JRC e o motivo da indisponibilidade em campos distintos. Manter a confirmação de proteção e a retomada como ações explícitas.
- [x] Validar a interface local com 130 testes de Campanhas em 20 arquivos. No Chrome, conferir navegação, filtros, seleção de leitura, consulta de indicadores, perda de conexão e leituras antigas com dados sintéticos. Verificar larguras de 390, 980 e 1.240 px.
- [ ] Conferir a integração visual no painel completo de homologação. A validação local usou a Central isolada e respostas simuladas. Não houve consulta real à Meta nem alteração de políticas de envio.

## 28/12 · Ajuste da caixa Construtora

- [x] Restaurar os dois filtros originais e o agrupamento único de WhatsApp. A seção adicional Construtora recebe as conversas abertas e pendentes da caixa autorizada, incluindo as novas ainda sem responsável.
- [x] Conferir a separação, a troca de estado, as permissões e a contagem sem duplicações na lista. Preservar a operação dos outros canais. Nos testes isolados, o mesmo atendimento aparece uma vez mesmo quando muda de pendente para aberto.
- [x] Na versão 17858c9 a conversa de teste apareceu uma vez em Todas. Reproduzida a ausência em Minhas com a URA como responsável temporária. Corrigir a identificação do agente humano somente na fila da Construtora.
- [ ] Confirmar o cartão da URA em Minhas e Todas após recarregar a página pública, sem disparos.

## 28/12 · Atendimento por caixa

- [x] Exibir uma seção por caixa de WhatsApp quando há várias e identificar a caixa na conversa.
- [x] Consultar pendentes por caixa, respeitando os filtros de atribuição e de conta. Testar o retorno à lista completa.


## Em progresso (WIP)
















- [ ] **CAMPANHAS-20261125:** Auditoria e correção de templates, mídia de exemplo, rastreamento Meta, janela IANA, catálogo e consentimentos. Checkpoints A–F registrados; 285 exemplos backend e 192 testes frontend, mais teste adicional de rótulo, aprovados; navegador sintético documentado. CI e candidata sem publicação em andamento. Homologação real depende de autorização específica. Ver [evidências](docs/qa/jrc-campanhas-20261125.md).

Nenhuma execução funcional é iniciada por este bootstrap. As frentes já em andamento permanecem nos planos/checkpoints existentes.

## A fazer (To Do)

- [ ] **DOC-01:** Revisar os termos de [glossary.md](docs/domain/glossary.md) com o responsável pelo domínio.
- [ ] **DOC-02:** Conferir [system-overview.md](docs/architecture/system-overview.md) e as versões com o ambiente efetivo quando houver acesso autorizado.
- [ ] **OPS-01:** Homologar envio de texto e imagem somente com o escopo de teste autorizado da GoPure.
- [ ] **OPS-02:** Reconciliar correções genéricas do LAB2 preservando layout e timezone específicos.

## Concluído (Done)

- [x] Escolha entre Cloud API, Automático e Marketing Messages API nos templates de campanhas e sequências. Cloud permanece como padrão. Confirmação de habilitação por caixa antes da rota de marketing, sem repetir o envio após erro. Validação local com Meta simulada, 121 testes da interface e 300 exemplos de backend aprovados, com 72 verificações repetidas após refatoração. Sem envio real, publicação ou deploy.

- [x] Calendário de Sequências com até 10.000 ofertas, lotes de 100, progresso e diagnóstico por linha. Validação local com dados sintéticos em Docker e Node, 112 testes de interface e 268 exemplos de backend aprovados. Carga de 10.000 ofertas com duas etapas, quatro etapas em 101 ofertas e reversão por erro no segundo lote. Sem disparo ou deploy.

- NICO consulta orientações aprovadas no assistente interno. Nas campanhas, usa somente respostas públicas comerciais compatíveis com a pergunta e preserva os controles da oferta. Validação local com provedor simulado, sem deploy.

- [x] Sequências de campanhas em ambiente local. Calendário, rascunhos, confirmação de interesse por oferta e recusas automáticas por conta. Ver [ADR 0022](docs/adr/0022-sequencias-de-campanhas.md). Sem publicação ou deploy.

- [x] **SERVICEDESK-AUTO-20261217:** Acesso automático de novos usuários da conta após confirmação, com opt-in por unidade, perfis preservados, auditoria, idempotência e revogação respeitada. Implementação e validação local concluídas: 85 exemplos, incluindo MFA em rodada separada, mais o comando real de ativação. CI e imagem autorizadas em andamento. Campanhas/propostas preservadas; sem deploy. [QA](docs/qa/gopure-service-desk-acesso-automatico-20261217.md).

- [x] **PROPOSTAS-LINK-MANUAL-20261210:** Copiar link libera o aceite após aprovações e arquiva o documento, sem criar mensagens. 119 exemplos backend, 43 testes frontend e build aprovados localmente; serviço final novamente validado em 13 exemplos e RuboCop. Campanhas intactas; sem publicação/deploy. [QA](docs/qa/gopure-propostas-link-manual-20261210.md).

- [x] **PROPOSTAS-REVISAO-20261204:** Uma linha por proposta, histórico preservado, aprovações existentes mantidas e reutilização do pedido entre versões. 111 exemplos backend, 39 testes frontend e build aprovados localmente. Campanhas intactas; sem publicação/deploy. [QA](docs/qa/gopure-propostas-revisao-unica-20261204.md).

- [x] **ATENDIMENTO-COLAGEM-20261128:** URLs de hyperlinks HTML preservadas no editor de canais sem marca link. 15 verificações de colagem, 186 testes de atendimento e build aprovados. Campanhas intactas; sem envio real/publicação/deploy. [QA](docs/qa/gopure-atendimento-colagem-links-20261128.md).

- [x] **CAMPANHAS-LAYOUT-FLUXO-20261127:** Assistente centralizado, relatórios tabulares/detalhados e rótulos Validar contatos/Validar. Todas as listas salvas em Importar CSV preservadas; scripts Vue idênticos à base, 219 testes e build aprovados, navegador sintético conferido. [QA](docs/qa/gopure-campanhas-layout-fluxo-20261127.md). Sem publicação/deploy.

- [x] **CAMPANHAS-LAYOUT-DISPAROS-20261127:** Painel com indicadores coloridos, ações completas em menu e revisão legível sem JSON aberto/rolagem lateral. 219 testes existentes, ESLint e build Vite aprovados; navegador sintético desktop/celular e temas conferidos. [QA](docs/qa/gopure-campanhas-layout-disparos-20261127.md). Somente interface; sem publicação/deploy.

- [x] **CAMPANHAS-LISTAS-CSV-20261126:** Mostrar todas as listas sanitizadas da conta em Importar CSV e reutilizar a selecionada sem novo upload/cópia. [QA](docs/qa/gopure-campanhas-listas-csv-20261126.md). 219 testes frontend e build aprovados; escolha exclusiva entre lista e arquivo. Sem disparos reais/publicação/deploy.

- [x] **CAMPANHAS-ERROS-PT-20261126:** Traduzir erros de relatório por código confirmado, preservar original em detalhes e isolar consulta histórica por conta/caixa. [QA](docs/qa/gopure-campanhas-erros-pt-20261126.md). 232 testes backend, 217 frontend e build aprovados. Sem envio real, publicação ou deploy.

- [x] **CAMPANHAS-CLOUD-20261126:** Remover ritmo manual Cloud API no formulário e agendamento, mantendo demais provedores; ampliar assistente e legibilidade. [QA](docs/qa/gopure-campanhas-layout-cloud-20261126.md). 229 testes backend, 212 frontend, navegador sintético e build aprovados. Sem disparos reais/publicação/deploy.

- [x] **CAMPANHAS-STATUS-20261126:** Excluir campanhas pela coluna do nome; status em português; atualização do relatório; impedir regressão de leitura entre etapas. 226 testes backend, 211 frontend e build aprovados. Sem envios reais, publicação ou deploy. [QA](docs/qa/gopure-campanhas-exclusao-status-20261126.md).

- [x] **CAMPANHAS-FLUXO-20261126:** Simplificar navegação, retirar cadastro prévio obrigatório e filtro do Cadastro Mestre, fixar São Paulo em novas campanhas e reforçar contraste. 217 testes backend, 206 frontend, build e navegador sintético validados; checkpoint local com hooks normais. Sem disparos reais ou deploy. [QA](docs/qa/gopure-campanhas-fluxo-direto-20261126.md).

- [x] **CAMPANHAS-PUBLICO-20261125:** Corrigida perda da seleção manual na primeira criação; base sintética de 511 preserva exatamente quatro na revisão, fila e transporte simulado. 211 exemplos backend, 202 testes frontend e build Vite aprovados localmente. Publicação/CI remota não executadas neste incremento. Sem envios reais ou deploy. [Evidências](docs/qa/jrc-campanhas-publico-manual-20261125.md).

- [x] **CRM-PRODUTOS-20261119:** Corrigir edição de catálogo e oferecer exclusão confirmada, preservando ativação e vínculos. Ver [QA local](docs/qa/gopure-produtos-acoes-20261119.md).

- [x] **CRM-20261119:** Remover ação global duplicada, incluir endereço completo da empresa, bloquear aprovação já solicitada e simplificar envio de propostas; validado somente com dados sintéticos. Ver [QA local](docs/qa/gopure-crm-simplificado-20261119.md); publicação não executada.

- [x] **BOOTSTRAP-01:** Identidade, stack, natureza Brownfield e fontes locais registradas.
- [x] **BOOTSTRAP-02:** Estrutura INIT, domínio, arquitetura e ADR organizados sem apagar conteúdo anterior.

## Como manter

Uma tarefa deve registrar problema, escopo, critério de aceite, evidência/arquivo e limite. Só mover para Concluído com a prova correspondente; não converter publicação de imagem em aceite operacional.

## Incremento 2026-11-16 — Respostas rápidas

- [x] Arquitetura e referência funcional conferidas; base publicada preservada.
- [x] Catálogo com um anexo, aliases contextuais, revisão e confirmação de envio implementados localmente.
- [x] Isolamento, revisão de arquivos e idempotência persistente cobertos por testes locais.
- [x] Validar interface real com backend e dados sintéticos: 23 verificações, incluindo temas, celular, CRUD, `/`, inserção e repetição após perda de resposta HTTP.
- [ ] Executar build de produção e CI completa em ambiente com recursos suficientes, antes de qualquer publicação.
- [ ] Obter autorização específica para push e publicação deste incremento; não realizar deploy automático.

A implementação, testes locais e limitações estão registrados em [docs/qa/gopure-respostas-rapidas-20261116.md](docs/qa/gopure-respostas-rapidas-20261116.md). Sem autorização de publicação ou deploy para este incremento.


- [x] **PROPOSTAS-LAYOUT-20261211:** Remover interface de gratuidade comercial, recolher detalhes comerciais e de faturamento e compactar produtos. Validação local registrada em [QA](docs/qa/gopure-propostas-layout-produtos-20261211.md); sem publicação ou deploy.


- [x] **SERVICEDESK-LAB2-20261215:** Integração do Service Desk da main Lab2 concluída e validada funcionalmente no ambiente local, com portal, arquivos protegidos, pesquisas, permissões e correção de deadlock. Campanhas/propostas preservadas. Lint corrigido; envio desta branch, CI e imagem autorizados em 2026-12-15, ainda em execução. Sem deploy. [QA](docs/qa/gopure-service-desk-lab2-20261215.md).

- [x] **SERVICEDESK-TECNICO-20261216:** Concessão explícita de uma unidade para conta técnica, mantendo perfil de agente e identidade global. Implementação e 25 exemplos locais aprovados em branch isolada; CI e imagem em andamento. Sem deploy. [QA](docs/qa/gopure-service-desk-acesso-tecnico-20261216.md).

- [x] **SERVICEDESK-PARIDADE-20261217:** Atualizações publicadas Lab2 integradas e comparação de telas/perfis/portal concluída; correções adicionais de rótulo e capacidade de conhecimento validadas. CI final e imagem consolidada autorizadas em andamento. [QA](docs/qa/gopure-service-desk-paridade-lab2-20261217.md). Sem deploy.

- [ ] **CAMPANHAS-EXCEL-META** — Importação XLSX com variáveis por destinatário, editor em português e prévia por contato implementados localmente. 219 testes da suíte de interface e uma simulação local de troca de destinatário passaram. Pendente validação Rails e de integração. Sem envio ou deploy.

- [x] NICO por sequência de WhatsApp Cloud com adesão explícita do administrador, respostas limitadas à oferta e atendimento humano para exceções. [Decisão e testes](docs/adr/0023-nico-sequencias.md). Sem ativação em produção.

- [x] WhatsApp templates: restore four InboxPolicy permissions and check routed actions. Verified 23 policy/request examples, campaign and send regressions, Chrome with 17 synthetic templates and 7 teams (mock provider).
- [x] NICO: fontes administrativas por conta, revisão, substituição com histórico, expiração e exclusão. Respostas públicas separadas para campanhas. Testes isolados, sem deploy.

### 23/12/2026 — Recusa de promoções no WhatsApp
- Campanhas individuais e testes com referência agora registram bloqueio por conta sem NICO. Sequências preservam o histórico. A fila revalida o bloqueio antes do envio.
- Regressão local com provedor simulado (303 exemplos), rodada focada (7 exemplos) e RuboCop em cinco arquivos sem falhas. Sem deploy ou disparo real.
