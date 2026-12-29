<!-- jrc-operational-init:v1 -->
# Roadmap operacional — JRC Conversas GoPure

Referência inicial: INIT solicitado pelo usuário em 2026-11-13. É uma trilha documental Brownfield, não uma declaração de conclusão do produto.

## Fase 1: Fundação e alinhamento de contexto

- [x] Identificar o projeto e preservar as regras existentes em AGENTS.md.
- [x] Organizar o domínio em docs/domain/ e a arquitetura em docs/architecture/.
- [x] Configurar o pipeline documental de tarefas em TASKS.md e o registro ADR.
- [ ] Revisar os mapas iniciais com os responsáveis do projeto e manter as fontes atualizadas.

## Fase 2: Operação e desenvolvimento ativo

- [ ] Homologar envio de texto e imagem somente com o escopo de teste autorizado da GoPure.
- [ ] Reconciliar correções genéricas do LAB2 preservando layout e timezone específicos.
- [ ] Registrar critério de aceite, teste pertinente e evidência de cada alteração funcional autorizada.

## Fase 3: Estabilização e manutenção

- Liberação explícita de link para envio manual após aprovações, sem mensagem fictícia nem bypass de validade. [ADR 0016](docs/adr/0016-propostas-link-para-envio-manual.md).

- Proposta única por linhagem na lista, histórico de revisões e proteção contra outro pedido na conversão. [ADR 0015](docs/adr/0015-proposta-unica-com-revisoes.md).

- Atendimento: preservar URLs completas ao colar hyperlinks em canais sem marca link, mantendo campanhas intactas. [ADR 0014](docs/adr/0014-atendimento-colagem-links-completos.md).

- Central de Saúde do WhatsApp com diagnóstico por número e template, alertas e histórico por consulta. [Escopo e validação local](TASKS.md).
- Assistente centralizado, rótulos Validar contatos/Validar e relatórios tabulares, mantendo lógica e listas importadas. [ADR 0013](docs/adr/0013-campanhas-layout-assistente-relatorios.md).

- Painel de disparos com ações completas em menu e aprovação legível, preservando o fluxo validado. [ADR 0012](docs/adr/0012-campanhas-layout-disparos-aprovacao.md).

- Reutilizar listas sanitizadas diretamente na importação CSV do assistente. [ADR 0011](docs/adr/0011-campanhas-listas-na-importacao-csv.md).

- Explicações de erros em português com código e evidência original preservados. [ADR 0010](docs/adr/0010-campanhas-erros-traduzidos.md).

- Ritmo específico Cloud API e assistente em largura disponível. [ADR 0009](docs/adr/0009-campanhas-cloud-ritmo-layout.md).

- Exclusão visível e atualização de recibos de leitura sem inferir eventos do provedor. [ADR 0008](docs/adr/0008-campanhas-exclusao-relatorio-leitura.md).

- Fluxo direto de campanhas, São Paulo para novas campanhas e contraste de textos/gráficos, preservando recusas e seleção aprovada. [ADR 0007](docs/adr/0007-campanhas-fluxo-direto-e-legibilidade.md).

- Correção crítica de público manual de campanhas: separar remetente de origem e confirmar a seleção na aprovação/execução. [ADR 0006](docs/adr/0006-campanhas-selecao-manual-confirmada.md).

- [ ] Documentar casos de borda comprovados e dependências operacionais.
- [ ] Otimizar rotinas repetitivas somente após medir a necessidade.
- [ ] Revisar proveniência, isolamento e versões a cada candidata de release.

Veja [TASKS.md](TASKS.md). Roadmaps e planos anteriores continuam válidos no seu escopo.

## Incremento 2026-11-25 — JRC Campanhas

Templates oficiais com mídias retidas por conta, exemplos automáticos, idempotência e rastreamento de testes Meta, fuso IANA e consistência de público/consentimentos. Evolução genérica, sem dados fixos da GoPure. Candidata de CI não representa homologação externa, publicação ou deploy. Ver [ADR 0005](docs/adr/0005-campanhas-meta-midia-timezone.md).

## Incremento de atendimento — 2026-11-16

Respostas rápidas com anexos e contexto adicionadas à trilha de evolução. Implementação e testes locais têm evidências próprias; CI, build completo, publicação e aceite com provedores continuam sendo etapas separadas. Referência: [ADR 0002](docs/adr/0002-respostas-rapidas-contextuais.md).

## Incremento 2026-11-19 — Cadastro e envio no CRM

- [x] Validar cadastro completo de endereço, solicitação única de aprovação e diálogo compacto de envio, preservando canais e histórico nativos.

Evidências locais deste incremento: [QA CRM simplificado](docs/qa/gopure-crm-simplificado-20261119.md).

## Incremento 2026-11-19 — Ações de produtos

- [x] Corrigir edição reativa, exclusão confirmada e mensagens de vínculos protegidos. [Evidências locais](docs/qa/gopure-produtos-acoes-20261119.md).


## Incremento 2026-12-11 — Layout de produtos das propostas

- [x] Detalhes recolhidos e produtos compactos, preservando lógica e campanhas. [QA local](docs/qa/gopure-propostas-layout-produtos-20261211.md).


## Incremento 2026-12-15 — Service Desk Lab2

- [x] Integração seletiva e validação funcional local concluídas, com dependências, isolamento e regressões GoPure. Lint corrigido; CI e publicação autorizadas em 2026-12-15. Aceite operacional permanece separado. [ADR 0018](docs/adr/0018-integrar-service-desk-lab2.md).

## Incremento 2026-12-16 — Acesso técnico ao Service Desk

Concessão explícita por unidade, sem alterar perfil ou identidade da conta técnica. [ADR 0019](docs/adr/0019-service-desk-acesso-tecnico-explicito.md). Validação e nova imagem em andamento; sem deploy automático.

## Incremento 2026-12-17 — Acesso automático ao Service Desk

Automatizar a inscrição na unidade autorizada para novos usuários confirmados, mantendo os perfis existentes e a revogação. Opt-in por conta, sem concessão global. Base na imagem técnica já publicada em 2026-12-16. [ADR 0020](docs/adr/0020-service-desk-acesso-automatico.md). Sem alteração de campanhas/propostas ou deploy automático.

## Consolidação 2026-12-17 — Service Desk publicado Lab2

Atualização seletiva de Visão Geral/SLA, auditoria das demais telas e acesso automático preservado. [ADR 0021](docs/adr/0021-service-desk-paridade-lab2.md). Validações finais e publicação em andamento, sem deploy.

## Sequências de campanhas

Implementação local do [calendário de ofertas e respostas automáticas](docs/adr/0022-sequencias-de-campanhas.md). A homologação com uma caixa real e a publicação permanecem fora desta etapa.

## Relatórios de campanhas

A consulta de destinatários do WhatsApp passou da Central de Saúde para Relatórios, junto ao desempenho das campanhas. Validação local com dados sintéticos registrada em [TASKS.md](TASKS.md).
