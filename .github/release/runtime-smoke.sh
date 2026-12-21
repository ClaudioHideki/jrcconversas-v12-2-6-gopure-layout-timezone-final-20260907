#!/usr/bin/env bash
set -euo pipefail
IMAGE="$1"
export NICO_SERVICE_TOKEN="$(openssl rand -hex 32)"
docker run -d --name nico-qa --network none -e NICO_MODE=provider -e NICO_SERVICE_TOKEN -e NICO_ALLOWED_ACCOUNTS=2 -e NICO_PGLITE_DATA_DIR=/tmp/db "$IMAGE" node --import ./test/fixtures/provider-preload.mjs dist/server.js
docker exec nico-qa test -f dist/provider-config.js
docker exec -i nico-qa node --input-type=module <<'JS'
import assert from 'node:assert/strict';
const url = 'http://localhost:3108';
for (let i=0; i<60; i++) {
  if (await fetch(url+'/health').then(r=>r.ok).catch(()=>false)) break;
  await new Promise(r=>setTimeout(r,1000));
}
const post = provider => fetch(url+'/v1/operate', {
  method:'POST',
  headers:{authorization:'Bearer '+process.env.NICO_SERVICE_TOKEN,'content-type':'application/json'},
  body:JSON.stringify({request_id:crypto.randomUUID(),account_id:2,kind:'operator',message:'valid_second',history:[],context:{},provider})
});
const missing = await post(undefined);
assert.equal(missing.status,422);
assert.equal((await missing.json()).error,'account_ai_not_configured');
const valid = await post({api_key:'only-test',model:'gpt-4.1-mini',base_url:'https://api.openai.com/v1'});
assert.equal(valid.status,200);
assert.equal((await valid.json()).model,'gpt-4.1-mini');
JS
