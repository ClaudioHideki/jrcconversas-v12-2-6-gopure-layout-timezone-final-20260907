import assert from 'node:assert/strict';
import { readFileSync, appendFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

export const repo = 'ClaudioHideki/jrcconversas-v12-2-6-gopure-layout-timezone-final-20260907';
const trustedRefs = ['main', 'codex/gopure-ci-reuse', 'codex/gopure-nico-sequencias'];
export const checks = [
  [352601970, 'build-ghcr.yml', [22]],
  [407016641, 'gopure-campaign-media.yml', [10]],
  [455598535, 'service-desk-ci.yml', [9, 10, 7]],
].map(([id,file,counts]) => {
  const path = '.github/workflows/' + file;
  const yaml = readFileSync(path,'utf8').replaceAll('\r','');
  const steps = [...yaml.matchAll(/^      - name: (CI\d+ .+)$/gm)].map(m=>m[1]);
  const names = [...yaml.matchAll(/^    name: (.+)$/gm)].map(m=>m[1]);
  assert.equal(steps.length, counts.reduce((a,b)=>a+b));
  assert.equal([...yaml.matchAll(/^      - (?:name|run|uses):/gm)].length,steps.length);
  assert(!yaml.includes('continue-on-error'));
  return { id, path, jobs: counts.map((count,i)=>({name:names[i] || 'validate', steps:steps.splice(0,count)})) };
});

export function scope(branch,sha) {
  assert(trustedRefs.includes(branch) && /^[0-9a-f]{40}$/.test(sha),'Untrusted ref/SHA');
  return {branch,sha};
}

function same(r) { return r?.id===1360656683 && r.full_name===repo; }
function trusted(actor) { return [286651795,41898282].includes(actor?.id); }
function green(item) { return item.status==='completed' && item.conclusion==='success'; }

export function latest(rows,check,target,now=Date.now()) {
  const runs=rows.filter(r=>r.head_sha===target.sha && r.head_branch===target.branch).sort((a,b)=>b.run_number-a.run_number);
  if(!runs.length) return null;
  const r=runs[0];
  for(const item of runs) {
    assert(Number.isSafeInteger(item.id) && Number.isSafeInteger(item.run_number));
    assert(item.workflow_id===check.id && item.path===check.path && item.event==='workflow_dispatch');
    assert(same(item.repository) && same(item.head_repository) && trusted(item.actor) && trusted(item.triggering_actor));
    if(item!==r) assert(item.status==='completed' && Date.parse(item.run_started_at)<=Date.parse(r.run_started_at),'Overlapping attempts');
  }
  if(['queued','in_progress','waiting','pending','requested'].includes(r.status)) return 'wait';
  assert(green(r),check.path+' failed or cancelled: '+r.id);
  const age=now-Date.parse(r.created_at);
  if(age>7*86400000) return null;
  assert(age>=-60000 && r.run_attempt>=1);
  return r;
}

export function proof(run,jobs,check) {
  assert.equal(jobs.length,check.jobs.length);
  for(const required of check.jobs) {
    const job=jobs.find(j=>j.name===required.name);
    assert(job && green(job) && job.run_id===run.id && job.head_sha===run.head_sha && job.completed_at,required.name);
    for(const name of required.steps) {
      const matches=job.steps.filter(s=>s.name===name);
      assert(matches.length===1 && green(matches[0]) && matches[0].started_at && matches[0].completed_at,name);
    }
  }
  return run.id+':'+run.run_attempt;
}

async function api(path,body) {
  const response=await fetch('https://api.github.com/repos/'+repo+'/'+path,{
    method:body?'POST':'GET',redirect:'error',signal:AbortSignal.timeout(15000),
    headers:{Authorization:'Bearer '+process.env.GH_TOKEN,Accept:'application/vnd.github+json','X-GitHub-Api-Version':'2022-11-28'},
    body:body && JSON.stringify(body)
  });
  assert(response.ok,'GitHub API '+response.status+' '+path);
  return body ? undefined : response.json();
}

export async function evidence(target,get=api) {
  const ref=await get('git/ref/heads/'+target.branch);
  assert(ref.ref==='refs/heads/'+target.branch && ref.object.sha===target.sha,'Branch moved');
  return Promise.all(checks.map(async check=>{
    const path='actions/workflows/'+check.id;
    const wf=await get(path);
    assert(wf.state==='active' && wf.id===check.id && wf.path===check.path);
    const list=await get(path+'/runs?head_sha='+target.sha+'&branch='+encodeURIComponent(target.branch)+'&per_page=100');
    assert.equal(list.total_count,list.workflow_runs.length,'Incomplete run list');
    const r=latest(list.workflow_runs,check,target);
    if(!r || r==='wait') return r;
    const jobs=await get('actions/runs/'+r.id+'/jobs?filter=latest&per_page=100');
    assert.equal(jobs.total_count,jobs.jobs.length);
    return proof(r,jobs.jobs,check);
  }));
}

export function components(paths,requested) {
  assert(['app','runtime','both','auto'].includes(requested));
  const set=new Set(requested==='auto'?[]:requested==='both'?['app','runtime']:[requested]);
  for(const p of paths) {
    if(/^(docs\/|\.github\/|TASKS\.md$)/.test(p)) continue;
    if(/(^docker\/.*[Dd]ockerfile|^Dockerfile|^\.dockerignore$|^contracts\/|^shared\/|dependencies\/|^app\/services\/(jrc_ai\/account_provider|jrc_nico\/(runtime_client|operational_inference))|^services\/nico-runtime\/src\/.*(contract|provider-config|server|operation-schema)\.ts|^services\/nico-runtime\/test\/fixtures\/.*contract)/.test(p)) {
      set.add('app'); set.add('runtime');
    } else set.add(p.startsWith('services/nico-runtime/')?'runtime':'app');
  }
  if(!set.size) set.add('app');
  return [...set].sort();
}

export function validateTag(tag) {
  assert(/^[a-z0-9][a-z0-9._-]{0,116}$/.test(tag) && !['latest','gopure-campanhas-evolution-20261020-r5'].includes(tag));
  if(tag.startsWith('gopure-campanhas-texto-imagem-')) assert(/^gopure-campanhas-texto-imagem-[0-9]{8}-r[0-9]+$/.test(tag));
}

export function missing(values) {
  return checks.filter((_,i)=>values[i]===null).map(c=>c.id);
}

// Only completed releases from this workflow on the same ancestor chain count.
async function baseline(target) {
  const initial='a05e6395a2661945bb551b6a262e47658f9f02d2';
  const list=await api('actions/workflows/352601971/runs?event=workflow_dispatch&status=success&per_page=100&branch='+encodeURIComponent(target.branch));
  for (const r of list.workflow_runs) {
    if (!green(r) || !same(r.repository) || !same(r.head_repository) || r.workflow_id!==352601971 ||
        r.head_branch!==target.branch || r.path!=='.github/workflows/publish-ghcr.yml' ||
        r.actor?.id!==286651795 || r.triggering_actor?.id!==286651795 || !/^[a-f0-9]{40}$/.test(r.head_sha)) continue;
    if (!r.display_title?.startsWith('GHCR verified / publish / ')) continue;
    const {jobs}=await api('actions/runs/'+r.id+'/jobs?filter=latest&per_page=100');
    if (!jobs.some(j=>green(j) && j.head_sha===r.head_sha && j.steps.some(s=>s.name==='Publicar e conferir digest' && green(s)))) continue;
    try {
      execFileSync('git',['merge-base','--is-ancestor',initial,r.head_sha]);
      execFileSync('git',['merge-base','--is-ancestor',r.head_sha,target.sha]);
      return r.head_sha;
    } catch { /* A different line of history cannot be a baseline. */ }
  }
  return initial;
}

async function main(mode) {
  const env=process.env;
  const target=scope(env.GITHUB_REF_NAME,env.GITHUB_SHA);
  assert(env.GITHUB_REPOSITORY===repo && env.GITHUB_REF==='refs/heads/'+target.branch && env.GITHUB_EVENT_NAME==='workflow_dispatch');
  assert(env.GITHUB_ACTOR_ID==='286651795' && env.TRIGGERED_BY==='ClaudioHideki');
  validateTag(env.TAG);
  const out=(name,v)=>appendFileSync(env.GITHUB_OUTPUT,name+'='+v+'\n');
  const values=await evidence(target);
  console.log('CI (integration, campaigns, Service Desk)',values);
  if(mode==='plan') {
    const base=await baseline(target);
    execFileSync('git',['merge-base','--is-ancestor',base,target.sha]);
    const files=execFileSync('git',['diff','--no-renames','--name-only','-z',base,target.sha],{encoding:'utf8'}).split('\0').filter(Boolean);
    const selected=components(files,env.COMPONENT);
    const matrix=selected.map(component=>({component,tag:env.TAG+(selected.length===2?'-'+component:'')}));
    out('matrix',JSON.stringify({include:matrix}));
    out('missing',missing(values).join(','));
    return;
  }
  if(mode==='dispatch') {
    for(const id of missing(values)) {
      if(env.MISSING.split(',').includes(String(id))) await api('actions/workflows/'+id+'/dispatches',{ref:target.branch});
    }
    return;
  }
  assert(['wait','verify'].includes(mode));
  let current=values;
  for(let i=0;mode==='wait' && current.some(v=>!v || v==='wait') && i<75;i++) {
    if(i>=3) assert(!missing(current).length,'Missing dispatch');
    await sleep(40000);
    current=await evidence(target);
  }
  assert(current.every(v=>v && v!=='wait'),'CI pending');
  const receipt=current.join(',');
  if(mode==='verify') assert.equal(receipt,env.RECEIPT,'Evidence changed');
  else out('receipt',receipt);
  console.log('Verified '+target.sha+' '+receipt);
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) await main(process.argv[2]);
