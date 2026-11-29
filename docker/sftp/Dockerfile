# OpenSSH for the sftp profile. The listen address, account, and keys are
# applied at start by the mounted entrypoint. This image only supplies sshd.
#
# Alpine 3.24 ships OpenSSH 10.3. Host keys are not baked into the image.
# The packaged sshd_config is removed so nothing here listens on port 22.
# The entrypoint writes the config and binds SFTP_PORT (default 2222).

ARG ALPINE_IMAGE=alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf
FROM ${ALPINE_IMAGE}

RUN apk add --no-cache openssh-server shadow netcat-openbsd \
    && mkdir -p /var/run/sshd /var/empty /etc/ssh/authorized_keys /etc/ssh/host /srv/sftp-root \
    && chown root:root /var/empty /srv/sftp-root /etc/ssh/authorized_keys /etc/ssh/host \
    && chmod 755 /var/empty /srv/sftp-root /etc/ssh/authorized_keys /etc/ssh/host \
    && rm -f /etc/ssh/ssh_host_* /etc/ssh/sshd_config \
    && rm -rf /etc/ssh/sshd_config.d

COPY entrypoint.sh /usr/local/bin/sftp-entrypoint.sh
