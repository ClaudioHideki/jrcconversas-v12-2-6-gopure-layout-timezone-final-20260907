# QA — Service Desk Lab2 na GoPure

Estado: implementação e validação funcional local concluídas; preparação de CI e publicação autorizadas pelo usuário em 2026-12-15. Implantação não autorizada.

## Origem e escopo

Branch `codex/gopure-service-desk-lab2-20261215`, base GoPure `f5f4ac0f36bcd5f745b6b01613ff30c3a9e587ae`, origem Lab2 main `1acf551d1f357ee8a02422647390b4fc7cededd7`. Chamados, catálogo, filas/atribuição, SLA/OLA, incidentes/problemas, ativos/categorias/importação, portal, relatórios/exportação, comunicação, pesquisas e permissões. Limites em [ADR 0018](../adr/0018-integrar-service-desk-lab2.md).

## Resultados e correções

| Validação | Resultado local |
| --- | --- |
| Interface completa do Service Desk | 98 arquivos, 1.186 testes aprovados |
| Regressões GoPure de campanhas, propostas e atendimento | 26 arquivos, 219 testes aprovados |
| Portal e cadastro mestre | 6 arquivos, 39 testes aprovados |
| Adaptadores, histórico e identidade de resposta | 10 arquivos, 103 testes aprovados |
| Anexos autenticados do widget | 3 arquivos, 39 testes aprovados |
| Contratos Node | 262 testes aprovados, sem pendências |
| Compilação final Vite | Aprovada em 3min26s, após o último ajuste de permissão/rótulo |
| Serviços, modelos e políticas do escopo | Rodada ampla de 626 exemplos; 17 falhas corrigidas e 2 casos optativos executados nas revalidações abaixo |
| Requisições e adaptadores do escopo | Rodada ampla de 649 exemplos; 10 falhas tratadas e o caso MFA optativo executado nas revalidações abaixo |
| Regressões nativas compartilhadas | 434 exemplos; divergência de fixture corrigida e 3 casos NICO optativos aprovados separadamente |
| Revalidação de dependências e operações | 35 exemplos aprovados; operações/cadastro/scan: 33 aprovados |
| Concorrência, anexos e envio nativo | 18 exemplos aprovados, sem pendências, com conexões PostgreSQL independentes |
| Regras operacionais e primeira resposta concorrente | 92 exemplos aprovados, sem pendências |
| Portal, MFA, pesquisas, cadastro e scan | 74 exemplos: 71 aprovados; as 3 expectativas de rejeição pública foram corrigidas para o runner nativo e aprovadas na rodada seguinte |
| Pesquisas, exportação, perfis e dashboard | 70 exemplos: 69 aprovados; a expectativa de HTTP 404 do dashboard foi confirmada em 4 exemplos aprovados com o middleware nativo de respostas habilitado |
| NICO em banco sintético explicitamente permitido | 3 exemplos aprovados, sem pendências |
| Sintaxe Ruby | 445 arquivos aprovados |
| Carregamento Rails | `zeitwerk:check` aprovado |
| Estrutura | 25 migrations aplicadas em banco sintético; schema final carregado novamente em banco vazio |
| Integridade | `git diff --check` aprovado; comparações de preservação aprovadas |

Os números são rodadas com sobreposição e não devem ser somados como testes únicos. As falhas funcionais encontradas nas rodadas amplas estão resolvidas e os arquivos afetados foram revalidados; não foi repetida desnecessariamente toda a base após cada correção.

- Corrigida a ordem de locks na abertura simultânea pelo portal: Account é bloqueada antes da unidade e antes dos callbacks nativos. O teste que reproduzia o deadlock passou com conexões independentes.
- Anexos protegidos de respostas abertas pelo atendimento nativo também passam pela análise antes do transporte. Contaminação, falha do scanner ou falta de permissão continuam bloqueando o envio/download.
- Portal impede acesso ao shell operacional por solicitante sem vínculo operacional, mantém CSRF e exige a autenticação/MFA nativa. Os testes MFA usaram somente chaves sintéticas.
- Metadados parciais de estabelecimento retornam validação 422, sem criar empresa incompleta; cadastro válido preserva número, bairro, cidade, estado, CEP e demais campos GoPure.
- Pesquisas gerenciadas não podem ser alteradas pela administração legada. Exportação tem permissão independente, rechecagem de acesso, auditoria e recorte vigente por conta/unidade/equipe. Revogação, consentimento e expiração continuam impedindo respostas públicas.
- Fixtures importadas foram alinhadas ao fechamento obrigatório, à propagação de exceções do runner nativo e ao isolamento das contagens por conta. A referência original ao arquivo de teste foi mantida durante a análise antivírus para impedir remoção prematura por GC.
- Dois eventos de confirmação/revogação de destinatário foram incluídos no contrato e nos rótulos do histórico da interface.

## Preservação e qualidade

Comparação com a base confirmou campanhas e propostas sem alterações; Docker Compose, Dockerfiles, workflows e flags padrão preservados. Métodos GoPure de sincronização/envio de templates Meta preservados. Endereço completo, identidade visual, histórico/revisões e link manual permanecem. Nenhuma credencial, catálogo publicado, grant ou configuração de outro cliente foi importado. A migration que ativa pesquisas em uma unidade específica JRC foi excluída.

As 33 ocorrências Ruby apontadas na revisão foram corrigidas por extração de responsabilidades e ajustes de estilo, preservando transações, allowlists e ordem das verificações. RuboCop passou nos oito arquivos dos adaptadores e concern. ESLint foi aplicado aos 305 arquivos frontend integrados, com correções de formatação e das regras de loops/guards, sem desabilitar regras. Permanecem avisos não bloqueantes de texto/estilo do módulo importado. A compilação mantém avisos de tamanho de chunks, browserslist e asset de marca resolvido em runtime.

## Ambiente e rastreabilidade

Logs completos das rodadas e JSONL de falhas/resultados estão em `.codex/qa`, ignorados pelo Git. PostgreSQL/Redis Docker foram isolados em rede interna sem portas publicadas; WebMock e transportes simulados impediram mensagens reais. Um esgotamento do disco local interrompeu rodadas anteriores: esses resultados não foram contabilizados como aprovação. Após recuperação, as validações afetadas foram repetidas; o PostgreSQL sintético passou a usar tmpfs. A compilação recursiva no runner de dashboard foi interrompida e substituída por assets pré-compilados com autobuild desabilitado somente na QA.

## Limites e próximos gates

O usuário autorizou commit, push desta branch, CI completa e publicação de nova tag GHCR se a CI passar. Deploy e alteração de ambiente de cliente continuam fora do escopo. Nenhum banco de cliente ou mensagem real é usado na validação. Configuração operacional, scanner, storage privado, migrations e permissões precisam ser aplicados apenas em atualização autorizada, conforme [instalação futura](../operations/gopure-service-desk-lab2-20261215.md). O resultado da publicação será registrado após confirmação do GHCR.

A integração cobre a main Lab2 fixada acima; branches Lab2 ainda separadas, inclusive Control Desk, não fazem parte desta versão. Homologação com provedores e usuários reais não foi executada. O workflow complementar `service-desk-ci.yml` cobre backend, migrations, frontend, contratos, build e concorrência; os workflows habituais de publicação continuam preservados. A aprovação local funcional não substitui CI nem aceite operacional.

## Revalidação após correção do lint

- 262 contratos novamente aprovados.
- 34 testes de navegação, guards e acesso novamente aprovados.
- Regressões de cadastro, pesquisas, concorrência de portal e envio nativo: 161 exemplos, com 160 aprovados e uma fixture corrigida/revalidada em 5 exemplos aprovados. O GET JSON da fixture mutava o mesmo hash de headers e afetava o POST seguinte; a duplicação do hash evita esse efeito sem alterar o produto.
- Envio NICO após refatoração: 3 exemplos aprovados em banco independente.
- Ações de pesquisa foram isoladas em concern, com as mesmas rotas e verificações; o cadastro mantém endereço completo e auditoria.
- Publicação pelo workflow habitual `build-ghcr.yml`, com `publish=true`, somente depois da CI complementar. Tag exclusiva com SHA; nenhuma alteração em latest, Compose, main ou deploy.

A CI usa bancos separados para serviços com fixtures persistidas, requisições transacionais, concorrência HTTP e NICO. Isso mantém o mesmo isolamento usado nas rodadas locais e impede que uma suíte interfira nas contagens de outra.

Na primeira CI remota, 1.273 de 1.274 testes frontend passaram; a verificação de paridade identificou os dois eventos de destinatário sem rótulos pt_BR. Os rótulos foram completados para manter o histórico em português, conforme a interface GoPure; nenhuma expectativa foi removida. Nova CI exigida antes da publicação.

A segunda CI aprovou frontend, compilação, concorrência, NICO, lint Ruby e migrations. O backend interrompeu no carregamento de um caminho de testes inexistente no checkout GoPure; a lista da CI foi corrigida e todos os caminhos/globs foram conferidos antes da próxima execução.

A terceira CI aprovou 664 de 665 exemplos de serviços/modelos/políticas. Uma expectativa herdada contava decisões de pesquisa de todas as contas, incluindo fixtures persistidas da concorrência. A contagem foi delimitada à conta do cenário, preservando as verificações de automação desativada e ausência de novos envios.

As requisições e o carregamento Rails usam condições independentes da suíte de serviços após a migration sintética bem-sucedida, para coletar todos os resultados em uma rodada. Uma falha continua reprovando o job; nenhum continue-on-error foi introduzido.

## Integração NICO verificada pela CI habitual

A CI completa do Service Desk `49640286873` passou: 665 exemplos de serviços/modelos/políticas, 872 de requisições/adaptadores, frontend completo, compilação, migrations, concorrência e NICO. O workflow habitual `49643545214` foi então disparado com publicação autorizada, mas bloqueou a imagem após 1.785 exemplos de backend, com cinco falhas na evidência de pesquisas NICO. A imagem não chegou a ser construída/publicada.

A ponte de políticas nativas foi corrigida conforme o complemento da ADR 0018. Os novos modelos continuam assíncronos, inclusive com uma política legada coexistindo no mesmo escopo. Os três arquivos de regressão NICO afetados foram incluídos também na CI complementar para antecipar essa checagem. A próxima revisão exige nova aprovação das duas CIs antes da publicação.

Revalidação local da ponte NICO: 72 exemplos aprovados, sem pendências, incluindo os cinco cenários que reprovaram a CI habitual, os modelos gerenciados e as pesquisas automáticas. Após a extração final dos predicados de estilo, o cenário de coexistência foi novamente aprovado. Nenhuma ocorrência de lint nas linhas alteradas; as ocorrências preexistentes do módulo importado permanecem fora dessa correção.
