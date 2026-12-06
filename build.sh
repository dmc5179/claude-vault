#!/bin/bash
# Build the claude-vault container image on UBI 9.
#
# Usage:
#   ./build.sh                       # build with defaults
#   ./build.sh --no-cache            # force full rebuild
#   CLAUDE_VAULT_VERSION=v0.9.2 ./build.sh  # build a different upstream tag
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE_NAME="${IMAGE_NAME:-quay.io/danclark/claude-vault}"  # must match Image= in the quadlet
IMAGE_TAG="${IMAGE_TAG:-latest}"
CLAUDE_VAULT_VERSION="${CLAUDE_VAULT_VERSION:-v0.9.1}"  # upstream tag; bump deliberately and test

echo "Building ${IMAGE_NAME}:${IMAGE_TAG} (claude-vault@${CLAUDE_VAULT_VERSION})"
echo "  Base: UBI 9 (ubi:latest builder, ubi-minimal:latest runtime)"

podman build \
    --build-arg "CLAUDE_VAULT_VERSION=${CLAUDE_VAULT_VERSION}" \
    -t "${IMAGE_NAME}:${IMAGE_TAG}" \
    -f "${SCRIPT_DIR}/Containerfile" \
    "${SCRIPT_DIR}" \
    "$@"

echo ""
echo "Done. Image: ${IMAGE_NAME}:${IMAGE_TAG}"
echo ""
echo "Quick test:"
echo "  podman run --rm ${IMAGE_NAME}:${IMAGE_TAG} --help"
