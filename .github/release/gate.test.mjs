import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { checks, scope, repo, latest, proof, evidence, missing, components, validateTag } from './gate.mjs';
import { unused,confirm } from './registry.mjs';

const target=scope('codex/gopure-ci-reuse','a'.repeat(40));
const source={id:1360656683,full_name:repo};
const success={status:'completed',conclusion:'success'};
const now=new Date().toISOString();
const actor={id:286651795};
function run(check,changes={}) {
  return {...success,workflow_id:check.id,path:check.path,head_branch:target.branch,head_sha:target.sha,
    id:check.id+1,run_number:42,run_attempt:1,created_at:now,run_started_at:now,repository:source,head_repository:source,
    actor,triggering_actor:actor,event:'workflow_dispatch',...changes};
}
function jobs(check) {
  return check.jobs.map(j=>({...success,name:j.name,run_id:check.id+1,head_sha:target.sha,completed_at:now,
    steps:j.steps.map(name=>({name, ...success,started_at:now,completed_at:now}))}));
}
function fake(change={}) {
  return async path=>{
    if(path.startsWith('git/ref')) return {ref:'refs/heads/'+target.branch,object:{sha:target.sha}};
    const c=checks.find(x=>path.includes('/workflows/'+x.id)||path.includes('/runs/'+(x.id+1)+'/'));
    if(path.includes('/jobs?')) return {jobs:jobs(c),total_count:c.jobs.length};
    if(!path.includes('/runs?')) return {...c,state:'active'};
    const runs=change[c.id]??[run(c)];
    return {total_count:runs.length,workflow_runs:runs};
  };
}
const c=checks[0];
test('three approvals: no dispatch',async()=>{
  const receipt=await evidence(target,fake());
  assert.equal(receipt.length,3);
  assert.deepEqual(missing(receipt),[]);
});
test('only missing workflow dispatched',async()=>{
  assert.deepEqual(missing(await evidence(target,fake({[c.id]:[]}))),[c.id]);
});
for(const conclusion of ['failure','cancelled','skipped','timed_out','stale',null]) {
  test('newer '+conclusion+' blocks older green',async()=>{
    await assert.rejects(evidence(target,fake({[c.id]:[run(c,{run_number:41}),run(c,{conclusion})]})));
  });
}
test('pending waits without dispatch',async()=>{
  const v=await evidence(target,fake({[c.id]:[run(c,{status:'in_progress',conclusion:null})]}));
  assert.equal(v[0],'wait');
  assert.deepEqual(missing(v),[]);
});
test('reject foreign workflow, event, actor, fork, ref and commit',()=>{
  for(const change of [{workflow_id:1},{path:'wrong'},{event:'pull_request'},{head_repository:{...source,id:3}},
    {repository:{...source,id:2}},{actor:{id:2}},{triggering_actor:{id:2}}]) assert.throws(()=>latest([run(c,change)],c,target));
  for(const change of [{head_sha:'b'.repeat(40)},{head_branch:'dev'}]) assert.equal(latest([run(c,change)],c,target),null);
  assert.throws(()=>scope('feature',target.sha));
  assert.throws(()=>scope('main','abc'));
});
test('changed code after approval blocks',async()=>{
  await assert.rejects(evidence({...target,sha:'b'.repeat(40)},fake()));
});
test('successful full rerun changes receipt',()=>{
  assert.equal(proof(latest([run(c,{run_attempt:2})],c,target),jobs(c),c),c.id+1+':2');
});
test('expired and incomplete evidence cannot pass',()=>{
  assert.equal(latest([run(c,{created_at:'2000-01-01'})],c,target),null);
  for(const required of checks) {
    const data=jobs(required);
    data.at(-1).steps.at(-1).conclusion='skipped';
    assert.throws(()=>proof(run(required),data,required));
    assert.throws(()=>proof(run(required),[],required));
  }
});
test('API failure blocks',async()=>{
  await assert.rejects(evidence(target,async()=>{throw Error('timeout')}));
  await assert.rejects(evidence(target,async()=>({})));
});
test('registry rejects duplicate or ambiguous lookup',async()=>{
  for(const status of [200,401,403,404,500]) await assert.rejects(unused('tag',async()=>new Response('{}',{status})));
  await unused('tag',async()=>Response.json({errors:[{code:'MANIFEST_UNKNOWN'}]},{status:404}));
  for(const tag of ['latest','bad tag','-x','x/y','gopure-campanhas-evolution-20261020-r5']) assert.throws(()=>validateTag(tag));
});
test('verify returned digest and manifest bytes',async()=>{
  const digest='sha256:'+createHash('sha256').update('test').digest('hex');
  const headers={'docker-content-digest':digest};
  await confirm(new Response('test',{headers}),digest);
  await assert.rejects(confirm(new Response('changed',{headers}),digest));
});
test('app only',()=>assert.deepEqual(components(['app/models/account.rb'],'auto'),['app']));
test('runtime only',()=>assert.deepEqual(components(['services/nico-runtime/src/provider.ts'],'auto'),['runtime']));
test('shared contract and build changes cannot be narrowed',()=>{
  for(const path of ['docker/Dockerfile','docker/nico-runtime.Dockerfile','app/services/jrc_nico/runtime_client.rb','services/nico-runtime/src/contract.ts'])
    assert.deepEqual(components([path],'app'),['app','runtime']);
  assert.deepEqual(components(['app/api.rb','services/nico-runtime/package.json'],'auto'),['app','runtime']);
});
