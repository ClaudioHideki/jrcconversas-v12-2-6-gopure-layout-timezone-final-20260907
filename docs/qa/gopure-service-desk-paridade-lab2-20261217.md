# GoPure — comparação completa do Service Desk com Lab2 — 2026-12-17

## Referências e escopo

Base publicada GoPure: `03079bf1a69d285d9a68153a9d50acf050fe6bbd`. Referência publicada Lab2: `b08825272990fbef5220c5f9917935b9363cd87a`. Foram inventariadas 236 branches e conferidas cinco imagens publicadas, incluindo a posterior `d55c271196efe05aa77fed2a58deea6ad6c37e95`. As posteriores mantêm o mesmo incremento do Service Desk. Não foi importado trabalho independente de Bemtevi, Control Desk, Meet ou Cultura.

Inventário de 1.029 caminhos relacionados: 850 idênticos, 82 diferentes, 12 exclusivos GoPure e 85 exclusivos Lab2. As diferenças incluem documentação histórica e formatação, não representam 82 funcionalidades ausentes. Na revisão sintática de 58 arquivos JS/Vue, 48 são equivalentes após normalização; os demais contêm atributos equivalentes, testes ou adaptações GoPure preservadas.

## Diferenças aplicáveis corrigidas

| Área | Correção | Prova local |
| --- | --- | --- |
| Visão Geral | Indicadores de atenção abrem lista local, filtros vigentes, dez por página, acesso ao chamado e fechar | Testes de apresentação e carregamento; comparação visual pendente |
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

A compilação local simultânea foi interrompida por falta de memória, sem resultado de aprovação. A compilação completa deve ser obtida da CI. Validação de navegador, concorrência completa, regressões e publicação ainda pendentes nesta revisão do documento. Nenhuma imagem intermediária publicada; nenhum deploy ou alteração em produção.

A matriz por tela e os resultados finais serão registrados após a validação no navegador. Os assets Lab2 usados serão os extraídos da camada verificada da imagem publicada, com o backend sintético GoPure compatível; regras de backend são verificadas separadamente em Rails.
