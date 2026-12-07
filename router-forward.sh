#!/bin/sh
# Проброс портов на роутере (OpenWrt) на edge-прокси: 80→edge:80, 8443→edge:443.
# Запускать НА роутере от root. Идемпотентно (по именам redirect-секций),
# делает бэкап /etc/config/firewall. Порт 443 НЕ трогаем (занят xray).
#
# Переопределяемо: EDGE_IP=192.168.2.250
set -e
EDGE_IP="${EDGE_IP:-192.168.2.250}"

ts=$(date +%s)
cp /etc/config/firewall "/root/firewall.$ts.bak"
echo "backup: /root/firewall.$ts.bak"

i=0
while : ; do
  name=$(uci get "firewall.@redirect[$i].name" 2>/dev/null) || break
  case "$name" in
    doska-http)
      uci set "firewall.@redirect[$i].dest_ip=$EDGE_IP"
      uci set "firewall.@redirect[$i].dest_port=80" ;;
    doska-https-alt)
      uci set "firewall.@redirect[$i].dest_ip=$EDGE_IP"
      uci set "firewall.@redirect[$i].dest_port=443" ;;
  esac
  i=$((i+1))
done

uci commit firewall
/etc/init.d/firewall reload
sleep 1

i=0
while : ; do
  name=$(uci get "firewall.@redirect[$i].name" 2>/dev/null) || break
  case "$name" in
    doska-*) echo "$name -> $(uci get firewall.@redirect[$i].dest_ip):$(uci get firewall.@redirect[$i].dest_port) (wan $(uci get firewall.@redirect[$i].src_dport))";;
  esac
  i=$((i+1))
done
echo "Готово."
