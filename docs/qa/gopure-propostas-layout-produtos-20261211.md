# QA — Layout de produtos das propostas

Data: 2026-12-11. Branch: codex/gopure-propostas-layout-produtos-20261211.
Base: 93d27a1a75df445c2a6b20f3890d2b7a92eb1cd7.

## Escopo

Interface de gratuidade comercial removida na criação e nos produtos; dados e payloads preservados. Dois blocos nativos recolhidos inicialmente, com abertura independente e campos montados. Linhas de produtos compactas, mantendo quantidade, preço, desconto, totais, SKU, cobrança e remoção. Desconto adicional e botão Salvar preservados. Parte superior, resumo, regras de aprovação, envio e campanhas sem alterações.

## Verificação local

- 39 testes existentes de propostas/API passaram em quatro arquivos (Vitest).
- Compilação Vite em modo test concluída em 2m14s; avisos de tamanho de chunks, Browserslist desatualizado e imagem de marca resolvida em runtime.
- ESLint final: zero erros e 45 avisos; não foi aplicado autofix abrangente.
- Comparação do script com a base: idêntico, exceto import removido do componente de gratuidade.
- Comparação da parte superior e resumo com a base: idênticos.
- Prévia local do componente real com dados sintéticos: dois blocos fechados inicialmente, abertura independente, alteração não salva do título preservada após fechar e abrir, tabela sem gratuidade e com controles existentes.
- A prévia não executa mutações nem envios; APIs de mutação bloqueadas na fixture. Não acessou produção.
- Evidências locais ignoradas em .codex/qa: proposals-tests.log, eslint-final.log, preservation.json e vite-build.log.

## Limites

Sem testes reais de envio, alteração de banco, commit, push, CI remota, imagem Docker ou deploy neste incremento. A validação visual usou fixture local, não uma conta de produção. Nenhuma alteração em campanhas, Docker Compose, workflows, migrations ou serviços.

## Complemento autorizado

Campo de desconto comercial adicional removido da interface. O valor carregado e enviado permanece preservado, assim como os descontos por produto e o resumo dos descontos existentes. Usuário autorizou push, CI completa e publicação via workflow existente; sem deploy, merge ou alterações em campanhas.

O desconto geral também foi retirado da criação para manter a interface consistente. Dados antigos e descontos por produto preservados. O hook local não iniciou por ausência do arquivo .husky/_/husky.sh no worktree; lint e testes foram executados diretamente e a CI completa permanece obrigatória antes da publicação.
