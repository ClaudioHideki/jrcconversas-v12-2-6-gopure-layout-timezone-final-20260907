# 0022 — Sequências de campanhas

Estado proposto para validação local.

## Contexto

A equipe precisa programar várias ofertas sem copiar planilhas de interessados entre os disparos. O público aprovado precisa continuar identificável mesmo quando chegam novas respostas.

## Decisão

Cada sequência usa uma lista validada da conta e uma caixa WhatsApp Cloud. Cada linha do calendário representa uma oferta independente. A criação grava uma transação com rascunhos de campanhas. Uma linha sem produto ou endereço fica pendente até ser completada. A equipe pode copiar uma sequência para preparar outro calendário sem herdar respostas nem aprovações.

A véspera usa a lista inicial sujeita às verificações de elegibilidade. O botão Quero ser avisado depende da referência da mensagem original, da caixa e do telefone. O interesse termina na abertura para fins de novas inscrições. A abertura, o último aviso e a live usam somente os interessados daquela linha. Um clique repetido não gera outro registro nem outra confirmação. Mensagens sem interesse expresso não adicionam destinatários.

Uma recusa identificada por botão ou comando de saída de destinatário da sequência cria um registro de recusa e uma entrada na lista de bloqueio da conta. A retirada vale para as campanhas de WhatsApp dessa conta. Apagar apenas a entrada da lista de bloqueio ou reimportar uma planilha não desfaz a recusa. Não há reativação automática. A confirmação usa a conversa de origem, sem integração com o NICO.

Cada etapa mantém a aprovação humana de 48 horas. A revisão congela os destinatários e inclui a identificação da sequência e a janela no conteúdo aprovado. Para incluir novos interessados, reabra a revisão e aprove novamente. A recusa continua valendo para a fila até a checagem anterior ao envio. Uma submissão já aceita pelo provedor não pode ser recolhida.

## Operação

1. Em Campanhas, valide a lista de contatos e confira os modelos aprovados da caixa.
2. Em Sequências, selecione a lista e a caixa. Digite o calendário ou importe a primeira aba de um arquivo XLSX com até 60 ofertas. Use as colunas Data, Início, Fim, Produto, Link e, quando necessário, Preço, Original, Live e Instagram. Use HH:MM de Brasília, com início e fim no mesmo dia.
3. Configure os modelos e confira cada variável. A véspera exige as duas respostas rápidas. As outras etapas usam um botão HTTPS fixo correspondente à linha ou um endereço com o sufixo variável {{1}}. Preencha o horário e o endereço do Instagram para uma live. Confira se o benefício da confirmação vale para todas as linhas da sequência.
4. Prepare os rascunhos. Revise, aprove e agende cada etapa separadamente. Atualize o painel para conferir as listas. Consulte os relatórios pelo botão de cada etapa. Pause ou cancele envios ativos em Disparos.
5. Aplique a migração 20261221000000 no ambiente de destino antes de usar o código. A validação local usou dados sintéticos e não efetuou submissões à Meta.

## Limites

Não há consulta de compras, estoque ou funcionamento externo dos endereços. Perguntas abertas continuam no atendimento existente. Um botão de endereço abre o destino sem registrar o clique como interesse.
