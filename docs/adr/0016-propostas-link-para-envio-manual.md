# 0016 — Liberação explícita de link para envio manual

Data: 2026-12-10. Estado: Aceita para implementação local.

## Contexto

Copiar o endereço de uma proposta aprovada não registrava sua disponibilização. A página pública continuava bloqueada porque o estado comercial era draft e sent_at permanecia vazio. O operador precisa poder compartilhar o link pelo WhatsApp manualmente, após as aprovações existentes.

## Decisão

- O botão Copiar link chama uma ação autenticada POST prepare_manual_link antes de acessar a área de transferência.
- A ação respeita visibilidade, conta, permissões de envio e CommercialGate; verifica todas as aprovações e os requisitos comerciais existentes. Não libera versões vencidas, revogadas, canceladas ou substituídas, nem propostas sem itens.
- Sob bloqueio da proposta, preserva o PDF e registra a disponibilização usando o estado comercial sent e sent_at como horário de publicação. O canal manual_link e o texto Link liberado para envio manual distinguem essa operação de uma mensagem enviada pelo sistema.
- Registra evento de disponibilização com delivery_method=manual_link, provider_delivery_confirmed=false e o PDF arquivado. Não cria Message, não identifica destinatário fictício e não dispara WhatsApp ou e-mail.
- Propostas já disponíveis são reutilizadas sem outro evento ou alteração da data, após verificar as permissões e aprovações.
- Mantém as regras existentes de visualização, assinatura, evidência de aceite, expiração e reutilização do pedido. Não torna todos os rascunhos aprovados públicos automaticamente: exige a ação explícita do operador.
- Se o navegador bloquear a cópia, exibe o endereço liberado em um campo selecionável. Falha de aprovação não copia o link. Alterações locais ainda não salvas impedem a preparação.

## Limites

A publicação do link não comprova que o operador efetivamente o enviou ou que houve entrega pelo provedor. A UI informa que ainda é necessário enviar manualmente. Nenhum token é renovado ou prazo estendido. Sem migration, alteração em campanhas, publicação de imagem ou deploy nesta etapa.

Evidências: [QA](../qa/gopure-propostas-link-manual-20261210.md).
