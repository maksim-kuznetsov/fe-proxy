#!/bin/bash
# Восстановление VPS-шлюза. Запускать НА VPS от root, из каталога vps-gateway/.
# Идемпотентно. Требует уже выпущенные сертификаты sync1 (certbot) для локального сайта.
set -euo pipefail
cd "$(dirname "$0")"

echo "--- stream module ---"
if ! ls /etc/nginx/modules-enabled/ 2>/dev/null | grep -q 'mod-stream'; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq libnginx-mod-stream
fi

echo "--- nginx.conf: stream include ---"
if ! grep -q 'streams.d' /etc/nginx/nginx.conf; then
    cat nginx.conf.tail >> /etc/nginx/nginx.conf
fi

echo "--- install configs ---"
mkdir -p /etc/nginx/streams.d
cp streams.d/gateway.conf /etc/nginx/streams.d/gateway.conf
cp sites-available/gateway /etc/nginx/sites-available/gateway
cp sites-available/default /etc/nginx/sites-available/default
cp sites-available/sync1 /etc/nginx/sites-available/sync1
ln -sf /etc/nginx/sites-available/gateway /etc/nginx/sites-enabled/gateway
ln -sf /etc/nginx/sites-available/default /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/sync1 /etc/nginx/sites-enabled/sync1

echo "--- ufw ---"
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi active; then
    ufw allow 80/tcp || true
    ufw allow 443/tcp || true
    ufw allow 8443/tcp || true
fi

nginx -t
systemctl reload nginx
echo "VPS gateway installed."
