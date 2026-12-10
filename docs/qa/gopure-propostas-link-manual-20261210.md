# QA — Link de proposta para envio manual

Data: 2026-12-10. Base: f667794cb430415b38deaba153f0b62aa6b33971.
Branch: codex/gopure-propostas-link-manual-20261210.

## Critério de aceite

Depois das aprovações internas, Copiar link disponibiliza a proposta para visualização e assinatura pública, sem exigir mensagem pelo conector. Deve preservar validade, revogação, histórico, isolamento por conta, evidência de aceite e proteção contra outro pedido entre revisões. Nenhum envio real de WhatsApp ou e-mail.

## Evidências locais

- 119 exemplos backend aprovados: 13 verificações específicas de publicação manual, autorização, expiração, aprovações, visualização, aceite e idempotência; mais as regressões existentes de propostas, versões, homologação, proteção comercial, exclusão de pedidos, documentos e perfil GoPure.
- Após simplificar o serviço, seus 13 exemplos específicos foram repetidos e passaram; RuboCop do serviço sem infrações.
- 43 testes frontend aprovados: 39 existentes e quatro de preparação antes da cópia, recusa de aprovação, indisponibilidade de clipboard e bloqueio de cliques repetidos. Repetidos após o ajuste final do rótulo, todos aprovados.
- ESLint sem erros; avisos de estilo no componente amplo de propostas registrados nos logs locais.
- Build Vite aprovado em 2m29s na repetição isolada com heap de 4 GB e GOMAXPROCS=2. Primeira tentativa interrompida por falta de memória do host durante execução concorrente com QA. Nenhuma alteração de configuração versionada para contornar essa limitação. Avisos de Browserslist, asset de marca e chunks grandes preservados.
- Fixtures adicionais somente em .codex/qa, ignoradas no Git. PostgreSQL e Redis sintéticos em rede interna Docker, sem portas expostas, removidos após testes. Serviços existentes de outros trabalhos preservados.

## Limites

Sem acesso ao banco produtivo nesta implementação. Sem liberação da proposta real, disparos reais, CI remota, publicação de imagem ou deploy. Não é necessário alterar registros antigos no banco: a nova ação prepara a proposta ao copiar, desde que as aprovações e a validade estejam corretas. Não foi alterado arquivo de campanhas.
