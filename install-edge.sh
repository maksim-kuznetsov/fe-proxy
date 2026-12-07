#!/bin/bash
# Восстановление edge-прокси (Caddy) на хосте Proxmox.
# Запускать НА ХОСТЕ PVE от root, из каталога с этим файлом (рядом лежат
# Caddyfile, edge.env, override.conf). Идемпотентно: существующий CT 111 не трогает.
#
# Переопределяемые переменные:
#   CTID=111  EDGE_IP=192.168.2.250  GW=192.168.2.1  TEMPLATE=local:vztmpl/debian-13-standard_13.1-2_amd64.tar.zst
set -euo pipefail
cd "$(dirname "$0")"

CTID="${CTID:-111}"
EDGE_IP="${EDGE_IP:-192.168.2.250}"
GW="${GW:-192.168.2.1}"
TEMPLATE="${TEMPLATE:-local:vztmpl/debian-13-standard_13.1-2_amd64.tar.zst}"

for f in Caddyfile edge.env override.conf; do
  [ -f "$f" ] || { echo "нет файла $f рядом со скриптом" >&2; exit 1; }
done

if pct status "$CTID" >/dev/null 2>&1; then
  echo "CT $CTID уже существует — конфиг обновлю, create пропускаю"
else
  pct create "$CTID" "$TEMPLATE" \
    --hostname edge --cores 1 --memory 512 --swap 256 \
    --rootfs local-lvm:4 \
    --net0 "name=eth0,bridge=vmbr0,ip=${EDGE_IP}/24,gw=${GW}" \
    --nameserver "$GW" --features nesting=1 --unprivileged 0 --onboot 1
fi
pct start "$CTID" || true
sleep 5

echo "--- установка Caddy ---"
pct exec "$CTID" -- bash -lc 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq && apt-get install -y -qq curl gnupg apt-transport-https ca-certificates debian-keyring debian-archive-keyring'
pct exec "$CTID" -- bash -lc 'curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg && curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt > /etc/apt/sources.list.d/caddy-stable.list && apt-get update -qq && apt-get install -y -qq caddy'

echo "--- конфигурация ---"
pct exec "$CTID" -- mkdir -p /etc/systemd/system/caddy.service.d
pct push "$CTID" ./Caddyfile /etc/caddy/Caddyfile
pct push "$CTID" ./edge.env /etc/caddy/edge.env
pct push "$CTID" ./override.conf /etc/systemd/system/caddy.service.d/override.conf

pct exec "$CTID" -- bash -lc 'set -a; . /etc/caddy/edge.env; set +a; caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile'
pct exec "$CTID" -- systemctl daemon-reload
pct exec "$CTID" -- systemctl enable --now caddy
pct exec "$CTID" -- systemctl restart caddy
sleep 2
pct exec "$CTID" -- systemctl is-active caddy
echo "Готово. Дальше: проброс портов на роутере (router-forward.sh) и A-записи доменов."
