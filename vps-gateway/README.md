# VPS-шлюз (nginx, L4/SNI)

Публичный вход для домашних сервисов на VPS `194.87.239.46`. TLS **не** терминирует —
он только маршрутизирует по SNI на домашний edge и отдаёт `:80` в дом.

```
443/8443 (stream, ssl_preread) ── doska.*/wish.* ──> 95.105.16.47:8443 (home edge, TLS)
                               └─ default        ──> 127.0.0.1:9443 (локальный nginx, sync1)
80 (http)                       ── doska.*/wish.* ──> 95.105.16.47:80  (ACME edge + редирект)
```

## Файлы (куда на VPS)

| Файл | Куда |
| --- | --- |
| `nginx.conf.tail` | дописать в конец `/etc/nginx/nginx.conf` |
| `streams.d/gateway.conf` | `/etc/nginx/streams.d/gateway.conf` |
| `sites-available/gateway` | `/etc/nginx/sites-available/gateway` (+ симлинк) |
| `sites-available/default` | `/etc/nginx/sites-available/default` (минимальный 404) |
| `sites-available/sync1` | `/etc/nginx/sites-available/sync1` |

## Установка

На VPS от root: `bash install-vps.sh` (ставит `libnginx-mod-stream`, раскладывает конфиги,
включает симлинки, открывает ufw, `nginx -t` + reload).

## Проверка

```bash
W=wish.xn--b1affljii0b4a.xn--p1ai
curl -sk --resolve $W:443:127.0.0.1 https://$W/health   # {"status":"ok"} (через edge)
curl -sk --resolve $W:8443:127.0.0.1 https://$W:8443/health
```

## Нюансы

- **`proxy_protocol on`** обязателен: edge в `fe-proxy/Caddyfile` принимает PROXY protocol
  (`servers :443` + `allow 194.87.239.46/32`), иначе реальный IP клиента теряется.
- **`ssl_preread`** — обязательный; `map` по `$ssl_preread_server_name`.
- Локальный `sync1` слушает `127.0.0.1:9443 ssl proxy_protocol` (+ `set_real_ip_from 127.0.0.1`),
  чтобы принимать PROXY от stream.
- Порт `443` в stream нельзя совмещать с http-слушателем на `443` — sync1 нужно унести на `:9443`.
- Порт `8080`/`8443` на VPS наружу для этого не нужны, кроме `80/443/8443` (stream).
