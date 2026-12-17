# GoPure — comparação completa do Service Desk com Lab2 — 2026-12-17

## Referências e escopo

Base publicada GoPure: `03079bf1a69d285d9a68153a9d50acf050fe6bbd`. Referência publicada Lab2: `b08825272990fbef5220c5f9917935b9363cd87a`. Foram inventariadas 236 branches e conferidas cinco imagens publicadas, incluindo a posterior `d55c271196efe05aa77fed2a58deea6ad6c37e95`. As posteriores mantêm o mesmo incremento do Service Desk. Não foi importado trabalho independente de Bemtevi, Control Desk, Meet ou Cultura.

Inventário de 1.029 caminhos relacionados: 850 idênticos, 82 diferentes, 12 exclusivos GoPure e 85 exclusivos Lab2. As diferenças incluem documentação histórica e formatação, não representam 82 funcionalidades ausentes. Na revisão sintática de 58 arquivos JS/Vue, 48 são equivalentes após normalização; os demais contêm atributos equivalentes, testes ou adaptações GoPure preservadas.

## Diferenças aplicáveis corrigidas

| Área | Correção | Prova local |
| --- | --- | --- |
| Visão Geral | Indicadores de atenção abrem lista local, filtros vigentes, dez por página, acesso ao chamado e fechar | Testes de apresentação e carregamento; comparação no navegador aprovada |
| Visão Geral | Troca de filtro cancela e descarta resposta antiga | Teste de resposta atrasada |
| SLA | Cartões compactos, horas/minutos úteis, sete registros e expansão | Testes de apresentação |
| Consultas | attention permitido explicitamente, ciclo vigente, deduplicação e escopo nativo | Cinco exemplos HTTP e regressões de consultas |
| Acesso | Inscrição futura e concessão técnica mantidas, sem promoção de agente | Suíte anterior de 85 exemplos e regressão atual |

## Diferenças intencionais preservadas

- Identidade/navegação GoPure fora do módulo; campanhas e propostas byte a byte preservadas neste incremento.
- Traduções do portal disponíveis no módulo e eventos de confirmação/revogação de destinatário.
- Correção GoPure de lock do portal, integração nativa de pesquisas com NICO e autoridade técnica explícita.
- Adaptadores de Migration Center, migration específica Bemtevi e presenter da evolução independente do NICO Lab2 excluídos. O presenter humano compartilhado já é idêntico; a arquitetura NICO GoPure recebe testes de regressão.

## Evidência atual e limites

Doze arquivos Lab2 integrados seletivamente, mais regressões de API/interface. Red inicial comprovou ausência das duas mudanças; depois 29 testes de interface e 69 exemplos de consultas/permissões/backend passaram. RuboCop dos quatro arquivos Ruby novos/refatorados: zero infrações. ESLint: zero erros; avisos preexistentes não bloqueantes.

A compilação local simultânea foi interrompida por falta de memória, sem resultado de aprovação. A compilação completa deve ser obtida da CI. A CI do incremento `fef88eff33b4d7eeb2a0a09aa50b075dd7174ffa` passou: 1.278 testes frontend, 262 contratos, compilação completa, 685 exemplos de serviços/modelos/políticas, 971 de requisições/jobs/dependências, cinco de concorrência e três de NICO. O SHA final ainda exige nova CI e o workflow habitual antes da publicação. Nenhuma imagem intermediária publicada; nenhum deploy ou alteração em produção.

A matriz de navegador está registrada abaixo. Os assets Lab2 usados serão os extraídos da camada verificada da imagem publicada, com o backend sintético GoPure compatível; regras de backend são verificadas separadamente em Rails.


## Comparação no navegador com dados sintéticos

Referência: assets exatos da imagem publicada Lab2 em `b0882527`; candidata: artefato frontend 17133354199 da CI 50089296581, SHA256 `86989b60b5347f00ed745b94cdfa981db9f82e07bc9312a6edc31cf4ff91d9e5`. O backend sintético compatível foi o GoPure com os arquivos Rails do incremento; não foi consultada a produção Lab2. Mesmos perfis, unidade, filtros e viewport desktop do navegador nas duas interfaces. A identidade visual externa GoPure permanece própria.

Base sintética: 36 chamados (24 ativos sem responsável, 12 resolvidos), 48 relógios vencidos, três perfis operacionais (administrador, agente e SuperAdmin como agente), uma empresa/contato, fila, serviço, tarefa, aprovação, incidente, problema, mudança e ativo. Somente rede local e banco de teste, sem worker de envio. O portal criou posteriormente o chamado 37, exclusivamente nessa base.

| Tela / rota relativa | Verificação e resultado |
| --- | --- |
| Visão Geral | Conteúdo e indicadores equivalentes. 48 prazos retornam 24 chamados únicos. Listas locais de dez, segunda página 11–20, fechar e filtro futuro com zero resultados conferidos. Trocar o filtro remove a lista antiga. |
| Chamados | Mesmas colunas, ações e 20 linhas na página para os 24 ativos. |
| Minha fila | Estado vazio equivalente no recorte sem atribuições do administrador. |
| Novo chamado | Modal e seis campos equivalentes; responsável, serviço, anexos e revisão preservados. |
| Detalhe do chamado | Atendimento, Detalhes, Conversas, Notas internas, Tarefas, Arquivos, SLA, Histórico e Solução conferidos. Mesma nota/tarefa e regras de visibilidade. |
| Edição do chamado | Formulário e classificação inspecionados; gravações e cancelamento continuam cobertos pela suíte. Nenhuma alteração comercial ou em campanhas. |
| Filas | Seleção explícita de unidade; mesma fila, filtros e edição disponível. |
| Responsáveis | Três vínculos equivalentes, disponibilidade inicial indisponível, capacidade/carga, filtros e ações. A concessão não torna o agente disponível automaticamente. |
| SLA | Cartões compactos, médias em horas/minutos úteis, mesmo valor observado e sete datas; expansão mostra doze. API em segundos, CSV em minutos sem alteração. |
| Políticas | Mesma política publicada versão 1 após seleção explícita da unidade; editor/publicação continuam protegidos. |
| Catálogo | Mesmo serviço autorizado e filtros por unidade; novo/editar mantidos. |
| Conhecimento | Encontrada capacidade ausente na projeção do contexto, embora endpoint/tela já existissem. Corrigida reutilizando autorização nativa. Com help_center habilitado somente na fixture, o artigo público apareceu em ambas as interfaces. Sem habilitação ou publicação em produção. |
| Tarefas | Mesma tarefa, estado, visibilidade, paginação e abertura de detalhe. |
| Aprovações | Mesma solicitação pendente, prazo e ação de detalhe. |
| Incidentes | Mesmo incidente, contagens, distribuição, lista, filtros e Kanban. |
| Problemas | Mesmo registro, situação, filtros e paginação. |
| Mudanças | Mesmo registro solicitado, histórico e ações protegidas. Nenhuma execução externa. |
| Ativos | Mesmo equipamento, categorias, filtros, colunas e opções de importação/exportação. GoPure preserva o texto completo de paginação, ausente na referência. |
| Contratos | Mesmo estado vazio autorizado; cadastro externo não inventado. |
| Automações | Mesma política e configurações nativas/versionadas; sem ativar automações. |
| Pesquisas | Filtros, evolução CSAT, distribuição, serviços, respostas e estado sem amostra equivalentes. Compatibilidade NICO preservada e testada no backend. |
| Relatórios | Mesma central e agrupamentos gerencial, atendimento, patrimônio, exportações, contratos e modelos. Exportações com autorização própria mantidas. |
| Configurações | Mesmos atalhos de estrutura, status, prioridades, categorias, tipos, filas, responsáveis, catálogo, SLA, automações e notificações. |
| Prioridades / categorias / status | Unidade explícita, registros reais sintéticos, ativação e editar equivalentes. |
| Tipos de chamado | Estado vazio equivalente e criação disponível na unidade selecionada. |
| Unidades / operadoras | Mesmos registros e pré-visualização, sem concessão operacional implícita. |
| Estrutura | Operadoras, unidades e seleção de vínculos conferidas com administrador nativo. JRC Admin agente não tem menu estrutural e recebe acesso negado na URL direta. |
| Portal: login / início / lista | Mesmo fluxo nativo e contexto da empresa. Os 36 chamados internos não aparecem ao solicitante. Idioma português validado pela preferência nativa do usuário. |
| Portal: abertura / revisão | Mesmo serviço e formulário. Cadastro incompleto foi corretamente recusado; após completar somente a fixture, revisão e abertura geraram o protocolo 37. |
| Portal: detalhe | Descrição, conversa pública, solicitante, prazos e anexos equivalentes; prazos/anexos não publicados permanecem vazios. |
| Portal: perfil / conhecimento | Mesmo cadastro mestre somente leitura e estado de conhecimento vazio no recorte/idioma publicado. Sessões fictícias encerradas. |

## Correções adicionais e diferenças mantidas

O navegador encontrou `CRM.SETTINGS_LAYOUT.fields.TITLE` no detalhe GoPure. A classificação adicional agora usa uma chave própria do Service Desk, em inglês/português, sem editar o CRM. A regressão falhou com a chave bruta antes da correção e passou depois (dez testes de apresentação). O incremento inclui dois testes adicionais da capacidade de conhecimento: nove exemplos aprovados, com feature desabilitada e revogação. RuboCop de consulta/projeção/teste sem infrações; ESLint sem erros. A extração dos predicados de pesquisas/automações elimina a complexidade de lint sem alterar suas condições.

Os dois eventos extras de confirmação/revogação de destinatário no histórico da GoPure são intencionais. O NICO próprio, a correção de locks do portal, os grants técnicos, os perfis e o acesso automático foram preservados. O JRC Admin agente entrou no módulo, viu seu recorte vazio de chamados e permaneceu sem administração estrutural. Não houve promoção para administrador.

A verificação do rótulo corrigido usou o componente real com dicionário exclusivo do módulo; o frontend final será novamente compilado na CI do SHA final. A publicação permanece condicionada à CI final e ao workflow habitual. Procedimento posterior de ativação: [acesso automático](../operations/gopure-service-desk-acesso-automatico-20261217.md).

## Limites e incidentes de QA

A comparação manual cobre as rotas e abas descritas; não representa uma execução manual de todas as combinações de edição, scanners, anexos, integrações externas ou dispositivos móveis. As suítes de frontend/backend cobrem essas regras. Não houve envio real, varredura de arquivo real de cliente, mudança em produção ou deploy. Contratos e pesquisas vazios não foram preenchidos com dados de outra empresa.

A tentativa de compilação local e as primeiras preparações de navegador sofreram com memória/disco. Resultados interrompidos não foram contados como aprovação. O Docker local parou por falta de espaço; foi recuperado sem apagar repositórios ou dados de clientes. A base volátil de QA foi recriada; a comparação passou a usar um volume Linux e assets compilados da CI. Uma cópia temporária incompleta gerou erros de JavaScript apenas na referência local; os assets foram repostos e tiveram checksums conferidos antes da comparação. Logs/ZIPs temporários reproduzíveis foram removidos, sem descartar código ou evidências textuais.

Campanhas, propostas, histórico/PDF/links, migrations/schema, Compose, Dockerfiles e workflow habitual de publicação continuam sem diferenças em relação à última imagem publicada. O único workflow alterado é a CI complementar do Service Desk, para cobrir os novos serviços e lint. Nenhuma migration nova é necessária sobre a imagem GoPure `03079bf1a69d`.
