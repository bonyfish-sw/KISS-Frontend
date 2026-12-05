#!/bin/sh
# Write the site listen sockets, then start the official nginx entrypoint.
#
# The image enables IPv6 by editing the packaged default.conf (listen 80 plus
# listen [::]:80). envsubst replaces that file from our template, so a single
# "listen 0.0.0.0:PORT" would be IPv4-only. Other hosts connecting over IPv6
# get connection refused, while a 127.0.0.1 health check still passes.
# 0.0.0.0 (and the other wildcards) listen on every IPv4 interface and, when
# IPv6 is available, on [::] with ipv6only=on so the two sockets do not clash.
# Any other HTTP_BIND, including 127.0.0.1, is that address only.
set -eu

bind="${HTTP_BIND:-}"
port="${HTTP_PORT:-}"

if [ -z "$bind" ] || [ -z "$port" ]; then
    echo "nginx: HTTP_BIND and HTTP_PORT are required" >&2
    exit 1
fi

case "$port" in
    *[!0-9]*)
        echo "nginx: HTTP_PORT must be an integer" >&2
        exit 1
        ;;
esac

if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    echo "nginx: HTTP_PORT must be between 1 and 65535" >&2
    exit 1
fi

fpm_port="${PHP_FPM_PORT:-}"
if [ -z "$fpm_port" ]; then
    echo "nginx: PHP_FPM_PORT is required" >&2
    exit 1
fi
case "$fpm_port" in
    *[!0-9]*)
        echo "nginx: PHP_FPM_PORT must be an integer" >&2
        exit 1
        ;;
esac
if [ "$fpm_port" -lt 1 ] || [ "$fpm_port" -gt 65535 ]; then
    echo "nginx: PHP_FPM_PORT must be between 1 and 65535" >&2
    exit 1
fi

case "$bind" in
    '*')
        ;;
    \[::\]|\[::1\])
        ;;
    *[!A-Za-z0-9.:_-]*)
        echo "nginx: HTTP_BIND must be an address" >&2
        exit 1
        ;;
esac

# Bracket a bare IPv6 address so "listen addr:port" parses.
addr="$bind"
case "$addr" in
    *:*)
        case "$addr" in
            \[*\]) ;;
            *) addr="[$addr]" ;;
        esac
        ;;
esac

{
    case "$bind" in
        0.0.0.0|'*'|::|\[::\])
            printf 'listen 0.0.0.0:%s default_server;\n' "$port"
            if [ -f /proc/net/if_inet6 ]; then
                printf 'listen [::]:%s ipv6only=on default_server;\n' "$port"
            fi
            ;;
        *)
            printf 'listen %s:%s default_server;\n' "$addr" "$port"
            ;;
    esac
} > /etc/nginx/http-listen.conf

if [ "$#" -eq 0 ]; then
    set -- nginx -g "daemon off;"
fi

exec /docker-entrypoint.sh "$@"
