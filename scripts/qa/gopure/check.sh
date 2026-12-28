#!/usr/bin/env bash
set -euo pipefail
[[ $RAILS_ENV == test && $POSTGRES_DATABASE == campaign_recovery_gopure_test && $POSTGRES_HOST == 127.0.0.1 && $REDIS_URL == redis://127.0.0.1:6379/12 ]]
out=tmp/isolated-qa
mkdir -p "$out"
failure=0
run() {
  local name=$1 rc=0
  shift
  "$@" >"$out/$name.log" 2>&1 || rc=$?
  printf '%s\n' "$rc" >"$out/$name.rc"
  echo "$name exit=$rc"
  grep -E '^[[:space:]]*[0-9]+ examples?, [0-9]+ failures?|^ +Tests +[0-9]|^ +Test Files +[0-9]|^spec/[^ ]+:[0-9]+|^rspec ./spec/|^app/[^ ]+:[0-9]+' "$out/$name.log" | cut -c1-180 | tail -40 || true
  if ((rc)); then
    grep -E 'Error|Exception|Failure|failed|^FAIL|^Caused by' "$out/$name.log" | cut -c1-150 | head -12 || true
  fi
  if ((rc != 0 && failure == 0)); then failure=$rc; fi
  return 0
}
spec() {
  local name=$1
  shift
  run "$name" bundle exec ruby scripts/nico-specs.rb "$@" --format progress --format json --out "$out/$name.json"
}
if [[ $1 == frontend ]]; then
  mapfile -t vue < tmp/lint-vue
  run eslint node_modules/.bin/eslint "${vue[@]}"
  run build node_modules/.bin/vite build --mode test
  run projects node_modules/.bin/vitest run --config vitest.projects.config.ts --minWorkers=1 --maxWorkers=1
  run campaigns node_modules/.bin/vitest run --config vitest.campaigns.config.ts jrcCampaigns/specs
  run nico node_modules/.bin/vitest run --config vitest.campaigns.config.ts jrcCopilot/specs
  for path in InboxList.spec.js crm serviceDesk jrcContactCenter; do
    run "$path" node_modules/.bin/vitest run "$path" --minWorkers=1 --maxWorkers=1
  done
  exit "$failure"
fi
run schema bundle exec rails db:schema:load
((failure == 0)) || exit "$failure"
case "$1" in
  campaigns)
    mapfile -t ruby < tmp/lint-ruby
    run rubocop bundle exec rubocop --force-exclusion --format simple "${ruby[@]}"
    run schema_status bundle exec rails db:abort_if_pending_migrations
    run down bundle exec rails db:migrate:down VERSION=20261228193000
    run up bundle exec rails db:migrate:up VERSION=20261228193000
    run evolution_media bundle exec ruby scripts/qa/campaigns/evolution_media_test.rb
    spec recovery scripts/qa/campaigns/recovery_spec.rb
    pattern='jrc_campaign|campaign.*whatsapp' ;;
  nico)
    spec delegation spec/services/jrc_nico/commercial_delegation_spec.rb
    pattern='jrc_nico|jrc_flow|mochi' ;;
  desk) pattern='service_desk' ;;
  operations) pattern='project|jrc_crm|contact_center|automation|inbox_policy|proposal' ;;
  channels) pattern='whatsapp|evolution|calling|webhook|sidekiq|storage|email|mailer' ;;
  conversations) pattern='conversation|contacts?' ;;
  browser)
    run panel timeout 240 node scripts/qa/gopure/panel.mjs
    exit "$failure" ;;
  storage)
    bundle exec sidekiq -e test -r ./scripts/qa/gopure/storage.rb -q isolated_storage -c 1 >"$out/worker.log" 2>&1 &
    worker=$!
    trap 'kill -TERM "$worker" 2>/dev/null || true; wait "$worker" || true' EXIT
    run storage bundle exec ruby scripts/qa/gopure/storage.rb
    exit "$failure" ;;
  *) exit 2 ;;
esac
mapfile -t files < <(find spec -type f -name '*_spec.rb' | grep -Ei "$pattern" | grep -v '/jrc_nico/commercial_delegation_spec.rb$' | sort)
(( ${#files[@]} > 0 )) || exit 3
for ((i=0; i<${#files[@]}; i+=35)); do
  spec "$1-$i" "${files[@]:i:35}"
done
exit "$failure"
