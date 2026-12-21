# Imagens GoPure

## Fluxo autorizado

No repositório GoPure, use Actions → GoPure - Publicar imagens verificadas (publish-ghcr.yml). Selecione a branch que contém esta revisão. Antes de integrar a mudança na main, use apenas codex/gopure-ci-reuse. O fluxo aceita a conta proprietária do repositório e as refs enumeradas em gate.mjs. A main e codex/gopure-nico-sequencias precisam conter esta versão e descender de a05e6395 para usar o fluxo. Confira o SHA no GitHub. Não selecione tags Git. Versões antigas dos workflows em outras branches não são atualizadas por este push.

1. Execute manualmente as três CIs em paralelo no mesmo commit para minimizar minutos de espera. Use build-ghcr.yml (Integração Lab), gopure-campaign-media.yml e service-desk-ci.yml. Essas rotas agora servem só para validar. A publicação por push de tag v* e a tag móvel v12.2.6 deram lugar à publicação explícita.
2. Em publish-ghcr.yml, informe image_tag nova em minúsculas (máximo 117 caracteres). Use component auto, app, runtime ou both. O padrão publish=false gera artefatos de homologação por três dias e não tem escrita no GHCR. Confira SHA256SUMS no diretório com a pasta candidate. Só marque publish para uma versão autorizada.
3. O plano calcula os componentes desde a última publicação comprovada nesta branch ou a versão inicial a05e6395. Mudanças compartilhadas, contratos e Dockerfiles podem ampliar a seleção. Para mudanças compartilhadas novas fora dos caminhos reconhecidos, selecione both e atualize os testes do detector. Sem alteração executável, auto escolhe app. Com ambos, as tags recebem os sufixos -app e -runtime. Cada imagem também recebe um alias <componente>-sha-<SHA completo>.
4. A API confirma repositório, origem, branch, HEAD, SHA, IDs, caminhos, execução mais recente, jobs e todas as etapas. Evidências vencem em sete dias. O fluxo solicita apenas validações ausentes ou vencidas e aguarda as pendentes. Em caso de falha ou cancelamento, corrija e valide o novo SHA ou reexecute a CI afetada por inteiro. Se faltar evidência, se a API falhar ou se a branch mudar, interrompa a publicação e examine o erro. Nunca ignore a verificação.
5. A construção Linux/amd64 inclui revisão OCI e smoke do componente. Rails e Sidekiq usam banco e Redis sintéticos. O runtime testa a inicialização e /v1/operate sem tráfego externo. O GHCR deve confirmar ausência das tags. O fluxo revalida o recibo antes de cada push e compara o digest com o manifesto remoto. Leia o resumo de cada job. O lock global serializa publicações desta versão. Não publique externamente as mesmas tags. O GHCR não garante transação entre tags ou componentes. Em caso de interrupção parcial, confira cada digest antes de planejar nova publicação.

## Rollback e manutenção

Guarde a referência ghcr.io/claudiohideki/jrcconversas-v12-2-6-gopure-layout-timezone-final-20260907@sha256:<digest> de cada componente homologado. Para rollback use o digest anterior compatível em Rails e Sidekiq e, se necessário, no runtime. Confira migrações e compatibilidade antes de uma implantação separada. Estes workflows não fazem deploy.

Se recriar um workflow, confirme seu novo ID na API e revise a lista de confiança, a contagem de etapas e as origens permitidas via revisão de código. Execute node --test .github/release/gate.test.mjs e actionlint. Proteja a branch e as alterações em .github. A consulta pressupõe que a API oficial e o histórico de execuções estão disponíveis. A fila de espera também consome minutos quando faltam aprovações.

## Auditoria de referência

No commit a05e6395 a execução 50898840829 gastou 17min08s repetindo a integração já aprovada pela 50892577658. Construção e publicação do APP levaram 12min18s. O caminho com recibos elimina a primeira parte, mantendo o build real, os smokes e as verificações. As três CIs ainda possuem coberturas parcialmente sobrepostas de Rails, Vue, campanhas, permissões, contratos e runtime em ambientes distintos. Nenhuma suíte foi retirada. O workflow teste-runner apenas verifica o executor. O runtime que antes só tinha publicação específica em outra branch passou a ter construção independente.
