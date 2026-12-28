import { chromium } from 'playwright-core';
import { execFileSync } from 'node:child_process';
import { flow } from './flow.mjs';
import assert from 'node:assert/strict';

const origin = process.env.QA_ORIGIN || 'http://127.0.0.1:3010';
const [id, other] = process.env.QA_IDS.split(',');
const browser = await chromium.launch({ headless: true });
const p = await browser.newPage({ locale: 'pt-BR', timezoneId: 'America/Sao_Paulo', viewport: {width:1650,height:1000} });
p.setDefaultTimeout(25000);
p.on('dialog', d => d.accept());
p.on('pageerror', error => console.error('Page error', error.name));
let scripts=0;
p.on('response', r => {
  if (r.url().startsWith(origin) && r.request().resourceType()==='script' && r.ok()) scripts++;
  if (r.status()>=400) console.error('Status',r.status(),new URL(r.url()).pathname.slice(0,100));
});
const credentials = role => ({email:role+'@qa.example.test',password:process.env.QA_PASSWORD});
async function access(role, account, allowed) {
  const login=await p.request.post(origin+'/auth/sign_in',{data:credentials(role)});
  assert.equal(login.status(),200);
  const headers=Object.fromEntries(['access-token','uid','client'].map(k=>[k,login.headers()[k]]));
  const r=await p.request.get(origin+'/api/v1/accounts/'+account+'/jrc_campaigns/health',{headers,maxRedirects:0});
  assert.ok((allowed?[200]:[401,403,404]).includes(r.status()),role+' status '+r.status());
}
try {
  await access('agent',id,false);
  await access('administrator',other,false);
  await access('administrator',id,true);
  await p.context().clearCookies();
  await p.route('**/*', async route => {
    const req=route.request(), u=new URL(req.url());
    if(u.origin!==origin) return route.abort();
    if(req.method()==='POST' && u.pathname.endsWith('/jrc_campaigns/campaigns')){
      const response=await route.fetch();
      if(response.status()===201){
        const stmt="Account.find("+Number(id)+").jrc_campaign_blacklists.create!(phone_number: '+5511999998880')";
        const cmd=process.env.IMAGE_QA?['docker','exec','gopure-evolution-rails-smoke']: [];
        cmd.push('bundle','exec','rails','runner',stmt);
        execFileSync(cmd.shift(),cmd,{stdio:'ignore',timeout:60000});
      }
      return route.fulfill({response});
    }
    return route.continue();
  });
  await p.goto(origin+'/app/login');
  await p.locator('input:visible:not([type=password])').first().fill(credentials('administrator').email);
  await p.locator('input[type=password]').fill(process.env.QA_PASSWORD);
  await p.getByRole('button',{name:/^(Login|Entrar)$/i}).click();
  await p.waitForURL('**/app/accounts/**');
  assert.ok(scripts>0);
  await p.waitForTimeout(1800);
  await p.screenshot({path:'tmp/isolated-qa/login.png'});
  await p.goto(origin+'/app/accounts/'+id+'/jrc-campanhas');
  await p.getByText('Nova campanha',{exact:true}).first().waitFor();
  await flow(p,true);
  await p.goto(origin+'/app/accounts/'+id+'/contacts');
  await p.waitForSelector('aside,nav,[role=navigation],a[href*="/contacts"]');
  await p.screenshot({path:'tmp/isolated-qa/contacts.png'});
} catch(e) {
  console.error('Product error',e.message.split('\n').slice(0,3).join(' '),new URL(p.url()).pathname);
  await p.screenshot({path:'tmp/isolated-qa/product-failure.png'});
  process.exitCode=1;
} finally { await browser.close(); }
