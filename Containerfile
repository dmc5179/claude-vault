# claude-vault: session transcript archiver and search index
# https://github.com/MarioPadilla/claude-vault
#
# Base: UBI 9 (ubi:latest builder, ubi-minimal:latest runtime)
#
# On subscribed RHEL/Fedora hosts, Podman bind-mounts host entitlement
# certs into containers, causing the subscription-manager dnf plugin to
# enable RHEL CDN repos alongside the public UBI repos. This breaks
# builds when the certs aren't valid inside the container context.
# Fix: --disableplugin=subscription-manager on all dnf/microdnf calls.
#
# Modes (passed as CMD arguments):
#   init              — initialize vault directory structure
#   sync <path>       — one-shot import of Claude CLI session history
#   watch-add <path>  — add a path to the persisted watch list
#   watch             — continuous file watcher over the watch list
#   search <query>    — FTS5 keyword search across archived sessions

FROM registry.access.redhat.com/ubi9/ubi:latest AS builder

RUN dnf --disableplugin=subscription-manager \
        install -y --setopt=install_weak_deps=False \
        python3 python3-pip python3-devel \
        sqlite sqlite-devel gcc git && \
    dnf clean all

ARG CLAUDE_VAULT_VERSION=v0.9.1
RUN git clone --depth 1 --branch "${CLAUDE_VAULT_VERSION}" \
    https://github.com/MarioPadilla/claude-vault.git /build/claude-vault

WORKDIR /build/claude-vault
RUN python3 -m venv /opt/claude-vault/venv && \
    /opt/claude-vault/venv/bin/pip install --no-cache-dir .

# --- runtime stage ---
FROM registry.access.redhat.com/ubi9/ubi-minimal:latest

RUN microdnf --disableplugin=subscription-manager \
        install -y python3 sqlite && \
    microdnf clean all

COPY --from=builder /opt/claude-vault /opt/claude-vault

ENV PATH="/opt/claude-vault/venv/bin:${PATH}"
ENV VAULT_PATH=/data/vault

VOLUME ["/data/claude", "/data/vault"]

WORKDIR /data/vault

ENTRYPOINT ["claude-vault"]
CMD ["--help"]
