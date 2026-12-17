#!/usr/bin/env bash
set -Eeuo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run this script with sudo: sudo ./configure-nginx.sh" >&2
  exit 1
fi

NGINX_DIR="/etc/nginx"
SITES_AVAILABLE="${NGINX_DIR}/sites-available"
SITES_ENABLED="${NGINX_DIR}/sites-enabled"
CONF_D="${NGINX_DIR}/conf.d"
SITE_NAME="rentease-lab4.conf"
SITE_FILE="${SITES_AVAILABLE}/${SITE_NAME}"
SOURCE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/nginx/rentease-lab4.conf"

if [[ ! -f "${SOURCE_FILE}" ]]; then
  echo "Nginx template not found: ${SOURCE_FILE}" >&2
  exit 1
fi

mkdir -p "${SITES_AVAILABLE}" "${SITES_ENABLED}" "${CONF_D}"
ACTIVE_CONFIGS=("${SITES_ENABLED}"/*.conf "${SITES_ENABLED}"/* "${CONF_D}"/*.conf)

for config in "${ACTIVE_CONFIGS[@]}"; do
  [[ -f "${config}" ]] || continue
  if grep -Eq '^[[:space:]]*listen[[:space:]]+(\[::\]:)?87([[:space:];]|$)' "${config}"; then
    if grep -Eq 'proxy_pass[[:space:]]+http://127\.0\.0\.1:8050([/;[:space:]]|$)' "${config}"; then
      echo "An active Nginx site already listens on port 87 and proxies to 127.0.0.1:8050 (${config}); leaving it unchanged."
      nginx -t
      systemctl reload nginx
      exit 0
    fi
    echo "Refusing to replace or conflict with the existing port-87 Nginx site: ${config}" >&2
    echo "Update that site's proxy_pass to http://127.0.0.1:8050/ after confirming it is safe." >&2
    exit 1
  fi
done

install -m 0644 "${SOURCE_FILE}" "${SITE_FILE}"
ln -sfn "${SITE_FILE}" "${SITES_ENABLED}/${SITE_NAME}"
nginx -t
systemctl reload nginx
echo "Nginx reverse proxy configured on port 87 -> 127.0.0.1:8050."
