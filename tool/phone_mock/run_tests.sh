#!/usr/bin/env bash
set -euo pipefail

# This fixture is deliberately isolated from Supabase's normal database and
# must never be installed on a hosted project or a shared test environment.
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
container_name="soko-phone-verification-test-$$"
work_dir="$(mktemp -d)"
cleanup() {
  docker rm -f "$container_name" >/dev/null 2>&1 || true
  rm -rf "$work_dir"
}
trap cleanup EXIT

docker run -d --name "$container_name" -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16-alpine >/dev/null
for _ in {1..30}; do
  if docker exec "$container_name" pg_isready -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container_name" pg_isready -U postgres >/dev/null
docker exec "$container_name" psql -U postgres -v ON_ERROR_STOP=1 -q \
  -c 'CREATE ROLE anon' -c 'CREATE ROLE authenticated' -c 'CREATE DATABASE soko_phone_mock_test'
# Verify a production-style database cannot install even the first mock object.
if docker exec -i "$container_name" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q \
  < "$repo_root/tool/phone_mock/fixture.sql" > /dev/null 2>&1; then
  echo 'Mock fixture unexpectedly installed outside the dedicated test database' >&2
  exit 1
fi
docker exec "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -q \
  -c 'CREATE SCHEMA auth' \
  -c "CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS \$\$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid \$\$" \
  -c 'GRANT USAGE ON SCHEMA auth TO authenticated, anon' \
  -c 'CREATE TABLE public.kyc_profiles(user_id uuid PRIMARY KEY, phone_verified boolean NOT NULL DEFAULT false)'
docker exec -i "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -q \
  < "$repo_root/supabase/migrations/20261122100000_phone_verification_service_status.sql"
docker exec -i "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -q \
  < "$repo_root/tool/phone_mock/fixture.sql"
docker exec -i "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -q \
  < "$repo_root/tool/phone_mock/regression.sql" >/dev/null

# Competing confirmations of the same code cannot both succeed.
test_uid='aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
challenge="$(docker exec "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -qAt \
  -c "SET request.jwt.claim.sub='$test_uid'; SET ROLE authenticated; SELECT public.phone_mock_start('+255700000003','onboarding')->>'challenge_id'")"
code="$(docker exec "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -qAt \
  -c "SET request.jwt.claim.sub='$test_uid'; SET ROLE authenticated; SELECT public.phone_mock_read_code('$challenge')->>'code'")"
for test_num in 1 2; do
  docker exec "$container_name" psql -U postgres -d soko_phone_mock_test -v ON_ERROR_STOP=1 -qAt \
    -c "SET request.jwt.claim.sub='$test_uid'; SET ROLE authenticated; SELECT public.phone_mock_verify('$challenge','$code')->>'status'" \
    > "$work_dir/$test_num" &
done
wait
printf 'used\nverified\n' > "$work_dir/expected"
cat "$work_dir/1" "$work_dir/2" | sort > "$work_dir/actual"
diff -u "$work_dir/expected" "$work_dir/actual"
printf 'Phone mock isolation, authorization, lifecycle and concurrent verification tests passed.\n'
