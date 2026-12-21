# 0023 — Atendimento NICO por oferta

Estado: Aceita

## Contexto

A conta já confirma interesse e recusa por botão. Um telefone pode receber várias ofertas e também solicitar suporte sem relação com a campanha.

## Decisão

Um administrador pode ativar o atendimento por sequência. O padrão é desligado, inclusive ao copiar. A origem é uma resposta ao identificador de uma entrega da mesma caixa e telefone ou a continuação da confirmação de interesse ou resposta do NICO na conversa por até duas horas. Uma pergunta sem referência também pode usar um interesse confirmado pelo mesmo contato e telefone na mesma caixa, inclusive em outra conversa, até o fim da oferta em Brasília. O NICO exige uma única oferta elegível e confere o vínculo novamente antes de responder. O telefone sozinho não basta.

O caminho básico usa perguntas conhecidas e respostas compostas com o calendário e o benefício cadastrado. Se o atendimento externo e o modo provider já estiverem ativos, o NICO pode classificar outras perguntas. Somente categorias conhecidas são aceitas. O texto do provedor nunca é encaminhado. O link só é incluído durante a janela em Brasília. Perguntas genéricas recebem um pedido de esclarecimento. Pedidos de atendimento humano e incidentes mantêm a transferência. Uma pergunta nova pode retomar um encaminhamento automático antigo quando o pedido original não exigia a equipe e não houve intervenção.

## Consequências e verificação

Nenhuma configuração global é ligada e não há migração nova. A opção pode ser desligada na sequência. Não há consulta de pedidos, estoque, política de frete ou conhecimento externo nesta etapa. Verificar o fluxo com spec/jobs/jrc_nico/offer_reply_job_spec.rb. Usar uma sequência interna para conferir as mensagens reais após implantação autorizada.
