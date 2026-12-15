# 0018 — Integração seletiva do Service Desk do Lab2

Data: 2026-12-15. Estado: implementada; validação funcional local concluída, com lint corrigido e liberação autorizada registrada em QA.

## Origem e base

Origem: ClaudioHideki/jrc-conversas-lab2, main, commit 1acf551d1f357ee8a02422647390b4fc7cededd7.
Destino: GoPure f5f4ac0f36bcd5f745b6b01613ff30c3a9e587ae.
Branch isolada: codex/gopure-service-desk-lab2-20261215.

## Decisão

Atualizar os componentes próprios do Service Desk e trazer seu portal de solicitantes. Incorporar apenas as dependências necessárias de contatos/segmentos, pesquisas, proteção de arquivos e relatórios. Não mesclar o repositório Lab2 inteiro nem suas branches ainda não integradas.

Preservar navegação GoPure, campanhas, proposta única/histórico, link manual, template auditing, versões e sincronização Meta, runtime Ruby e configurações de contas. Os hooks compartilhados novos ficam limitados a autorização de anexos, identidade de resposta e idempotência de notificações do Service Desk. A projeção de status de mensagens é de leitura; não ativa callbacks novos de envio do Broker. Respostas usam o WebhookJob/Trigger nativo da GoPure, e um ACK do callback não é tratado como entrega confirmada.

Exportações XLSX/PDF exigem caxlsx/prawn; resolver o lock mantendo as demais dependências tanto quanto possível. Prawn/ttfunk requer BigDecimal 3.x; incluir regressões comerciais na validação.

A proteção de arquivos importados consome somente modelos/mapeamentos de origem; não incorporar interface, jobs de importação ou dados do Centro de Migração. Não copiar dados, credenciais, catálogos publicados ou configurações de outros clientes. Os catálogos de interface já traduzidos do próprio Service Desk são recursos do módulo e foram importados da mesma revisão; novas strings desta integração têm fonte em inglês. Os demais textos comerciais são preservados. A migration específica que habilita pesquisas para uma unidade JRC não entra na GoPure. Seu teste usa uma política sintética local, sem executar a ativação do outro cliente. As configurações de carteira/retirada de analistas não são importadas; o filtro de pesquisas mantém o contrato nativo da GoPure.

## Validação e liberação

Migrations e testes exclusivamente com dados sintéticos, PostgreSQL/Redis em rede Docker interna e sem portas publicadas. Relatórios, permissões/isolamento, portal, SLA, anexos e regressões GoPure devem ser validados antes de declarar o incremento pronto.

Sem autorização nesta solicitação para deploy, execução de migrations em produção ou envio real. Registrar o resultado final em [QA](../qa/gopure-service-desk-lab2-20261215.md).

## Complemento de liberação — 2026-12-15

O usuário autorizou corrigir o lint, enviar a branch isolada, executar a CI completa e publicar uma nova imagem GoPure se tudo passar, sem deploy. Um workflow complementar valida o Service Desk, portal, anexos, migrations e concorrência; o workflow habitual de build/publicação é preservado. A publicação usa tag nova ligada ao commit, sem alterar latest, main ou Docker Compose.

## Compatibilidade das pesquisas com o NICO nativo

A CI habitual GoPure encontrou cinco regressões na leitura das pesquisas R15/NPS pelo NICO: o encerramento importado adiava a decisão que o NICO nativo já consumia. A seleção de política foi extraída sem efeitos de envio. Quando a política selecionada é nativa/legada, sua decisão idempotente fica disponível antes da captura NICO, preservando o contrato GoPure. Modelos gerenciados e pesquisas automáticas mantêm fila e recuperação durável.

Se um modelo de encerramento gerenciado também está publicado para o escopo, a resolução não cria antecipadamente uma pesquisa legada; a seleção ocorre no encerramento real. O mesmo motor, contexto de execução, ciclo e autorização continuam valendo. Uma regressão de coexistência cobre a ausência de duplicação e a definição efetivamente selecionada. As campanhas e propostas permanecem sem alterações.
