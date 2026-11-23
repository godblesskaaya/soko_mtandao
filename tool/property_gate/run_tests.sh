#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
container_name="soko-property-gate-test-$$"
cleanup() { docker rm -f "$container_name" >/dev/null 2>&1 || true; }
trap cleanup EXIT
docker run -d --name "$container_name" -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16-alpine >/dev/null
for _ in {1..30}; do
  if docker exec "$container_name" pg_isready -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container_name" pg_isready -U postgres >/dev/null
docker exec -i "$container_name" psql -U postgres -v ON_ERROR_STOP=1 -q < "$repo_root/tool/property_gate/fixture.sql"
docker exec -i "$container_name" psql -U postgres -v ON_ERROR_STOP=1 -q < "$repo_root/supabase/migrations/20261122111000_property_due_diligence.sql"
docker exec -i "$container_name" psql -U postgres -v ON_ERROR_STOP=1 -q < "$repo_root/tool/property_gate/regression.sql" >/dev/null
printf 'Property creation, review, listing and booking gate checks passed.\n'
