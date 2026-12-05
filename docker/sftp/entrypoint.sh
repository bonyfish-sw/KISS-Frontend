#!/bin/sh
# Check the operator's SFTP settings, then start OpenSSH sshd.
# Uploads land in /srv/sftp-root/web, the SFTP_UPLOAD_DIR mount.
# OpenSSH refuses a writable chroot, so the chroot is the root-owned parent
# and internal-sftp starts in /web. That directory is the SFTP upload root.
# nginx serves WEB_CONTENT_DIR and does not mount this path.
set -eu

fail() {
    echo "sftp: $*" >&2
    exit 1
}

require_int() {
    case "$2" in
        ''|*[!0-9]*)
            fail "$1 must be an integer"
            ;;
    esac
}

user="${SFTP_USER:-}"
pass="${SFTP_PASSWORD:-}"
pubkey="${SFTP_PUBLIC_KEY:-}"
bind="${SFTP_BIND:-}"
port="${SFTP_PORT:-}"
uid="${SFTP_UID:-}"
gid="${SFTP_GID:-}"

case "$user" in
    [A-Za-z][A-Za-z0-9_-]*)
        ;;
    *)
        fail "SFTP_USER must start with a letter and contain only letters, digits, underscore, or hyphen"
        ;;
esac

case "$user" in
    root|sshd)
        fail "SFTP_USER cannot be ${user}"
        ;;
esac

case "$pass" in
    *[[:space:]]*)
        fail "SFTP_PASSWORD cannot contain whitespace"
        ;;
esac

case "$bind" in
    '*')
        ;;
    ''|*[!A-Za-z0-9.:_-\[\]]*)
        fail "SFTP_BIND must be an address"
        ;;
esac

require_int SFTP_PORT "$port"
require_int SFTP_UID "$uid"
require_int SFTP_GID "$gid"

if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
    fail "SFTP_PORT must be between 1 and 65535"
fi
if [ "$port" -eq 22 ]; then
    echo "sftp: SFTP_PORT is 22. Host networking binds the host port, which may already be the administrative SSH daemon." >&2
fi
if [ "$uid" -eq 0 ] || [ "$gid" -eq 0 ]; then
    fail "SFTP_UID and SFTP_GID must not be 0"
fi

# A value that is only whitespace is the same as unset.
if ! printf '%s' "$pubkey" | grep -q '[^[:space:]]'; then
    pubkey=
fi
if [ -z "$pass" ] && [ -z "$pubkey" ]; then
    fail "set SFTP_PASSWORD, SFTP_PUBLIC_KEY, or both"
fi

if [ ! -d /srv/sftp-root/web ]; then
    fail "SFTP_UPLOAD_DIR is not mounted at /srv/sftp-root/web"
fi
if [ ! -d /etc/ssh/host ]; then
    fail "SFTP_HOST_KEY_DIR is not mounted at /etc/ssh/host"
fi

chown root:root /srv/sftp-root /etc/ssh/host
chmod 755 /srv/sftp-root /etc/ssh/host

if awk -F: -v id="$uid" '$3 == id { found=1 } END { exit !found }' /etc/passwd; then
    fail "SFTP_UID ${uid} is already used in this image"
fi
if awk -F: -v name="$user" '$1 == name { found=1 } END { exit !found }' /etc/passwd; then
    fail "SFTP_USER already exists in this image"
fi

if awk -F: -v id="$gid" '$3 == id { found=1 } END { exit !found }' /etc/group; then
    group=$(awk -F: -v id="$gid" '$3 == id { print $1; exit }' /etc/group)
else
    group=sftpgrp
    groupadd -g "$gid" "$group"
fi

nologin=/sbin/nologin
if [ ! -x "$nologin" ]; then
    nologin=/usr/sbin/nologin
fi
if [ ! -x "$nologin" ]; then
    fail "nologin shell is not in this image"
fi

useradd -M -d /srv/sftp-root/web -s "$nologin" -u "$uid" -g "$group" "$user"
chown "$uid:$gid" /srv/sftp-root/web
chmod 755 /srv/sftp-root/web

if [ -n "$pass" ]; then
    printf '%s:%s\n' "$user" "$pass" | chpasswd
    pass_auth=yes
else
    # This OpenSSH build has no PAM. A locked shadow password (the useradd
    # default) rejects public keys as well as passwords. An unknown hash
    # unlocks the account; password authentication stays off.
    rand=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
    printf '%s:%s\n' "$user" "$rand" | chpasswd
    pass_auth=no
    unset rand
fi

mkdir -p /etc/ssh/authorized_keys
chown root:root /etc/ssh/authorized_keys
chmod 755 /etc/ssh/authorized_keys
keyfile="/etc/ssh/authorized_keys/${user}"
if [ -n "$pubkey" ]; then
    tmpkeys=/tmp/sftp-public-keys
    printf '%s\n' "$pubkey" | tr -d '\r' > "$tmpkeys"
    : > "$keyfile"
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            ''|\#*)
                continue
                ;;
        esac
        set -f
        # shellcheck disable=SC2086
        set -- $line
        set +f
        keytype=${1:-}
        blob=${2:-}
        if [ -z "$keytype" ] || [ -z "$blob" ]; then
            fail "SFTP_PUBLIC_KEY must be a type, a base64 blob, and an optional comment"
        fi
        case "$keytype" in
            ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521|sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com)
                ;;
            *)
                fail "SFTP_PUBLIC_KEY type is not a supported OpenSSH public key"
                ;;
        esac
        case "$blob" in
            AAAA*[!A-Za-z0-9+/=]*|AAAA)
                fail "SFTP_PUBLIC_KEY blob is not base64"
                ;;
            AAAA*)
                ;;
            *)
                fail "SFTP_PUBLIC_KEY blob is not base64"
                ;;
        esac
        one=/tmp/sftp-one-key.pub
        printf '%s\n' "$line" > "$one"
        if ! ssh-keygen -l -f "$one" >/dev/null 2>&1; then
            rm -f "$one"
            fail "SFTP_PUBLIC_KEY is not an OpenSSH public key"
        fi
        rm -f "$one"
        printf '%s\n' "$line" >> "$keyfile"
    done < "$tmpkeys"
    rm -f "$tmpkeys"
    if [ ! -s "$keyfile" ]; then
        fail "SFTP_PUBLIC_KEY has no key line"
    fi
    chown root:root "$keyfile"
    chmod 644 "$keyfile"
fi

if [ ! -s /etc/ssh/host/ssh_host_ed25519_key ]; then
    ssh-keygen -q -t ed25519 -f /etc/ssh/host/ssh_host_ed25519_key -N ""
fi
if [ ! -s /etc/ssh/host/ssh_host_ecdsa_key ]; then
    ssh-keygen -q -t ecdsa -b 256 -f /etc/ssh/host/ssh_host_ecdsa_key -N ""
fi
chown root:root /etc/ssh/host/ssh_host_ed25519_key /etc/ssh/host/ssh_host_ecdsa_key \
    /etc/ssh/host/ssh_host_ed25519_key.pub /etc/ssh/host/ssh_host_ecdsa_key.pub
chmod 600 /etc/ssh/host/ssh_host_ed25519_key /etc/ssh/host/ssh_host_ecdsa_key
chmod 644 /etc/ssh/host/ssh_host_ed25519_key.pub /etc/ssh/host/ssh_host_ecdsa_key.pub

mkdir -p /run/sshd /var/empty
chmod 755 /run/sshd /var/empty

{
    printf 'Port %s\n' "$port"
    case "$bind" in
        0.0.0.0|'*'|::|\[::\])
            if [ -f /proc/net/if_inet6 ]; then
                printf '%s\n' 'AddressFamily any' 'ListenAddress 0.0.0.0' 'ListenAddress ::'
            else
                printf '%s\n' 'AddressFamily inet' 'ListenAddress 0.0.0.0'
            fi
            ;;
        \[::1\])
            printf '%s\n' 'AddressFamily inet6' 'ListenAddress ::1'
            ;;
        \[*\])
            bare=${bind#\[}
            bare=${bare%\]}
            printf '%s\n' 'AddressFamily inet6' "ListenAddress ${bare}"
            ;;
        *:*)
            printf '%s\n' 'AddressFamily inet6' "ListenAddress ${bind}"
            ;;
        *)
            printf '%s\n' 'AddressFamily inet' "ListenAddress ${bind}"
            ;;
    esac
    cat <<EOF
HostKey /etc/ssh/host/ssh_host_ed25519_key
HostKey /etc/ssh/host/ssh_host_ecdsa_key
PidFile /run/sshd.pid
PermitRootLogin no
PasswordAuthentication ${pass_auth}
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AuthorizedKeysFile /etc/ssh/authorized_keys/%u
PermitEmptyPasswords no
AllowTcpForwarding no
X11Forwarding no
AllowAgentForwarding no
PermitTunnel no
AllowStreamLocalForwarding no
GatewayPorts no
PermitTTY no
PermitUserEnvironment no
UseDNS no
MaxAuthTries 4
LoginGraceTime 30
ClientAliveInterval 30
ClientAliveCountMax 2
Subsystem sftp internal-sftp
AllowUsers ${user}
Match User ${user}
    ChrootDirectory /srv/sftp-root
    ForceCommand internal-sftp -d /web -u 022
    AllowTcpForwarding no
    X11Forwarding no
    PermitTTY no
    PasswordAuthentication ${pass_auth}
EOF
} > /etc/ssh/sshd_config

/usr/sbin/sshd -t -f /etc/ssh/sshd_config

echo "sftp: listening on ${bind}:${port} for ${user}"
exec /usr/sbin/sshd -D -e -f /etc/ssh/sshd_config
