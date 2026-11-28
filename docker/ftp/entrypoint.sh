#!/bin/sh
# Check the operator's FTP settings, then start vsftpd.
# The image's own entrypoint is /bin/start_vsftpd.sh. It reads USERS, ADDRESS,
# MIN_PORT, and MAX_PORT, and applies CONF_* as vsftpd options.
set -eu

fail() {
    echo "ftp: $*" >&2
    exit 1
}

require_int() {
    case "$2" in
        ''|*[!0-9]*)
            fail "$1 must be an integer"
            ;;
    esac
}

user="${FTP_USER:-}"
pass="${FTP_PASSWORD:-}"
bind="${FTP_BIND:-}"
port="${FTP_PORT:-}"
pasv_address="${FTP_PASV_ADDRESS:-}"
pasv_min="${FTP_PASV_MIN:-}"
pasv_max="${FTP_PASV_MAX:-}"
uid="${FTP_UID:-}"
gid="${FTP_GID:-}"

case "$user" in
    [A-Za-z][A-Za-z0-9_-]*)
        ;;
    *)
        fail "FTP_USER must start with a letter and contain only letters, digits, underscore, or hyphen"
        ;;
esac

case "$pass" in
    '')
        fail "FTP_PASSWORD is empty"
        ;;
    *'|'*)
        fail "FTP_PASSWORD cannot contain |"
        ;;
    *[[:space:]]*)
        fail "FTP_PASSWORD cannot contain whitespace"
        ;;
esac

case "$bind" in
    ''|*[[:space:]]*|'|'*)
        fail "FTP_BIND must be a host or address without whitespace"
        ;;
esac

case "$pasv_address" in
    ''|*[[:space:]]*|'|'*)
        fail "FTP_PASV_ADDRESS must be the address clients use for passive data connections"
        ;;
esac

require_int FTP_PORT "$port"
require_int FTP_PASV_MIN "$pasv_min"
require_int FTP_PASV_MAX "$pasv_max"
require_int FTP_UID "$uid"
require_int FTP_GID "$gid"

if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    fail "FTP_PORT must be between 1 and 65535"
fi
if [ "$pasv_min" -lt 1024 ] || [ "$pasv_max" -gt 65535 ] || [ "$pasv_min" -ge "$pasv_max" ]; then
    fail "FTP_PASV_MIN and FTP_PASV_MAX must be an unprivileged range, low to high"
fi
if [ "$port" -ge "$pasv_min" ] && [ "$port" -le "$pasv_max" ]; then
    fail "FTP_PORT falls inside the passive range"
fi
if [ "$uid" -eq 0 ] || [ "$gid" -eq 0 ]; then
    fail "FTP_UID and FTP_GID must not be 0"
fi

export USERS="${user}|${pass}|/srv/web|${uid}|${gid}"
export ADDRESS="$pasv_address"
export MIN_PORT="$pasv_min"
export MAX_PORT="$pasv_max"
export CONF_listen_address="$bind"
export CONF_listen_port="$port"
export CONF_chroot_local_user=YES
export CONF_allow_writeable_chroot=YES

exec /sbin/tini -- /bin/start_vsftpd.sh
