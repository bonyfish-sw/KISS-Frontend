# kiss-frontend

HTTP server for a PHP frontend. nginx serves the files and PHP-FPM runs `.php` scripts. There is no application backend and no database.

Visitor stats are computed on this machine from the nginx access log. Nothing is sent to a third-party analytics service.

## Prerequisites

- Docker Engine, with permission to use the daemon
- The Docker Compose plugin (`docker compose`), or [mise](https://mise.jdx.dev/) if you want the pinned Compose CLI and local PHP

## Configure

```sh
cp .env.example .env
cp ftp-users.example ftp-users
```

Edit `.env` and `ftp-users` before starting. Both are gitignored, so passwords are not committed. If you change `FTP_USERS_FILE`, gitignore that path too. SFTP settings stay in `.env`.

| Key | What it changes |
| --- | --- |
| `WEB_CONTENT_DIR` | Host directory mounted as the site document root |
| `WEB_CONTENT_MODE` | `ro` (default) or `rw` |
| `HTTP_BIND`, `HTTP_PORT` | Host address and port nginx listens on |
| `SERVER_NAME` | nginx `server_name` (`_` accepts any host) |
| `PHP_FPM_PORT` | Port PHP-FPM listens on. The address stays `127.0.0.1`. nginx proxies `.php` to that port |
| `TZ` | Log timestamps, PHP `date.timezone`, and the stats report |
| `PHP_VERSION` | `php:<version>-fpm-alpine` and the PHP version mise installs |
| `NGINX_IMAGE`, `GOACCESS_IMAGE`, `FTP_IMAGE`, `SFTP_IMAGE` | Web, analytics, FTP, and the local SFTP image tag |
| `COMPOSE_VERSION` | Compose CLI version mise installs |
| `NGINX_LOG_DIR` | Host path of the nginx access and error logs |
| `COMPOSE_PROFILES` | `analytics` enables stats, `ftp` enables FTP, `sftp` enables SFTP; comma-separate them, or leave empty |
| `ANALYTICS_BIND`, `ANALYTICS_PORT` | Host address and port the stats page listens on |
| `ANALYTICS_DATA_DIR` | Host path of the generated HTML report |
| `ANALYTICS_REFRESH_SECONDS` | How often the report is rebuilt, from 1 to 60 |
| `FTP_UPLOAD_DIR` | Host directory the FTP server uploads into. nginx does not serve it |
| `FTP_BIND`, `FTP_PORT` | Host address and port of the FTP control connection |
| `FTP_PASV_ADDRESS` | Address clients open for passive data connections |
| `FTP_PASV_MIN`, `FTP_PASV_MAX` | Inclusive passive port range bound on the host |
| `FTP_USERS_FILE` | Host path of the FTP accounts file. One account per line. The file is gitignored |
| `SFTP_ALPINE_IMAGE` | Pinned Alpine base of the SFTP image Compose builds |
| `SFTP_UPLOAD_DIR` | Host directory the SFTP server uploads into. nginx does not serve it |
| `SFTP_BIND`, `SFTP_PORT` | Host address and port of OpenSSH SFTP. The default port is `2222`, not `22` |
| `SFTP_USER`, `SFTP_PASSWORD` | Upload account. The password cannot contain whitespace. Empty when using only a key |
| `SFTP_PUBLIC_KEY` | One OpenSSH public key line, quoted. Empty when using only a password |
| `SFTP_UID`, `SFTP_GID` | Owner of `SFTP_UPLOAD_DIR` and of files created over SFTP |
| `SFTP_HOST_KEY_DIR` | Host path where SFTP host keys are generated and reused |
| `COMPOSE_PROJECT_NAME` | Compose project name |

## Content directory

This repository does not contain a website. `WEB_CONTENT_DIR` defaults to `./public`, which has a single placeholder page. Point it at your site's document root, either a path relative to this repository or an absolute path on the host. The directory is mounted into nginx and PHP-FPM. It is not copied into an image. FTP uploads go to `FTP_UPLOAD_DIR`. SFTP uploads go to `SFTP_UPLOAD_DIR`. nginx does not serve those directories.

Files and directories need to be readable by the nginx and PHP users in the containers. `644` for files and `755` for directories is enough. The mount is read-only unless you set `WEB_CONTENT_MODE=rw`. PHP sessions use the container's `/tmp` and do not need the content directory to be writable.

Requests for an existing file are served as-is. Requests for an existing `.php` file are executed. Anything else returns 404. There is no front controller.

## Start

From this repository, with Docker Compose already installed:

```sh
docker compose up -d --wait
```

Or install the pinned tools and start with mise:

```sh
mise trust
mise install
mise run up
```

`mise install` downloads a prebuilt PHP CLI at `PHP_VERSION` and Docker Compose `COMPOSE_VERSION`. The site runs the official `php:<PHP_VERSION>-fpm-alpine` image, so the CLI and the container stay on the same PHP version. Docker Engine itself is not installed by mise. `mise run up` runs the pinned `docker-compose` CLI.

## Network

nginx, PHP-FPM, GoAccess, the stats server, FTP, and SFTP share the host network namespace. nginx listens on `HTTP_BIND:HTTP_PORT`. When `HTTP_BIND` is `0.0.0.0`, it also listens on IPv6 `[::]` so other hosts can connect with either address family. Any other `HTTP_BIND`, including `127.0.0.1`, is that address only. The stats server listens on `ANALYTICS_BIND:ANALYTICS_PORT`. PHP-FPM listens on `127.0.0.1:PHP_FPM_PORT` only (default `9000`), and nginx proxies `.php` there. FTP listens on `FTP_BIND:FTP_PORT`. SFTP listens on `SFTP_BIND:SFTP_PORT`. The SFTP default port is `2222`, not `22`, so it does not take the host's administrative SSH port. Analytics, FTP, and SFTP default to `127.0.0.1`. `SFTP_BIND=0.0.0.0` listens on every IPv4 interface and, when IPv6 is available, on `[::]`.

A private container network would make Docker set `net.ipv4.ip_unprivileged_port_start` while each container is created. Opening that sysctl fails on daemons where `/proc/sys` is restricted, including some rootless and nested setups, and the container never starts. Host networking does not create that private network namespace, so the sysctl is not set.

## Open the site

With the defaults in `.env.example`, on this machine:

```text
http://localhost:8080/
```

The listen port is `HTTP_PORT`. The scheme is HTTP. Terminate TLS in front of this port if the site needs HTTPS.

`HTTP_BIND=0.0.0.0` accepts connections from other machines. Use this machine's address and `HTTP_PORT`:

```text
http://<host>:8080/
```

`SERVER_NAME=_` is the catch-all, so a raw IP in the Host header is served. nginx listens on every IPv4 interface (`0.0.0.0`) and, when IPv6 is available, on `[::]`.

The stack uses the host network. Docker does not publish `HTTP_PORT` and does not add a firewall accept rule for it. Allow `HTTP_PORT` on the host firewall (for example `ufw allow 8080/tcp` or the firewalld equivalent) and in any cloud security group.

`HTTP_BIND=127.0.0.1` listens on `127.0.0.1` only. Analytics, FTP, and SFTP stay on `127.0.0.1` unless you change `ANALYTICS_BIND`, `FTP_BIND`, or `SFTP_BIND`.

Check the server without using the content directory:

```sh
curl -fsS "http://127.0.0.1:${HTTP_PORT}/healthz.php"
```

## Visitor stats

Stats are on by default (`COMPOSE_PROFILES=analytics`). nginx writes a combined access log to `NGINX_LOG_DIR/access.log`. A GoAccess container rereads that file every `ANALYTICS_REFRESH_SECONDS` and writes a self-contained HTML report to `ANALYTICS_DATA_DIR/html/index.html`. A second nginx container serves that file.

With the defaults, on the server itself:

```text
http://127.0.0.1:7890/
```

The page reloads on its own. The report lists visitors, URLs, status codes, referrers, user agents, and bandwidth. It includes client IP addresses. The default bind is `127.0.0.1`, so it is not published on the public interface.

From your workstation, tunnel the stats port and open the same URL locally:

```sh
ssh -L 7890:127.0.0.1:7890 user@your-server
```

Use the host port you set in `ANALYTICS_PORT`. Setting `ANALYTICS_BIND=0.0.0.0` exposes the report on the network.

Health checks are not written to the access log. The stack does not rotate logs. To rotate them, move `access.log` aside and reopen nginx:

```sh
docker compose exec web nginx -s reopen
```

To turn stats off, remove `analytics` from `COMPOSE_PROFILES` and run:

```sh
docker compose up -d --wait --remove-orphans
```

The access log is still written. Raw lines are in `NGINX_LOG_DIR/access.log`.

## Upload files

FTP is on when `ftp` is listed in `COMPOSE_PROFILES`. The example `.env` includes `ftp` and `sftp`. To turn FTP on later, add `ftp` to that list and start the stack again. Uploads are written into `FTP_UPLOAD_DIR` (default `./data/ftp-upload`). The FTP service mounts that directory read-write. nginx serves `WEB_CONTENT_DIR` only and does not mount `FTP_UPLOAD_DIR`.

Accounts come from the file named by `FTP_USERS_FILE` (default `./ftp-users`). Copy `ftp-users.example` to that path before the first start. The copy is gitignored. Mode `600` is enough. If the path is missing at start, Docker creates a directory there and the server refuses to start; remove that directory and copy the example file.

Each line is one account. Blank lines and lines that start with `#` are ignored.

```text
user:password
user:password:uid
user:password:uid:directory
user:password::directory
```

`user` starts with a letter and then contains only letters, digits, underscore, or hyphen. `password` may contain only letters, digits, and `.` `_` `@` `%` `+` `=` `,` `-` `!`. `uid`, when set, is a positive integer and is unique in the file. The group id is that same number. When `uid` is omitted, the server assigns the first free id from 1000 upward. `directory` is a relative path under `FTP_UPLOAD_DIR`. Omit it to use `FTP_UPLOAD_DIR` itself. `user:password::directory` sets a directory and lets the server choose the uid. Two accounts cannot use the same directory. `..` and an absolute path are rejected. A path component may contain letters, digits, dot, underscore, and hyphen.

The example file defines `upload` with password `change-me` and no directory, so that account writes into `FTP_UPLOAD_DIR`. An account with no directory can also write in the other accounts' directories. Set a directory on every account when they should stay separated. An account whose directory is `editors` writes only there. The client path is still `/page.html`; the file is stored at `FTP_UPLOAD_DIR/editors/page.html`.

The server is `delfer/alpine-ftp-server` (Alpine, vsftpd 3.0.5, pinned by digest in `FTP_IMAGE`). It listens on `FTP_BIND:FTP_PORT`. The default is `127.0.0.1:2121`.

Clients have to use passive mode. vsftpd answers the control connection, then tells the client to open a second connection to `FTP_PASV_ADDRESS` on one port in `FTP_PASV_MIN`–`FTP_PASV_MAX` (default `127.0.0.1`, ports `30000`–`30010`). The stack uses the host network, so those ports are bound on the host. They are not remapped by Docker. Leave the control port and the whole passive range free.

`FTP_PASV_ADDRESS` must be an address the client can actually open. The default matches a client on this machine. If you set `FTP_BIND` to an address other machines can reach, set `FTP_PASV_ADDRESS` to that same address and allow `FTP_PORT` plus the passive range through the host firewall. Replace the example password before doing that. `change-me` is only for a server bound to localhost.

The account's uid owns its directory, so it can create files. Files already there keep their owners. New files are mode `644`, and an account directory created for a relative path is mode `755`. `FTP_UPLOAD_DIR` keeps the mode it already has.

From this machine, with the example account:

```sh
curl --ftp-pasv -T page.html "ftp://127.0.0.1:2121/page.html" --user "upload:change-me"
```

`curl` is asked for passive mode explicitly. FileZilla's passive setting and `ftp -p` are the same thing. Active mode is not configured: the server would have to connect back to the client, and that is not set up.

The uploaded file is stored at `FTP_UPLOAD_DIR/page.html`. A file from the `editors` account is stored at `FTP_UPLOAD_DIR/editors/page.html`. nginx does not serve `FTP_UPLOAD_DIR`.

To turn FTP off, remove `ftp` from `COMPOSE_PROFILES` and run:

```sh
docker compose up -d --wait --remove-orphans
```

## Upload files over SFTP

SFTP is on when `sftp` is listed in `COMPOSE_PROFILES`. The example `.env` includes it. To turn it on later, add `sftp` to that list and start the stack again. This is OpenSSH SFTP, not FTP. The `ftp` profile stays as it is.

Compose builds the image from `docker/sftp` (`SFTP_ALPINE_IMAGE`, Alpine OpenSSH) and tags it `SFTP_IMAGE`. The first start pulls that Alpine base. The server listens on `SFTP_BIND:SFTP_PORT`. The default is `127.0.0.1:2222`.

The port is 2222, not 22. The stack uses the host network, so sshd binds that port on the host. Port 22 is where the machine's own SSH daemon usually listens for administration. Using it here would collide with that daemon. 2222 is the usual alternate, and it is not a privileged port.

The account is chrooted. Its login directory is `SFTP_UPLOAD_DIR` (default `./data/sftp-upload`). The SFTP service mounts that directory read-write. nginx serves `WEB_CONTENT_DIR` only and does not mount `SFTP_UPLOAD_DIR`.

`SFTP_BIND=127.0.0.1` accepts connections on loopback only. `SFTP_BIND=0.0.0.0` listens on every IPv4 interface and, when IPv6 is available, on `[::]`. Any other address is that address only. SFTP uses one TCP connection. There is no passive port range. Host networking does not open the firewall. Allow `SFTP_PORT` before clients on other machines connect. Replace `SFTP_PASSWORD` before doing that. The example value `change-me` is only for a server bound to localhost.

Set `SFTP_PASSWORD`, `SFTP_PUBLIC_KEY`, or both. `SFTP_PUBLIC_KEY` is one OpenSSH public key line (`ssh-ed25519`, `ssh-rsa`, or `ecdsa-sha2-*`). Quote it in `.env`. Leave it empty to use only the password. Clear `SFTP_PASSWORD` to use only the key. The password cannot contain whitespace. Do not commit a real password. `.env` is gitignored.

`SFTP_UID` and `SFTP_GID` (default `1000:1000`) own the `SFTP_UPLOAD_DIR` directory so the account can create files. Files already there keep their owners. New files are created with umask `022`, so a normal upload is mode `644`.

Host keys are generated on first start in `SFTP_HOST_KEY_DIR` (default `./data/sftp`, gitignored with the rest of `data/`) and reused after a restart. The first client connection is asked to trust that key.

From this machine, with the example settings:

```sh
sftp -P 2222 -o StrictHostKeyChecking=accept-new upload@127.0.0.1
```

The password is `change-me`. At the `sftp>` prompt, `put page.html` writes `SFTP_UPLOAD_DIR/page.html`. nginx does not serve that directory.

With your public key in `SFTP_PUBLIC_KEY` and `SFTP_PASSWORD` empty:

```sh
sftp -P 2222 -i ~/.ssh/id_ed25519 -o IdentitiesOnly=yes upload@127.0.0.1
```

To turn SFTP off, remove `sftp` from `COMPOSE_PROFILES` and run:

```sh
docker compose up -d --wait --remove-orphans
```

## Stop

```sh
docker compose down
```

`mise run down` does the same with the pinned CLI.

## Layout

```text
compose.yaml                     nginx, PHP-FPM, and the analytics, ftp, and sftp profiles
mise.toml                        PHP and Compose CLI versions from .env
.env.example                     operator settings
ftp-users.example                example FTP accounts (fake password)
public/                          default document root (placeholder only)
docker/nginx/                    nginx config and listen-address entrypoint
docker/php/                      PHP-FPM settings, listen address, and health check
docker/goaccess/                 log parser
docker/analytics/                nginx config for the stats page
docker/ftp/                      FTP upload server entrypoint (reads the accounts file)
docker/sftp/                     SFTP image and entrypoint
```
