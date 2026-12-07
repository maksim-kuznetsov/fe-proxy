# fe-proxy — общий edge-прокси (Caddy) для домашних сервисов

Входной reverse-proxy на хосте Proxmox: принимает внешние HTTPS-соединения,
сам выпускает/продлевает сертификаты Let's Encrypt и проксирует по домену на
внутренние upstream'ы в LAN. Обслуживает **doska** и **mywishes**.

## Текущее состояние (на случай восстановления)

| Что | Значение |
| --- | --- |
| Proxmox-хост | `root@192.168.2.236` |
| Контейнер | LXC **111**, hostname `edge`, Debian 13, 1 vCPU / 512 МБ / 4 ГБ |
| LAN-IP edge | `192.168.2.250` |
| Caddy | 2.11.x (apt, systemd `caddy`) |
| Слушает | внутренние `:80` и `:443` |
| Внешний HTTPS | `:8443` (наружу `8443 → edge:443`) |
| Сертификаты | Let's Encrypt, HTTP-01 через порт 80 (внешний `80 → edge:80`) |
| Домены | `doska.xn--b1affljii0b4a.xn--p1ai`, `wish.xn--b1affljii0b4a.xn--p1ai` |

Upstream'ы (web-контейнеры, слушают LAN:8080):

| Домен | Upstream |
| --- | --- |
| `doska.xn--b1affljii0b4a.xn--p1ai` | `192.168.2.195:8080` (VM doska) |
| `wish.xn--b1affljii0b4a.xn--p1ai` | `192.168.2.251:8080` (LXC mywishes) |

Публичные адреса: `https://doska.мкузнецов.рф:8443`, `https://wish.мкузнецов.рф:8443`.

## Файлы в этой папке

| Файл | Куда на edge |
| --- | --- |
| `Caddyfile` | `/etc/caddy/Caddyfile` |
| `edge.env` | `/etc/caddy/edge.env` (без секретов: домены + LAN-адреса) |
| `override.conf` | `/etc/systemd/system/caddy.service.d/override.conf` |
| `install-edge.sh` | запускать на PVE от root (создаёт LXC и ставит Caddy) |
| `router-forward.sh` | запускать на роутере (OpenWrt) от root |

## Восстановление с нуля

### 1. Edge-контейнер + Caddy

На хосте Proxmox (`root@192.168.2.236`), из этой папки:

```bash
bash install-edge.sh
```

Скрипт создаёт LXC `111` (Debian 13, IP `192.168.2.250`), ставит Caddy из
apt-репозитория, кладёт `Caddyfile`/`edge.env`/`override.conf`, проверяет
конфиг (`caddy validate`) и запускает сервис.

### 2. Проброс портов на роутере

На роутере (`root@192.168.2.1`, OpenWrt), из этой папки:

```bash
sh router-forward.sh
```

Переводит `80 → edge:80` и `8443 → edge:443` (по именам redirect-секций
`doska-http`/`doska-https-alt`). Порт `443` не трогается — он занят xray-reality.
Скрипт сначала делает бэкап `/etc/config/firewall`.

### 3. DNS

A-записи обоих доменов → белый IP (`95.105.16.47`). Без DNS сертификат не выпустится.

### 4. Firewall на хостах приложений

На хосте каждого приложения порт `8080` должен быть доступен **только с edge**:

```bash
sudo ufw allow from 192.168.2.250 to any port 8080 proto tcp
```

## Проверка

```bash
# сертификаты выпущены:
ssh root@192.168.2.236 'pct exec 111 -- journalctl -u caddy -n 50' | grep -i 'certificate obtained'
# сайты отвечают:
curl -fsS https://wish.мкузнецов.рф:8443/health          # {"status":"ok"}
curl -fsS https://doska.мкузнецов.рф:8443/api/health
curl -I  http://wish.мкузнецов.рф                        # 302 → https://…:8443
```

## Важные нюансы

- **Не задавать `https_port 8443`.** Тогда Caddy переключается на TLS-ALPN на
  нестандартном порту, который Let's Encrypt не проверяет, и сертификат не
  выпускается. Правильно: Caddy слушает внутренний `:443`, наружу проброшен
  `8443`, а HTTP-редирект ведёт на `https://{host}:8443` (прописано в `Caddyfile`).
- **`Zerossl` не поддерживает `.рф`** (`rejectedIdentifier`). Работает только
  Let's Encrypt (HTTP-01 на порту 80). Caddy сам перебирает CA.
- **`X-Forwarded-*` перезаписываются** edge'ом (`{remote_host}`/`{scheme}`/`{hostport}`),
  чтобы клиент не мог подделать proto/ip; приложения доверяют заголовкам от
  любого источника и порт `8080` не публикуют наружу.
- Обновление конфига на edge: скопировать `Caddyfile`, затем
  `pct exec 111 -- systemctl reload caddy` (или `restart`).
