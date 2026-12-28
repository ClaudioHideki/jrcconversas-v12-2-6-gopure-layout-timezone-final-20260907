#!/usr/bin/env bash
set -euo pipefail
image=$IMAGE
mkdir -p tmp/isolated-qa
docker network create --internal isolated-check
docker network connect --alias qa-db isolated-check "$DB_SERVICE"
docker network connect --alias qa-cache isolated-check "$CACHE_SERVICE"
export QA_PASSWORD="Qa9!$(openssl rand -hex 14)"
runtime=(--network isolated-check
  -e RAILS_ENV=production
  -e POSTGRES_HOST=qa-db
  -e POSTGRES_USERNAME=postgres
  -e POSTGRES_PASSWORD=qa-only
  -e POSTGRES_DATABASE=gopure_image_smoke
  -e REDIS_URL=redis://qa-cache:6379/0
  -e SECRET_KEY_BASE=isolated-image-smoke-not-for-production-20261020
  -e FRONTEND_URL=http://qa-app:3010 -e GOPURE_FIXTURE=offline
  -v "$PWD/scripts/qa/gopure:/qa:ro" -v "$PWD/scripts/qa/gopure/offline.rb:/app/config/initializers/zz_qa.rb:ro"
  -e FORCE_SSL=false
  -e NICO_MODE=fixture
  -e JRC_CAMPAIGNS_EVOLUTION_CONNECTORS=[]
  -e RAILS_LOG_TO_STDOUT=true)


app=gopure-evolution-rails-smoke
worker=gopure-evolution-sidekiq-smoke
docker run --rm --network none "$image" bundle exec ruby -rvips -e 'jpeg = Vips::Image.black(2, 2).jpegsave_buffer; abort "JPEG codec unavailable" unless jpeg.start_with?("\xFF\xD8".b); puts "Production JPEG codec ready"'
echo migrations
docker run --rm "${runtime[@]}" "$image" bundle exec rails db:migrate db:abort_if_pending_migrations
echo fixtures
export QA_IDS IMAGE_QA=1
QA_IDS=$(docker run --rm "${runtime[@]}" -e QA_PASSWORD "$image" bundle exec rails runner /qa/fixture.rb | sed -n 's/^QA_IDS=//p')
test -n "$QA_IDS"
docker run -d --name "$app" --network-alias qa-app "${runtime[@]}" "$image" bundle exec rails server -b 0.0.0.0 -p 3010
ready() {
  export QA_ORIGIN
  QA_ORIGIN="http://$(docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$app"):3010"
  curl --noproxy '*' --retry 45 --retry-connrefused --retry-delay 2 -fsS "$QA_ORIGIN/api" | ruby -rjson -e 's=JSON.parse(STDIN.read);abort unless s["data_services"]=="ok" && s["queue_services"]=="ok"'
}
ready
echo browser
node scripts/qa/gopure/product.mjs
echo worker
docker run -d --name "$worker" "${runtime[@]}" "$image" bundle exec sidekiq -r ./config/environment.rb -C config/sidekiq.yml
sleep 25
docker exec "$worker" bundle exec rails runner 'require "sidekiq/api"; abort unless Sidekiq::ProcessSet.new.any?'
echo restart
docker restart -t 30 "$worker" "$app"
ready
echo recovery
docker exec "$app" bundle exec rails runner /qa/image_verify.rb
