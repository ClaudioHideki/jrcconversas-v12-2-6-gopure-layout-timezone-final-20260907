import { build, preview } from 'vite';
import vue from '@vitejs/plugin-vue';
import { resolve } from 'node:path';
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { createRequire } from 'node:module';
import tailwind from 'tailwindcss';
const { chromium } = createRequire(import.meta.url)('playwright-core');
const root = resolve('scripts/qa/gopure');
const opts = {
  root,
  configFile: false,
  logLevel: 'error',
  plugins: [vue()],
  css: {
    postcss: {
      plugins: [
        tailwind({
          theme: { extend: { colors: { 'n-weak': '#ddd', 'n-blue-9':'#0366bd', 'n-teal-9':'#047857' } } },
          content: [
            './app/javascript/dashboard/routes/dashboard/jrcCampaigns/**/*.vue',
          ],
        }),
      ],
    },
  },
  resolve: {
    alias: {
      'dashboard/composables': root + '/api.js',
      'shared/composables/useLocale': root + '/api.js',
      dashboard: resolve('app/javascript/dashboard'),
    },
  },
  preview: { host: '127.0.0.1', port: 4198 },
};
await build(opts);
const server = await preview(opts);
const browser = await chromium.launch({ headless: true });
const child = spawn(
  'bundle',
  ['exec', 'ruby', 'scripts/nico-specs.rb', 'scripts/qa/gopure/jrc_campaigns/campaign_panel_spec.rb'],
  { stdio: ['pipe', 'pipe', 'inherit'] }
);
const finished = new Promise(resolve => child.on('exit', resolve));
let p;
try {
  let cb;
  const ready = new Promise(r => (cb = r));
  createInterface({ input: child.stdout }).on('line', l => {
    if (l.startsWith('@@')) cb(l.slice(2));
    else if (l.trim()) console.log(l.slice(0, 175));
  });
  child.on('exit', () => cb('FAIL'));
  if ((await ready) !== 'READY') throw Error('Rails fixture failed');
  p = await browser.newPage({
    timezoneId: 'America/Sao_Paulo',
    viewport: { width: 1240, height: 850 },
  });
  p.setDefaultTimeout(15000);
  p.on('dialog', d => d.accept());
  await p.route('**/*', route =>
    new URL(route.request().url()).hostname === '127.0.0.1'
      ? route.continue()
      : route.abort()
  );
  p.on('console', m => {
    if (m.type() === 'error') console.log(m.text().slice(0, 150));
  });
  p.on('pageerror', e => console.log(e.message));
  let queue = Promise.resolve();
  await p.exposeFunction('qa', args => {
    queue = queue.then(async () => {
    const resp = new Promise(r => (cb = r));
    child.stdin.write(JSON.stringify(args) + '\n');
    const data = JSON.parse(await resp);
    console.log(args[0], args[1], data[0], data[1]?.errors);
    return data;
    });
    return queue;
  });
  await p.goto(server.resolvedUrls.local[0] + 'app/accounts/2/jrc-campanhas');
  await p.waitForTimeout(1000);
  const click = async text => p.getByText(text, { exact: true }).last().click();
  await p.screenshot({path:'tmp/isolated-qa/principal.png'});
  await click('Saúde do WhatsApp');
  await p.getByLabel(/Monitorar a qualidade/).check();
  await p.getByLabel(/Contatos únicos em 24h por portfólio/).first().fill('2000');
  for (const [name, value] of [['Máximo do piloto', '5'], ['Mensagens por lote','20'], ['Intervalo entre lotes','5'], ['Redução do lote','50']]) {
    await p.getByLabel(new RegExp(name)).first().fill(value);
  }
  await click('Salvar proteções para toda a conta');
  await p.getByText('Configuração salva.').waitFor();
  await p.screenshot({ path: 'tmp/isolated-qa/saude.png' });
  for (const [color, name] of [['Crítico','red'], ['Atenção','yellow'], ['Saudável','green']]) {
    await click('Consultar Meta agora');
    const quality = p.locator('p').filter({ hasText: 'Qualidade do número' }).filter({hasText:color});
    await quality.first().waitFor();
    await quality.first().scrollIntoViewIfNeeded();
    await p.screenshot({path:'tmp/isolated-qa/qualidade-'+name+'.png'});
  }
  await click('Alertas recentes por campanha');
  await p.screenshot({path:'tmp/isolated-qa/alertas.png'});
  await p.getByText('Monitoramento ativo · Vermelho pausa o envio', {exact:true}).waitFor();
  await p.locator('fieldset').filter({hasText:'Monitoramento ativo'}).screenshot({path:'tmp/isolated-qa/protecoes.png'});
  await p.reload();
  await click('Saúde do WhatsApp');
  await click('Alertas recentes por campanha');
  await p.getByText(/Número RED/).first().waitFor();
  await p.screenshot({path:'tmp/isolated-qa/historico.png',fullPage:true});
  for (const n of [15,30,7]) {
    await click(n+' dias');
    await p.screenshot({path:'tmp/isolated-qa/periodo-'+n+'.png',fullPage:true});
  }
  await click('Disparos');
  await p.screenshot({path:'tmp/isolated-qa/aba-alertas.png'});
  await click('Nova campanha');
  await p.locator('input:visible').first().fill('Oferta QA');
  await click('Importar CSV ou Excel');
  const csv = [
    'Telefone,Nome',
    ...Array.from({ length: 4 }, (_, i) => '1199999888' + i + ',Teste ' + i),
  ].join('\n');
  await p
    .locator('input[type=file]')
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
} catch (error) {
  console.error('Panel Error', error.message);
  if (p) console.error('Panel Error controls', (await p.locator('button:visible').allTextContents()).slice(-12).join('|'));
  await p?.screenshot({ path: 'tmp/isolated-qa/failure.png' });
  throw error;
} finally {
  child.stdin.end();
  await browser.close();
  server.httpServer.close();
  if ((await finished) !== 0) process.exitCode = 1;
}
