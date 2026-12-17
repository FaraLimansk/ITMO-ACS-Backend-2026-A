#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${EUID}" -eq 0 ]]; then
  SUDO=""
else
  SUDO="sudo"
fi

if [[ ! -r /etc/os-release ]]; then
  echo "Cannot identify the Linux distribution (/etc/os-release is missing)." >&2
  exit 1
fi
# shellcheck disable=SC1091
source /etc/os-release

case "${ID:-}" in
  ubuntu|debian) ;;
  *)
    echo "This setup script supports Ubuntu and Debian; detected '${ID:-unknown}'." >&2
    exit 1
    ;;
esac

if [[ -z "${VERSION_CODENAME:-}" ]]; then
  echo "The distribution does not provide VERSION_CODENAME; configure the Docker repository manually." >&2
  exit 1
fi

echo "Installing Nginx, Docker Engine, the Compose plugin, curl and OpenSSL on ${PRETTY_NAME:-$ID}."
${SUDO} apt-get update
${SUDO} apt-get install -y ca-certificates curl gnupg nginx openssl

${SUDO} install -m 0755 -d /etc/apt/keyrings
${SUDO} curl -fsSL "https://download.docker.com/linux/${ID}/gpg" \
  -o /etc/apt/keyrings/docker.asc
${SUDO} chmod a+r /etc/apt/keyrings/docker.asc

ARCH="$(dpkg --print-architecture)"
${SUDO} tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/${ID}
Suites: ${VERSION_CODENAME}
Components: stable
Architectures: ${ARCH}
Signed-By: /etc/apt/keyrings/docker.asc
EOF

${SUDO} apt-get update
${SUDO} apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
${SUDO} systemctl enable --now docker nginx

echo
docker --version
docker compose version
nginx -v
${SUDO} nginx -t
echo
echo "Dependencies are ready. Existing Nginx site files were not overwritten."
echo "Check the active :87 proxy with: sudo nginx -T | grep -E 'listen 87|proxy_pass'"
echo "Do not add this account to the docker group unless root-equivalent Docker access is intended."
