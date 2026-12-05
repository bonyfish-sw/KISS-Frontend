---
kind: agents
---

# Project Guidelines

kiss-frontend is an HTTP server for a PHP frontend. nginx serves files and PHP-FPM runs `.php` scripts. There is no application backend, no database, and no front controller. Visitor stats are computed on this machine from the nginx access log. Nothing is sent to a third-party analytics service.

Human setup, ports, and profile behavior are in `README.md`. Operator settings are in `.env.example`. Copy that file to `.env`, and copy `ftp-users.example` to the path in `FTP_USERS_FILE`, before starting. `.env` and the FTP accounts file are gitignored. Do not commit them, and do not commit a real `SFTP_PASSWORD`.

## Commands

From this repository, with Docker Compose installed:

```sh
docker compose up -d --wait
docker compose down
```

With the pinned CLI from `mise.toml`:

```sh
mise trust
mise install
mise run up
mise run down
```

`mise run config` renders the Compose file. `PHP_VERSION` and `COMPOSE_VERSION` in `.env` stay aligned with the defaults in `mise.toml`.

There is no test suite. After a Compose or listen change, render the config and check the health URL:

```sh
curl -fsS "http://127.0.0.1:${HTTP_PORT}/healthz.php"
```

`/healthz.php` and `/healthz` are not written to the access log.

## Stack

Services in `compose.yaml`:

- `php` and `web` always run.
- Profile `analytics` runs `goaccess` and `analytics`.
- Profile `ftp` runs `ftp`.
- Profile `sftp` runs `sftp`.

`COMPOSE_PROFILES` in `.env.example` is `analytics,ftp,sftp`. Leave a profile out of that list to disable it. Do not add a service or profile this file does not already define unless the change request says to.

Every service uses `network_mode: host`. Do not add a Compose network. A private network makes the daemon set `net.ipv4.ip_unprivileged_port_start` while the container is created, and that fails where `/proc/sys` is restricted.

PHP-FPM listens on `127.0.0.1` only, at `PHP_FPM_PORT` (default `9000`). nginx proxies an existing `.php` file to that same port. Any other request for a missing path returns 404.

`WEB_CONTENT_DIR` is mounted into nginx and PHP-FPM. It is not copied into an image. The default `./public` is a placeholder page. `WEB_CONTENT_MODE` is `ro` unless it is set to `rw`. FTP uploads into `FTP_UPLOAD_DIR` and SFTP uploads into `SFTP_UPLOAD_DIR`. nginx does not serve those directories.

`HTTP_BIND=0.0.0.0` listens on every IPv4 interface and, when IPv6 is available, on `[::]`. Any other `HTTP_BIND`, including `127.0.0.1`, is that address only. `SFTP_BIND=0.0.0.0` does the same. Analytics, FTP, and SFTP stay on `127.0.0.1` unless `ANALYTICS_BIND`, `FTP_BIND`, or `SFTP_BIND` changes. Host networking does not open the host firewall.

## Profiles

`analytics` rebuilds an HTML report from `NGINX_LOG_DIR/access.log` every `ANALYTICS_REFRESH_SECONDS` (1 to 60) and serves it on `ANALYTICS_BIND:ANALYTICS_PORT`. The default bind is loopback. The report includes client IP addresses.

`ftp` is passive-mode vsftpd into `FTP_UPLOAD_DIR`. Accounts are lines in the file named by `FTP_USERS_FILE`: `user:password[:uid[:directory]]`. `directory` is relative to `FTP_UPLOAD_DIR`. When `uid` is omitted, the first free id from 1000 upward is used, and the group id matches it. `uid` must not be 0. A password may contain only letters, digits, and `.` `_` `@` `%` `+` `=` `,` `-` `!`. `FTP_PASV_ADDRESS` must be an address the client can open. The example password `change-me` is only for a server bound to localhost.

`sftp` is OpenSSH SFTP into `SFTP_UPLOAD_DIR`, not FTP. The default port is `2222`, not `22`, because host networking would otherwise bind the host's administrative SSH port. Set `SFTP_PASSWORD`, `SFTP_PUBLIC_KEY`, or both. `SFTP_PASSWORD` cannot contain whitespace. `SFTP_UID` and `SFTP_GID` must not be 0. The example password `change-me` is only for a server bound to localhost.

## Conventions

- Entrypoints are POSIX `sh` and start with `set -eu`.
- PHP uses `declare(strict_types=1);`.
- `data/` (logs, the stats report, and SFTP host keys) and the default accounts file `ftp-users` are gitignored.
- Image tags live in `.env.example`. Do not add a database, an application framework, or a third-party analytics client.
