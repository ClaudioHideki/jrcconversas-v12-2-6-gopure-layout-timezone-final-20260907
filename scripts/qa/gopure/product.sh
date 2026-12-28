#!/usr/bin/env bash
set -euo pipefail
export GOPURE_FIXTURE=offline QA_PASSWORD="Qa9!$(openssl rand -hex 14)" FRONTEND_URL=http://127.0.0.1:3010 VITE_RUBY_AUTO_BUILD=false
cp scripts/qa/gopure/offline.rb config/initializers/zz_qa.rb
bundle exec rails runner scripts/qa/gopure/fixture.rb >tmp/qa-ids
export QA_IDS
QA_IDS=$(sed -n 's/^QA_IDS=//p' tmp/qa-ids)
test -n "$QA_IDS"
bundle exec rails server -b 127.0.0.1 -p 3010 >tmp/product.log 2>&1 &
pid=$!
trap 'kill "$pid" || true' EXIT
curl --retry 30 --retry-connrefused --retry-delay 1 -fsS http://127.0.0.1:3010/api >/dev/null
node scripts/qa/gopure/product.mjs
