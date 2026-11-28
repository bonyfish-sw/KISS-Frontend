#!/bin/sh
# Rebuild a static GoAccess report from the nginx access log.
# A full reread avoids cross-container filesystem watches, which often miss appends.

stop=0
trap 'stop=1' TERM INT

if [ -x /usr/bin/goaccess ]; then
    GOACCESS=/usr/bin/goaccess
elif [ -x /bin/goaccess ]; then
    GOACCESS=/bin/goaccess
else
    echo "goaccess binary not found in the image" >&2
    exit 1
fi

refresh="${ANALYTICS_REFRESH_SECONDS:-10}"
case "$refresh" in
    ''|*[!0-9]*)
        refresh=10
        ;;
esac
if [ "$refresh" -lt 1 ] || [ "$refresh" -gt 60 ]; then
    echo "ANALYTICS_REFRESH_SECONDS must be between 1 and 60; using 10" >&2
    refresh=10
fi

tz="${TZ:-UTC}"
case "$tz" in
    *[!A-Za-z0-9/_+-]*)
        tz=UTC
        ;;
esac

umask 022
mkdir -p /srv/report
chmod 755 /srv/report

if [ ! -s /srv/report/index.html ]; then
    cat > /srv/report/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta http-equiv="refresh" content="${refresh}">
  <title>Visitor stats</title>
</head>
<body>
  <p>Waiting for the first request in the nginx access log.</p>
</body>
</html>
EOF
    chmod 644 /srv/report/index.html
fi

while [ "$stop" -eq 0 ]; do
    if [ -s /srv/logs/access.log ]; then
        # Static GoAccess HTML has no meta refresh. Write it aside, insert one,
        # then rename onto index.html on the same filesystem.
        if "$GOACCESS" \
            --no-global-config \
            --config-file=/srv/config/goaccess.conf \
            --tz="$tz" \
            --log-file=/srv/logs/access.log \
            --output=/tmp/report.html \
            >/dev/null
        then
            sed "s|<head>|<head><meta http-equiv=\"refresh\" content=\"${refresh}\">|" \
                /tmp/report.html > /srv/report/index.next.html
            chmod 644 /srv/report/index.next.html
            mv /srv/report/index.next.html /srv/report/index.html
            rm -f /tmp/report.html
        else
            rm -f /tmp/report.html /srv/report/index.next.html
            echo "goaccess parse failed; retrying" >&2
        fi
    fi
    if [ "$stop" -eq 0 ]; then
        sleep "$refresh" &
        wait $! || true
    fi
done
