# QA — GoPure Service Desk, acesso automático — 2026-12-17

Base: `03079bf1a69d285d9a68153a9d50acf050fe6bbd`, imagem publicada e verificada em 2026-12-16. Branch isolada: `codex/gopure-service-desk-auto-access-20261217`.

Critério de aceite: novos usuários nativos da conta configurada recebem o vínculo da unidade escolhida após confirmação do cadastro, sem promoção ou cópia de capacidades. Agentes comuns/técnicos e administradores preservam seus perfis; perfis personalizados restritivos continuam restritos. Vínculos revogados e outras contas permanecem preservados.

Regressão inicial confirmou `NameError` para o serviço ainda inexistente. Primeira implementação passou 16 exemplos. Rodada ampliada identificou uma duplicação exclusivamente na fixture de administrador: o próprio teste tentava criar agente e administrador para o mesmo User/Account. A fixture foi corrigida para avaliar a identidade já criada.

Rodada ampliada: 85 exemplos, zero falhas, com oito exemplos MFA inicialmente pendentes por ausência de chaves locais. Esses oito foram executados separadamente com chaves sintéticas: oito exemplos, zero falhas. A rodada inclui os testes nativos de User/AccountUser, concessão técnica anterior, API estrutural e as duas concorrências reais novas.

Comando final de ativação: um exemplo sintético aprovado, executando o comando real duas vezes para doze perfis equivalentes à produção; nenhuma duplicação de recibos, alteração de perfil ou identidade. O próximo agente confirmado foi vinculado automaticamente. Zeitwerk aprovado. RuboCop dos cinco arquivos novos de produção e três specs novos: oito arquivos, zero infrações. Evidências locais ignoradas em `.codex/qa/`; CI e publicação ainda pendentes.

Cobertura nova: autorização explícita da política, isolamento de conta/unidade, confirmação de convite, perfis, capacidades dinâmicas, origem do recibo, jobs duplicados, suspensão da feature/política, unidade/operadora inativas, exclusão de vínculo e concorrência PostgreSQL com revogação.

A revisão adicional reproduziu um efeito indesejado de `reload` sobre o objeto Account em memória recebido pelo callback. A consulta da política passou a usar uma instância separada, preservando alterações de formulário ainda não salvas, inclusive em contas sem adesão. Regressão específica demonstrada antes da correção. Rodada final com MFA configurado: 85 exemplos, zero falhas e nenhum pendente; lint novamente com zero infrações nos oito arquivos novos.

As verificações usam exclusivamente PostgreSQL/Redis sintéticos locais ou runners GitHub. Sem mensagens reais, acesso a bancos produtivos, deploy, merge na main ou substituição de tags anteriores/latest. Sem alterações nos arquivos de campanhas/propostas, Dockerfiles, Compose e workflow habitual de publicação. Nenhuma migration nova. A configuração produtiva permanece uma etapa manual após a imagem.
