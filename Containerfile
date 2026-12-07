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
#
# Licensing: the claude-vault application installed in this image is
# upstream's code, licensed AGPL-3.0-or-later (or commercially) by its
# author; its source is the upstream tag named in the labels below. The
# packaging in this repo (Containerfile, build.sh, quadlets, docs) is
# Apache-2.0.

# Upstream release tag to build. Bump deliberately and test (docs/03, section 5).
ARG CLAUDE_VAULT_VERSION=v0.9.1

FROM registry.access.redhat.com/ubi9/ubi:latest AS builder

RUN dnf --disableplugin=subscription-manager \
        install -y --setopt=install_weak_deps=False \
        python3 python3-pip python3-devel \
        sqlite sqlite-devel gcc git && \
    dnf clean all

ARG CLAUDE_VAULT_VERSION
RUN git clone --depth 1 --branch "${CLAUDE_VAULT_VERSION}" \
    https://github.com/MarioPadilla/claude-vault.git /build/claude-vault

WORKDIR /build/claude-vault
RUN python3 -m venv /opt/claude-vault/venv && \
    /opt/claude-vault/venv/bin/pip install --no-cache-dir .

# --- runtime stage ---
FROM registry.access.redhat.com/ubi9/ubi-minimal:latest

ARG CLAUDE_VAULT_VERSION
# Override the base image's name/summary/description, which describe
# ubi-minimal itself.
LABEL name="claude-vault" \
      summary="claude-vault session archiver and search index on UBI 9" \
      description="claude-vault ${CLAUDE_VAULT_VERSION} (https://github.com/MarioPadilla/claude-vault) packaged on UBI 9 minimal." \
      org.opencontainers.image.title="claude-vault" \
      org.opencontainers.image.version="${CLAUDE_VAULT_VERSION}" \
      org.opencontainers.image.source="https://github.com/dmc5179/claude-vault" \
      org.opencontainers.image.licenses="AGPL-3.0-or-later AND Apache-2.0" \
      io.github.mariopadilla.claude-vault.source="https://github.com/MarioPadilla/claude-vault/tree/${CLAUDE_VAULT_VERSION}"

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
