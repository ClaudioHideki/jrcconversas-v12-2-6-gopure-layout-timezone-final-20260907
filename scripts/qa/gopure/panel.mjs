import { flow } from './flow.mjs';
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
  await flow(p);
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
