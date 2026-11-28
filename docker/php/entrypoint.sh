#!/bin/sh
# Apply TZ from the environment, then start the official PHP-FPM entrypoint.
set -eu

tz="${TZ:-UTC}"
case "$tz" in
    *[!A-Za-z0-9/_+-]*)
        echo "Ignoring invalid TZ value; using UTC" >&2
        tz=UTC
        ;;
esac

printf 'date.timezone=%s\n' "$tz" > /usr/local/etc/php/conf.d/zz-timezone.ini
exec docker-php-entrypoint php-fpm
