#!/bin/bash
# Stops the test instances. Their data stays in build/testserver; delete that folder to
# start over from empty instances.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ENV="$(cd "$HERE/../.." && pwd)/build/testserver/.env"
docker compose --env-file "$ENV" -f "$HERE/docker-compose.yml" down
