#!/bin/sh
# Apply TZ and the localhost listen port, then start the official PHP-FPM entrypoint.
# The listen file is a template. This script writes the pool file php-fpm reads.
set -eu

port="${PHP_FPM_PORT:-}"
if [ -z "$port" ]; then
    echo "php-fpm: PHP_FPM_PORT is required" >&2
    exit 1
fi
case "$port" in
    *[!0-9]*)
        echo "php-fpm: PHP_FPM_PORT must be an integer" >&2
        exit 1
        ;;
esac
if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    echo "php-fpm: PHP_FPM_PORT must be between 1 and 65535" >&2
    exit 1
fi

template=/usr/local/etc/php-fpm.d/zzz-listen.conf.template
dest=/usr/local/etc/php-fpm.d/zzz-listen.conf
if [ ! -f "$template" ]; then
    echo "php-fpm: listen template is missing" >&2
    exit 1
fi
awk -v port="$port" '{gsub(/\$\{PHP_FPM_PORT\}/, port); print}' "$template" > "$dest"
if ! grep -q "^listen = 127.0.0.1:${port}$" "$dest"; then
    echo "php-fpm: failed to set the listen port" >&2
    exit 1
fi

tz="${TZ:-UTC}"
case "$tz" in
    *[!A-Za-z0-9/_+-]*)
        echo "Ignoring invalid TZ value; using UTC" >&2
        tz=UTC
        ;;
esac

printf 'date.timezone=%s\n' "$tz" > /usr/local/etc/php/conf.d/zz-timezone.ini
exec docker-php-entrypoint php-fpm
