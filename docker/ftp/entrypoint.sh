#!/bin/sh
# Check the operator's FTP settings, then start vsftpd.
# Accounts are read from FTP_USERS_FILE, one per line:
#   user:password[:uid[:directory]]
# directory is relative to the mounted WEB_CONTENT_DIR (/srv/web).
# The image entrypoint is /bin/start_vsftpd.sh. It reads USERS, ADDRESS,
# MIN_PORT, and MAX_PORT, and applies CONF_* as vsftpd options.
# A USERS entry is user|password|home|uid|gid, and entries are separated
# by spaces. gid is the same number as uid.
set -eu

fail() {
    if [ -n "${line_no:-}" ]; then
        echo "ftp: line ${line_no}: $*" >&2
    else
        echo "ftp: $*" >&2
    fi
    exit 1
}

require_int() {
    case "$2" in
        ''|*[!0-9]*)
            fail "$1 must be an integer"
            ;;
    esac
}

# Sets user, pass, uid, and dir. Returns 1 for a blank line or a comment.
parse_account() {
    account=$1
    account=$(printf '%s' "$account" | tr -d '\r')
    case "$account" in
        ''|'#'*)
            return 1
            ;;
    esac
    case "$account" in
        *[[:space:]]*)
            fail "account line cannot contain whitespace"
            ;;
        *'|'*)
            fail "account line cannot contain |"
            ;;
    esac

    user=${account%%:*}
    rest=${account#*:}
    if [ "$user" = "$account" ]; then
        fail "account line must be user:password[:uid[:directory]]"
    fi

    case "$rest" in
        *:*)
            pass=${rest%%:*}
            rest=${rest#*:}
            ;;
        *)
            pass=$rest
            rest=
            ;;
    esac

    uid=
    dir=
    case "$rest" in
        *:*)
            uid=${rest%%:*}
            dir=${rest#*:}
            ;;
        *)
            uid=$rest
            ;;
    esac
    case "$dir" in
        *:*)
            fail "account line must be user:password[:uid[:directory]]"
            ;;
    esac
    return 0
}

validate_user() {
    case "$1" in
        [A-Za-z][A-Za-z0-9_-]*)
            ;;
        *)
            fail "username must start with a letter and contain only letters, digits, underscore, or hyphen"
            ;;
    esac
    if [ "${#1}" -gt 32 ]; then
        fail "username must be at most 32 characters"
    fi
}

validate_pass() {
    case "$1" in
        '')
            fail "password is empty"
            ;;
        # The image builds accounts with an unquoted echo of user|password|...
        # so the password is limited to characters that survive that.
        *[!A-Za-z0-9._@%+=,!-]*)
            fail "password may contain only letters, digits, and . _ @ % + = , - !"
            ;;
    esac
}

validate_uid() {
    if [ -z "$1" ]; then
        return 0
    fi
    case "$1" in
        *[!0-9]*|0*)
            fail "uid must be a positive integer without a leading zero"
            ;;
    esac
    if [ "${#1}" -gt 10 ] || [ "$1" -gt 4294967294 ]; then
        fail "uid is out of range"
    fi
}

# True when $1 is a dotted IPv4 address. Leading zeros are rejected.
is_ipv4() {
    addr=$1
    case "$addr" in
        *.*.*.*) ;;
        *) return 1 ;;
    esac
    rest=$addr
    count=0
    while [ -n "$rest" ]; do
        case "$rest" in
            *.*)
                octet=${rest%%.*}
                rest=${rest#*.}
                ;;
            *)
                octet=$rest
                rest=
                ;;
        esac
        count=$((count + 1))
        case "$octet" in
            ''|*[!0-9]*)
                return 1
                ;;
        esac
        if [ "${#octet}" -gt 3 ]; then
            return 1
        fi
        if [ "${#octet}" -gt 1 ] && [ -z "${octet##0*}" ]; then
            return 1
        fi
        if [ "$octet" -gt 255 ]; then
            return 1
        fi
    done
    [ "$count" -eq 4 ]
}

# Prints the IPv4 address clients are told to open. A hostname is resolved
# with DNS. The first IPv4 answer is used. A numeric address is kept.
resolve_pasv_address() {
    name=$1
    case "$name" in
        *.) name=${name%.} ;;
    esac
    if is_ipv4 "$name"; then
        printf '%s\n' "$name"
        return 0
    fi
    case "$name" in
        [0-9]*.[0-9]*.[0-9]*.[0-9]*)
            fail "FTP_PASV_ADDRESS must be an IPv4 address or a hostname"
            ;;
    esac
    if [ -z "$name" ] || [ "${#name}" -gt 253 ]; then
        fail "FTP_PASV_ADDRESS must be an IPv4 address or a hostname"
    fi
    rest=$name
    while [ -n "$rest" ]; do
        case "$rest" in
            *.*)
                label=${rest%%.*}
                rest=${rest#*.}
                ;;
            *)
                label=$rest
                rest=
                ;;
        esac
        case "$label" in
            ''|-*|*-|*[!A-Za-z0-9-]*)
                fail "FTP_PASV_ADDRESS must be an IPv4 address or a hostname"
                ;;
        esac
        if [ "${#label}" -gt 63 ]; then
            fail "FTP_PASV_ADDRESS must be an IPv4 address or a hostname"
        fi
    done
    lookup=$(getent ahosts "$name" 2>/dev/null) || lookup=
    resolved=$(printf '%s\n' "$lookup" | awk '$1 ~ /^([0-9]{1,3}\.){3}[0-9]{1,3}$/ { print $1; exit }')
    if ! is_ipv4 "$resolved"; then
        fail "FTP_PASV_ADDRESS did not resolve to an IPv4 address"
    fi
    printf '%s\n' "$resolved"
}

# Sets home (/srv/web or /srv/web/<dir>) and dir_key (. for the content root).
validate_dir() {
    d=$1
    while :; do
        case "$d" in
            */) d=${d%/} ;;
            *) break ;;
        esac
    done
    if [ -z "$d" ]; then
        home=/srv/web
        dir_key=.
        return 0
    fi
    case "$d" in
        /*)
            fail "directory must be relative to WEB_CONTENT_DIR"
            ;;
    esac
    rest=$d
    while [ -n "$rest" ]; do
        seg=${rest%%/*}
        case "$rest" in
            */*) rest=${rest#*/} ;;
            *) rest= ;;
        esac
        case "$seg" in
            ''|.|..)
                fail "directory must stay under WEB_CONTENT_DIR"
                ;;
            *[!A-Za-z0-9._-]*)
                fail "directory may contain only letters, digits, dot, underscore, hyphen, and slashes"
                ;;
        esac
    done
    home=/srv/web/$d
    dir_key=$d
}

# Account directories are 755 so nginx and PHP can read files uploaded there.
# The content root keeps the mode it already has.
prepare_home() {
    if [ "$home" = /srv/web ]; then
        return 0
    fi
    rel=${home#/srv/web/}
    prefix=/srv/web
    rest=$rel
    while [ -n "$rest" ]; do
        seg=${rest%%/*}
        case "$rest" in
            */*) rest=${rest#*/} ;;
            *) rest= ;;
        esac
        prefix=$prefix/$seg
        mkdir -p -- "$prefix"
        chmod 755 "$prefix"
    done
}

bind="${FTP_BIND:-}"
port="${FTP_PORT:-}"
pasv_address="${FTP_PASV_ADDRESS:-}"
pasv_min="${FTP_PASV_MIN:-}"
pasv_max="${FTP_PASV_MAX:-}"
users_file="${FTP_USERS_FILE:-}"

case "$bind" in
    ''|*[[:space:]]*|'|'*)
        fail "FTP_BIND must be a host or address without whitespace"
        ;;
esac

case "$pasv_address" in
    ''|*[[:space:]]*|'|'*)
        fail "FTP_PASV_ADDRESS must be an IPv4 address or a hostname"
        ;;
esac
if ! pasv_address=$(resolve_pasv_address "$pasv_address"); then
    exit 1
fi

require_int FTP_PORT "$port"
require_int FTP_PASV_MIN "$pasv_min"
require_int FTP_PASV_MAX "$pasv_max"

if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    fail "FTP_PORT must be between 1 and 65535"
fi
if [ "$pasv_min" -lt 1024 ] || [ "$pasv_max" -gt 65535 ] || [ "$pasv_min" -ge "$pasv_max" ]; then
    fail "FTP_PASV_MIN and FTP_PASV_MAX must be an unprivileged range, low to high"
fi
if [ "$port" -ge "$pasv_min" ] && [ "$port" -le "$pasv_max" ]; then
    fail "FTP_PORT falls inside the passive range"
fi

if [ -z "$users_file" ]; then
    fail "FTP_USERS_FILE is not set"
fi
if [ -d "$users_file" ]; then
    fail "FTP_USERS_FILE is a directory. Copy ftp-users.example to that path before starting"
fi
if [ ! -f "$users_file" ]; then
    fail "FTP_USERS_FILE does not exist"
fi
if [ ! -r "$users_file" ]; then
    fail "FTP_USERS_FILE is not readable"
fi

used_uids='|'
seen_users='|'
seen_homes='|'
account_count=0
line_no=0

while IFS= read -r line || [ -n "$line" ]; do
    line_no=$((line_no + 1))
    if parse_account "$line"; then
        validate_user "$user"
        validate_pass "$pass"
        validate_uid "$uid"
        validate_dir "$dir"
        case "$seen_users" in
            *"|${user}|"*)
                fail "duplicate username ${user}"
                ;;
        esac
        seen_users="${seen_users}${user}|"
        case "$seen_homes" in
            *"|${home}|"*)
                fail "another account already uses this directory"
                ;;
        esac
        seen_homes="${seen_homes}${home}|"
        if [ -n "$uid" ]; then
            case "$used_uids" in
                *"|${uid}|"*)
                    fail "duplicate uid ${uid}"
                    ;;
            esac
            used_uids="${used_uids}${uid}|"
        fi
        account_count=$((account_count + 1))
    fi
done < "$users_file"

line_no=
if [ "$account_count" -lt 1 ]; then
    fail "FTP_USERS_FILE has no accounts"
fi

next_uid=1000
users_env=
line_no=0

while IFS= read -r line || [ -n "$line" ]; do
    line_no=$((line_no + 1))
    if parse_account "$line"; then
        validate_dir "$dir"
        if [ -z "$uid" ]; then
            while :; do
                if [ "$next_uid" -gt 4294967294 ]; then
                    fail "no free uid left"
                fi
                case "$used_uids" in
                    *"|${next_uid}|"*)
                        next_uid=$((next_uid + 1))
                        ;;
                    *)
                        break
                        ;;
                esac
            done
            uid=$next_uid
            used_uids="${used_uids}${uid}|"
            next_uid=$((next_uid + 1))
        fi
        prepare_home
        token="${user}|${pass}|${home}|${uid}|${uid}"
        if [ -z "$users_env" ]; then
            users_env=$token
        else
            users_env="${users_env} ${token}"
        fi
    fi
done < "$users_file"

line_no=
export USERS="$users_env"
export ADDRESS="$pasv_address"
export MIN_PORT="$pasv_min"
export MAX_PORT="$pasv_max"
export CONF_listen_address="$bind"
export CONF_listen_port="$port"
export CONF_pasv_address="$pasv_address"
export CONF_pasv_addr_resolve=YES
export CONF_chroot_local_user=YES
export CONF_allow_writeable_chroot=YES

exec /sbin/tini -- /bin/start_vsftpd.sh
