# fe-proxy — вход в домашние сервисы

Публичный вход для домашних сервисов (doska, mywishes) через **VPS-шлюз**,
который проксирует в дом, где TLS завершает **edge (Caddy)** на Proxmox.

```
клиент ──80/443/8443──> VPS 194.87.239.46 (nginx)
                         ├─ 443, 8443 : stream+SNI → дом:8443 → edge (TLS)
                         └─ 80        : http        → дом:80   → edge (ACME/редирект)
                                   │
 клиент ──(sync1)──> VPS (локальный nginx :9443)
```

## Текущее состояние

| Что | Значение |
| --- | --- |
| VPS-шлюз | `root@194.87.239.46`, Ubuntu 24.04, системный nginx (+ `libnginx-mod-stream`) |
| Внешние порты VPS | `80`, `443`, `8443` |
| VPS → дом | `443/8443 → 95.105.16.47:8443` (SNI `doska.*`/`wish.*`), `80 → 95.105.16.47:80` |
| Дом-роутер | `80 → edge:80`, `8443 → edge:443` (порт `443` дома занят xray — не трогаем) |
| Home edge | LXC **111** `edge`, Debian 13, IP `192.168.2.250`, Caddy |
| Печатает TLS | Caddy на edge (сертификаты Let's Encrypt, HTTP-01 через :80) |
| Реальный IP клиента | передаётся `PROXY protocol` (VPS → edge) |

Upstream'ы edge: `doska → 192.168.2.195:8080`, `mywishes → 192.168.2.251:8080`.

Домены: `https://doska.мкузнецов.рф`, `https://wish.мкузнецов.рф` (стандартный 443;
старые ссылки `:8443` тоже работают). A-записи указывают на **VPS** (`194.87.239.46`).

## Файлы

| Файл | Куда |
| --- | --- |
| `Caddyfile` | home edge: `/etc/caddy/Caddyfile` |
| `edge.env` | home edge: `/etc/caddy/edge.env` (домены + LAN-адреса, без секретов) |
| `override.conf` | home edge: `/etc/systemd/system/caddy.service.d/override.conf` |
| `install-edge.sh` | запуск на PVE (создаёт LXC + Caddy) |
| `vps-gateway/nginx-stream.conf` | VPS: `/etc/nginx/streams.d/gateway.conf` |
| `vps-gateway/nginx-http.conf` | VPS: `/etc/nginx/sites-available/gateway` |
| `router-forward.sh` | дом-роутер (OpenWrt): `80→edge:80`, `8443→edge:443` |

## Восстановление

### Home edge
На PVE (`root@192.168.2.236`), из этой папки: `bash install-edge.sh` (создаёт LXC 111,
ставит Caddy, кладёт Caddyfile/edge.env/override, запускает).

### VPS-шлюз
На VPS (`root@194.87.239.46`):
1. `apt install libnginx-mod-stream` (если нет).
2. В `/etc/nginx/nginx.conf` добавить: `stream { include /etc/nginx/streams.d/*.conf; }`.
3. Положить `vps-gateway/nginx-stream.conf` → `/etc/nginx/streams.d/gateway.conf`.
4. Положить `vps-gateway/nginx-http.conf` → `/etc/nginx/sites-available/gateway`, симлинк в `sites-enabled/`.
5. `default` сделать минимальным (`return 404`); sync1 перевести на `listen 127.0.0.1:9443 ssl proxy_protocol;` + `set_real_ip_from 127.0.0.1; real_ip_header proxy_protocol;`.
6. `nginx -t && systemctl reload nginx`. Открыть `80/443/8443` в ufw.

### Роутер дома
`sh router-forward.sh` (переводит `80`/`8443` на edge).

## Проверка

```bash
curl -fsS https://wish.мкузнецов.рф/health           # {"status":"ok"}
curl -fsS https://doska.мкузнецов.рф/api/health
curl -fsS https://wish.мкузнецов.рф:8443/health       # старые ссылки
curl -I  http://wish.мкузнецов.рф                     # 302 → https://wish.…/
```

## Важные нюансы

- **VPS = L4 (stream), сертификаты на edge.** Не терминируем TLS на VPS; домены идут по SNI на home:8443.
- **PROXY protocol:** VPS `proxy_protocol on`, edge принимает его в `servers :443` с `allow 194.87.239.46/32`. Без `allow` Caddy игнорирует заголовок (fallback `ignore`), и клиенты выглядели бы как VPS.
- **Не задавать `https_port` на edge** (иначе Caddy уйдёт в TLS-ALPN на нестандартном порту и LE не выпустит сертификат). HTTP-редирект на edge ведёт на стандартный `https://{host}`.
- **ZeroSSL не принимает `.рф`** — работает Let's Encrypt (HTTP-01).
- **sync1** обслуживает локальный nginx VPS на `127.0.0.1:9443`; наружу его отдаёт stream.
