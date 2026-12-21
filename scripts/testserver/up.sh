#!/bin/bash
# Starts the test instances. First run makes random passwords and the Lemmy configs in
# build/testserver (git ignores it); later runs reuse them. Pass a simulator UDID to make
# that simulator trust the instances' HTTPS certificate.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
DATA="$ROOT/build/testserver"
mkdir -p "$DATA"
ENV="$DATA/.env"

if [ ! -f "$ENV" ]; then
  rand() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c "$1"; }
  {
    echo "DATA=$DATA"
    echo "DB_PASSWORD=$(rand 24)"
    echo "PICTRS_KEY=$(rand 32)"
    echo "ADMIN_PASSWORD=$(rand 20)"
  } > "$ENV"
  chmod 600 "$ENV"
fi
# shellcheck disable=SC1090
source "$ENV"

config() { # name database pictrs extra-setup-lines database-key
  cat <<HJSON
{
  hostname: "$1.localhost"
  bind: "0.0.0.0"
  port: 8536
  tls_enabled: true
  database: { $5: "postgres://lemmy:$DB_PASSWORD@postgres:5432/$2" }
  pictrs: { url: "http://$3:8080/", api_key: "$PICTRS_KEY" }
  setup: {
    admin_username: "admin"
    admin_password: "$ADMIN_PASSWORD"
    site_name: "Test $1"
$4
  }
}
HJSON
}
# 0.19 calls the database address "uri", 1.0 calls it "connection".
config lemmy19 lemmy19 pictrs19 "" uri > "$DATA/lemmy19.hjson"
# 1.0 would otherwise start by contacting real instances it knows of.
config lemmy10 lemmy10 pictrs10 "    bootstrap_instances: []" connection > "$DATA/lemmy10.hjson"
mkdir -p "$DATA/pictrs19" "$DATA/pictrs10" "$DATA/caddy"

docker compose --env-file "$ENV" -f "$HERE/docker-compose.yml" up -d

if [ "${1:-}" != "" ]; then
  CERT="$DATA/caddy/caddy/pki/authorities/local/root.crt"
  for _ in $(seq 1 30); do [ -f "$CERT" ] && break; sleep 1; done
  xcrun simctl keychain "$1" add-root-cert "$CERT"
  echo "Simulator $1 now trusts the test instances."
fi
echo "Admin: admin / see ADMIN_PASSWORD in $ENV"
