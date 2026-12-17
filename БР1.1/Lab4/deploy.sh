#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
COMPOSE=(docker compose --project-name rentease-lab4 --file "${SCRIPT_DIR}/docker-compose.yml" --env-file "${ENV_FILE}")

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  echo "Docker Engine and the Docker Compose plugin are required. Run ./setup-server.sh first." >&2
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  if command -v sudo >/dev/null 2>&1 && sudo docker info >/dev/null 2>&1; then
    COMPOSE=(sudo docker compose --project-name rentease-lab4 --file "${SCRIPT_DIR}/docker-compose.yml" --env-file "${ENV_FILE}")
  else
    echo "Cannot access the Docker daemon. Check that Docker is running or that this user can run sudo docker." >&2
    exit 1
  fi
fi

if [[ ! -f "${ENV_FILE}" ]]; then
  if ! command -v openssl >/dev/null 2>&1; then
    echo "OpenSSL is required to generate application secrets. Install it before deploying." >&2
    exit 1
  fi
  umask 077
  {
    printf 'JWT_SECRET=%s\n' "$(openssl rand -hex 32)"
    printf 'RABBITMQ_PASSWORD=%s\n' "$(openssl rand -hex 24)"
  } >"${ENV_FILE}"
  chmod 600 "${ENV_FILE}"
  echo "Created ${ENV_FILE} with randomly generated secrets (permissions 0600)."
fi

echo "Validating Compose configuration..."
"${COMPOSE[@]}" config --quiet

echo "Building RentEase one service at a time to limit peak server memory."
for service in identity-service property-service booking-service contract-service communication-service review-service api-gateway; do
  echo "Building ${service}..."
  COMPOSE_PARALLEL_LIMIT=1 "${COMPOSE[@]}" build "${service}"
done

echo "Starting RentEase containers..."
"${COMPOSE[@]}" up --no-build --detach --remove-orphans

echo "Waiting for the API gateway at http://127.0.0.1:8050/api/v1/health ..."
if ! curl --retry 20 --retry-all-errors --retry-delay 3 --max-time 5 --fail --silent --show-error http://127.0.0.1:8050/api/v1/health; then
  echo "Gateway did not become healthy within about 60 seconds. Recent Compose logs:" >&2
  "${COMPOSE[@]}" logs --tail 100 >&2
  exit 1
fi
echo
echo "RentEase gateway is responding."
