#!/usr/bin/env bash
set -euo pipefail
umask 022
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
  if [[ $1 == node_modules/.bin/vitest ]]; then
    sed -E 's/\x1b\[[0-9;]*m//g' "$out/$name.log" | grep -E '^ +Tests +[0-9]+' | tail -1 || true
  fi
  grep -E '^[[:space:]]*[0-9]+ examples?, [0-9]+ failures?|^ +Tests +[0-9]|^ +Test Files +[0-9]|^spec/[^ ]+:[0-9]+|^rspec ./spec/|^app/[^ ]+:[0-9]+' "$out/$name.log" | cut -c1-180 | tail -40 || true
  if [[ -s "$out/$name.json" ]]; then
    ruby -rjson -e 'JSON.parse(File.read(ARGV.first)).fetch("examples", []).each { |e| puts "QA_PENDING " + e.slice("id","file_path","line_number","full_description","pending_message").to_json if e["status"]=="pending" }' "$out/$name.json"
  fi
  if [[ "$name" == panel ]]; then
    grep -E '^(get|patch|put|post) /api/|^Panel Error|^ +Failure/Error:' "$out/$name.log" | tail -20 | cut -c1-150 || true
  fi
  if [[ "$name" == product ]]; then
    grep -E '^Product error|^Status |^Page error|^Error|^AssertionError|^at ' "$out/$name.log" | tail -15 | cut -c1-160 || true
  fi
  if ((rc)); then
    if [[ -s "$out/$name.json" ]]; then
      ruby -rjson -e 'JSON.parse(File.read(ARGV.first)).fetch("examples", []).select { |e| e["status"]=="failed" }.first(40).each { |e| puts [e["file_path"],e["line_number"],Array(e.dig("exception","backtrace")).grep(%r{^\./(app|spec)/}).first(2).join(","),e.dig("exception","message").to_s.gsub(/\s+/," ")[0,420]].join(":") }' "$out/$name.json"
    fi
    grep -A3 -E 'NameError:|An error occurred while loading' "$out/$name.log" | cut -c1-190 | head -20 || true
    if [[ "$name" == rubocop || "$name" == eslint ]]; then
      grep -E '^== |^[CWFER]:|^ *[0-9]+ files inspected|error ' "$out/$name.log" | cut -c1-165 | head -220 || true
    fi
    grep -E 'Error|Exception|Failure|failed|^FAIL|^Caused by|Timeout|waiting for|^ +at |^ +❯' "$out/$name.log" | cut -c1-150 | head -12 || true
  fi
  if ((rc != 0 && failure == 0)); then failure=$rc; fi
  return 0
}
spec() {
  local name=$1
  shift
  run "$name" bundle exec ruby scripts/nico-specs.rb "$@" --format progress --format json --out "$out/$name.json"
  if ((failure == 0)); then
    ruby -rjson -e 's = JSON.parse(File.read(ARGV.first)).fetch("summary"); abort unless s.fetch("example_count").positive? && s.fetch("pending_count").zero?' "$out/$name.json" || failure=1
  fi
}
if [[ $1 == frontend ]]; then
  mapfile -t vue < tmp/lint-vue
  run eslint node_modules/.bin/eslint "${vue[@]}"
  run build node_modules/.bin/vite build --mode test
  run commercial node_modules/.bin/vitest run --config vitest.commercial.config.ts
  run quick node_modules/.bin/vitest run --config vitest.quickReplies.config.ts --minWorkers=1 --maxWorkers=1
  run compose node_modules/.bin/vitest run --config vitest.proposalCompose.config.ts --minWorkers=1 --maxWorkers=1
  run widgets node_modules/.bin/vitest run WootWriter jrcCustomers ContactsForm sections.spec.js --minWorkers=1 --maxWorkers=1
  run crm_route node --experimental-vm-modules --test tests/router/crm-routing.test.cjs
  run commercial_helpers node --test scripts/qa/commercial/frontend_helpers_test.mjs
  run window_frontend node --test scripts/qa/whatsapp24h/frontend_test.mjs
  run board node test/jrc_operations/project_task_board_test.mjs
  run projection node test/jrc_operations/project_planning_projection_test.mjs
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
    run runtime_build npm --prefix services/nico-runtime run build
    run runtime_tests npm --prefix services/nico-runtime test
    run migration_db env POSTGRES_DATABASE=jrc_rel_sd_r345_preservation_test bundle exec rails db:create db:schema:load
    (export POSTGRES_DATABASE=jrc_rel_sd_r345_preservation_test; failure=0; spec r5 spec/migrations/extend_jrc_nico_helpdesk_delivery_spec.rb; exit "$failure") || failure=1
    spec delegation spec/services/jrc_nico/delegation_commercial_spec.rb
    pattern='jrc_nico|jrc_flow|mochi|nico_readiness' ;;
  desk)
    spec desk_adapters spec/services/jrc_migrations/go_pure_historical_import_spec.rb
    pattern='service_desk' ;;
  operations)
    run crm_database env POSTGRES_DATABASE=gopure_crm_r2_test bundle exec rails db:create
    spec crm_cycle -r ./scripts/qa/gopure/crm_r2.rb spec/migrations/jrc_crm_commercial_cycle_spec.rb
    run commercial_input ruby scripts/qa/commercial/input_test.rb
    run eager bundle exec rails runner 'Rails.application.eager_load!; abort unless JrcCampaigns::DispatchStepJob < ApplicationJob'
    pattern='jrc_operations|jrc_customers|/crm/|customer_relationships|master_api|jrc_approvals|api_controller_spec|super_admin/accounts_controller|project|jrc_crm|contact_center|automation|inbox_policy|proposal' ;;
  channels)
    run window_backend ruby scripts/qa/whatsapp24h/services_test.rb
    pattern='canned_responses|enterprise/models/inbox|whatsapp|evolution|calling|webhook|sidekiq|storage|email|mailer' ;;
  conversations) pattern='conversation|contacts?' ;;
  browser)
    run panel timeout 240 node scripts/qa/gopure/panel.mjs
    run compiled node_modules/.bin/vite build --mode test
    run product timeout 300 bash scripts/qa/gopure/product.sh
    exit "$failure" ;;
  storage)
    bundle exec sidekiq -e test -r ./scripts/qa/gopure/storage.rb -q isolated_storage -c 1 >"$out/worker.log" 2>&1 &
    worker=$!
    trap 'kill -TERM "$worker" 2>/dev/null || true; wait "$worker" || true' EXIT
    run storage bundle exec ruby scripts/qa/gopure/storage.rb
    exit "$failure" ;;
  *) exit 2 ;;
esac
mapfile -t files < <(find spec -type f -name '*_spec.rb' | grep -Ei "$pattern" | grep -Ev '/(jrc_nico/delegation_commercial|migrations/extend_jrc_nico_helpdesk_delivery|jrc_migrations/go_pure_historical_import|migrations/jrc_crm_commercial_cycle)_spec.rb$' | sort)
(( ${#files[@]} > 0 )) || exit 3
# Never mix committed concurrency fixtures with transactional examples.
regular=()
committed=()
gates=()
for f in "${files[@]}"; do
  if grep -q JRC_NICO_GATE_CONCURRENCY "$f"; then
    gates+=("$f")
  elif [[ $1 =~ ^(operations|channels|desk|nico)$ ]] && grep -Eq 'JrcServiceDeskConcurrency|:sd_concurrency|JRC_SD_(INTEGRATED_)?CONCURRENCY' "$f"; then
    committed+=("$f")
  else
    regular+=("$f")
  fi
done
(( ${#regular[@]} + ${#committed[@]} + ${#gates[@]} == ${#files[@]} )) || exit 3
files=("${regular[@]}")
for ((i=0; i<${#files[@]}; i+=35)); do
  spec "$1-$i" "${files[@]:i:35}"
done
if (( ${#gates[@]} )); then
  export POSTGRES_DATABASE=jrc_nico_gate_test JRC_NICO_GATE_CONCURRENCY=1 DB_POOL_SIZE=20
  run gate_db bundle exec rails db:create db:schema:load
  spec gate "${gates[@]}"
fi
if (( ${#committed[@]} )); then
  export POSTGRES_DATABASE=jrc_rel_sd_r345_concurrency_test JRC_SD_CONCURRENCY=1 DB_POOL_SIZE=20
  if [[ $1 == desk ]]; then
    export POSTGRES_DATABASE=jrc_sd_bc_portal_concurrency_20261025_test JRC_SD_INTEGRATED_CONCURRENCY=1
  fi
  run disposable bundle exec rails db:create db:schema:load
  spec committed "${committed[@]}"
fi
exit "$failure"
