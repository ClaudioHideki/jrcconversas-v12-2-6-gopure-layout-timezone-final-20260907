export async function flow(p, full = false) {
  const click = async text => p.getByText(text, { exact: true }).last().click();
  await p.screenshot({path:'tmp/isolated-qa/principal.png'});
  await click('Saúde do WhatsApp');
  const healthTab = name => p.getByRole('navigation').getByRole('button', {name, exact:true}).click();
  await healthTab('Configurações');
  await p.getByLabel(/Monitorar a qualidade/).check();
  await p.getByLabel(/Contatos únicos em 24h por portfólio/).first().fill('2000');
  for (const [name, value] of [['Máximo do piloto', '5'], ['Mensagens por lote','20'], ['Intervalo entre lotes','5'], ['Redução do lote','50']]) {
    await p.getByLabel(new RegExp(name)).first().fill(value);
  }
  await click('Salvar proteções para toda a conta');
  await p.getByText('Configuração salva.').waitFor();
  await p.screenshot({ path: 'tmp/isolated-qa/saude.png' });
  await healthTab('Histórico');
  for (const [color, name] of [['Crítico','red'], ['Atenção','yellow'], ['Saudável','green']]) {
    if (full) await p.waitForTimeout(6100);
    await click('Consultar Meta agora');
    const quality = p.locator('p').filter({ hasText: 'Qualidade do número' }).filter({hasText:color});
    await quality.first().waitFor();
    await quality.first().scrollIntoViewIfNeeded();
    await p.screenshot({path:'tmp/isolated-qa/qualidade-'+name+'.png'});
  }
  await healthTab('Visão geral');
  await click('Alertas recentes por campanha');
  await p.screenshot({path:'tmp/isolated-qa/alertas.png'});
  await healthTab('Configurações');
  await p.getByText('Monitoramento ativo · Vermelho pausa o envio', {exact:true}).waitFor();
  await p.locator('fieldset').filter({hasText:'Monitoramento ativo'}).screenshot({path:'tmp/isolated-qa/protecoes.png'});
  await p.reload();
  await click('Saúde do WhatsApp');
  await click('Alertas recentes por campanha');
  await p.getByText(/Número Vermelho/i).first().waitFor();
  await healthTab('Histórico');
  await p.screenshot({path:'tmp/isolated-qa/historico.png',fullPage:true});
  for (const n of [15,30,7]) {
    await click(n+' dias');
    await p.screenshot({path:'tmp/isolated-qa/periodo-'+n+'.png',fullPage:true});
  }
  await click('Disparos');
  await p.screenshot({path:'tmp/isolated-qa/aba-alertas.png'});
  await click('Nova campanha');
  await p.locator('[role=dialog] input:visible').first().fill('Oferta QA');
  await click('Importar CSV ou Excel');
  const csv = [
    'Telefone,Nome',
    ...Array.from({ length: 4 }, (_, i) => '1199999888' + i + ',Teste ' + i),
  ].join('\n');
  await p
    .locator('[role=dialog] input[type=file]')
    .first()
    .setInputFiles({
      name: 'qa.csv',
      mimeType: 'text/csv',
      buffer: Buffer.from(csv),
    });
  await click('Validar e usar estes contatos');
  await p.waitForTimeout(900);
  await p.screenshot({ path: 'tmp/isolated-qa/publico.png' });
  await click('Próximo');
  await p.getByText('Operação e agendamento', { exact: true }).waitFor();
  await p.screenshot({ path: 'tmp/isolated-qa/config.png' });
  await p.locator('small:visible').filter({hasText:'GREEN · CONNECTED'}).first().scrollIntoViewIfNeeded();
  await p.screenshot({path:'tmp/isolated-qa/numero.png'});
  const date = new Date(Date.now() + 4 * 86400000);
  while ([6, 0].includes(date.getUTCDay()))
    date.setUTCDate(date.getUTCDate() + 1);
  const day = date.toISOString().slice(0, 10);
  const schedule = async hour => {
    await p
      .locator('select:visible')
      .filter({ has: p.locator('option', { hasText: /^Agendado$/ }) })
      .first()
      .selectOption({ label: 'Agendado' });
    await p
      .locator('input[type=datetime-local]:visible')
      .first()
      .fill(day + 'T' + hour + ':00');
  };
  const action = async label => {
    await p
      .getByRole('button', { name: 'Ações de Oferta QA', exact: true })
      .first()
      .click();
    await p
      .getByRole('button', { name: label, exact: typeof label === 'string' })
      .last()
      .click();
  };
  const saveAndApprove = async changed => {
    await click('Próximo');
    await p
      .locator('select:visible')
      .filter({ has: p.locator('option[value="approved::pt_BR"]') })
      .first()
      .selectOption('approved::pt_BR');
    await p.locator('p:visible').filter({hasText:'GREEN · APPROVED'}).first().scrollIntoViewIfNeeded();
    await p.screenshot({path:'tmp/isolated-qa/modelo.png'});
    await click('Próximo');
    await p.getByText(/Público original:/).first().waitFor();
    await p.getByText(/Aprovação da Meta: APPROVED/).first().waitFor();
    await p.getByText(/Diagnóstico preventivo da campanha/).first().scrollIntoViewIfNeeded();
    await p.screenshot({path:'tmp/isolated-qa/diagnostico-'+(changed?'novo':'editado')+'.png',fullPage:true});
    await click(changed ? 'Salvar e revisar' : 'Salvar alterações');
    if (!changed) {
      await p.getByText('Rascunho', {exact:true}).first().waitFor();
      await action('Revisar e aprovar envio');
    }
    if (changed) {
      await click('Confirmar novo público e revisar');
      await p.getByText(/^Revisei as mensagens/).waitFor();
      await p.getByText('+5511999998880', {exact:true}).waitFor({state:'detached'});
      const approved = p.getByRole('heading', { name:'Destinatários aprovados' }).locator('xpath=ancestor::section[1]');
      for (const suffix of ['1','2','3']) {
        await approved.getByText('+551199999888'+suffix, {exact:true}).waitFor();
      }
    } else {
      const renew = p.getByText('Iniciar nova revisão', {exact:true});
      await renew.or(p.getByText(/^Revisei as mensagens/)).first().waitFor();
      if (await renew.isVisible()) await renew.click();
    }
    await p
      .getByText(/^Revisei as mensagens/)
      .locator('..')
      .locator('input[type=checkbox]')
      .check();
    await p.getByText(/Aprovação da Meta: APPROVED/).first().waitFor();
    await click('Histórico e simulação de descanso');
    await p.getByText('Histórico e simulação de descanso', {exact:true}).locator('..').locator('select').selectOption('72');
    await p.getByText(/em descanso simulado/).first().scrollIntoViewIfNeeded();
    await p.screenshot({path:'tmp/isolated-qa/simulacao.png'});
    await p.getByRole('heading',{name:'Destinatários aprovados'}).scrollIntoViewIfNeeded();
    await p.screenshot({path:'tmp/isolated-qa/revisao-'+(changed?'novo':'editado')+'.png'});
    await click('Aprovar este público e configuração');
    await action(/^Agendar para /);
    await p.getByText('Agendada', { exact: true }).first().waitFor();
  };
  await schedule('14');
  await saveAndApprove(true);
  await p.screenshot({path:'tmp/isolated-qa/agendada.png'});
  await action('Pausar');
  await p.getByText('Pausada', { exact: true }).first().waitFor();
  await p.screenshot({path:'tmp/isolated-qa/pausa.png'});
  await action('Retomar');
  await p.getByText('Agendada', { exact: true }).first().waitFor();
  await action('Pausar');
  await p.getByText('Pausada', { exact: true }).first().waitFor();
  await action('Editar');
  await click('Próximo');
  await schedule('15');
  await saveAndApprove(false);
  await p.screenshot({path:'tmp/isolated-qa/reagendamento.png'});
  await action('Relatório');
  await p.getByText('Relatório da campanha', { exact: true }).first().waitFor();
  await p.screenshot({ path: 'tmp/isolated-qa/report.png' });
}
