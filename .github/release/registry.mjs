import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {appendFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {pathToFileURL} from 'node:url';
import {repo,validateTag} from './gate.mjs';

const env=process.env;
const name=repo.toLowerCase();
const url='https://ghcr.io';
const accept=['vnd.docker.distribution.manifest.v2+json','vnd.docker.distribution.manifest.list.v2+json','vnd.oci.image.manifest.v1+json','vnd.oci.image.index.v1+json'].map(t=>'application/'+t).join(', ');

async function manifest(tag) {
  const scope='repository:'+name+':pull';
  const auth=Buffer.from(env.GITHUB_ACTOR+':'+env.GH_TOKEN).toString('base64');
  const token=await fetch(url+'/token?service=ghcr.io&scope='+encodeURIComponent(scope),{
    headers:{authorization:'Basic '+auth},redirect:'error',signal:AbortSignal.timeout(15000)
  });
  assert.equal(token.status,200);
  const access=(await token.json()).token;
  assert(access);
  return fetch(url+'/v2/'+name+'/manifests/'+tag,{
    headers:{authorization:'Bearer '+access,accept}, redirect:'error',signal:AbortSignal.timeout(15000)
  });
}

export async function unused(tag,lookup=manifest) {
  const response=await lookup(tag);
  assert.equal(response.status,404,'Tag already exists or unavailable: '+tag);
  const errors=(await response.json()).errors;
  assert(errors?.length===1 && errors[0].code==='MANIFEST_UNKNOWN','Cannot confirm missing manifest');
}

export async function confirm(response,digest) {
  assert.match(digest,/^sha256:[a-f0-9]{64}$/);
  assert.equal(response.status,200);
  assert.equal(response.headers.get('docker-content-digest'),digest);
  assert.equal('sha256:'+createHash('sha256').update(Buffer.from(await response.arrayBuffer())).digest('hex'),digest);
}

async function run() {
  const tags=env.TAGS.trim().split(/\s+/);
  assert.equal(new Set(tags).size,2);
  const prefix='ghcr.io/'+name+':';
  const image=prefix+env.TAG;
  validateTag(env.TAG);
  assert(['app','runtime'].includes(env.COMPONENT));
  const alias=env.COMPONENT+'-sha-'+env.GITHUB_SHA;
  assert(tags.includes(image) && tags.includes(prefix+alias));
  const local=JSON.parse(execFileSync('docker',['image','inspect',image]))[0];
  assert(local.Architecture==='amd64' && local.Os==='linux');
  assert.equal(local.Config.Labels['org.opencontainers.image.revision'],env.GITHUB_SHA);
  for(const tag of [env.TAG,alias]) await unused(tag);
  if(process.argv[2]==='dry') return console.log('Candidate validated without push: '+image);
  assert(process.argv[2]==='push' && env.PUBLISH==='true');
  for(const tag of [env.TAG,alias]) {
    const ref=prefix+tag;
    const id=execFileSync('docker',['inspect','--format','{{.Id}}',ref],{encoding:'utf8'}).trim();
    assert.equal(id,local.Id);
    await unused(tag);
    execFileSync(process.execPath,['.github/release/gate.mjs','verify'],{stdio:'inherit'});
    const log=execFileSync('docker',['push',ref],{encoding:'utf8',maxBuffer:16777216});
    const digest=log.match(/digest: (sha256:[0-9a-f]{64})/)?.[1];
    await confirm(await manifest(tag),digest);
    console.log('Verified',ref,digest);
    appendFileSync(env.GITHUB_STEP_SUMMARY,ref+'@'+digest+'\n\n');
  }
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) await run();
