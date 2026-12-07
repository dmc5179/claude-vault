# claude-vault (Containerized)

Containerized deployment of [claude-vault](https://github.com/MarioPadilla/claude-vault) for archiving and searching Claude CLI session transcripts.

claude-vault processes `.jsonl` transcripts into structured Markdown documents and builds an offline SQLite search index with FTS5. The vault directory can be opened in Obsidian or any Markdown editor for browsing.

## Quick Start

```bash
# Build the image
chmod +x build.sh && ./build.sh

# One-shot ingestion of existing sessions
mkdir -p ~/.claude-vault
podman run --rm \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest init
podman run --rm \
    -v ~/.claude/projects:/data/claude/projects:ro,z \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest sync /data/claude

# Register the path the watcher syncs (persisted in the vault)
podman run --rm \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest watch-add /data/claude --source code

# Enable continuous syncing via Quadlet
mkdir -p ~/.config/containers/systemd/
cp quadlets/claude-vault-watch.container  ~/.config/containers/systemd/
cp quadlets/claude-vault-resume.service   ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user start claude-vault-watch
systemctl --user enable --now claude-vault-resume
```

## Documentation

| Guide | Description |
|-------|-------------|
| [docs/01-installation.md](docs/01-installation.md) | Native (non-containerized) installation and ingestion |
| [docs/02-search-and-cli.md](docs/02-search-and-cli.md) | CLI usage and search capabilities |
| [docs/03-containerized-deployment.md](docs/03-containerized-deployment.md) | Podman container, Quadlets, and automated syncing |

## Layout

```
claude-vault/
├── Containerfile          # Multi-stage UBI 9 build (ubi:latest builder, ubi-minimal:latest runtime)
├── build.sh               # Podman build wrapper
├── docs/
│   ├── 01-installation.md
│   ├── 02-search-and-cli.md
│   └── 03-containerized-deployment.md
└── quadlets/
    ├── claude-vault-watch.container   # Continuous session watcher
    └── claude-vault-resume.service   # Restart watcher on resume from suspend
```

## Note on MCP

The upstream claude-vault project does not currently include an MCP server. Search is available via the CLI or SQLite database directly. See [docs/02-search-and-cli.md](docs/02-search-and-cli.md) for details.

## Licensing

This repo, meaning the Containerfile, build script, quadlets and docs, is licensed under Apache-2.0 (see [LICENSE](LICENSE)).

The container image also contains the upstream [claude-vault](https://github.com/MarioPadilla/claude-vault) application. Its author licenses it as `AGPL-3.0-or-later OR Commercial` (per its `pyproject.toml`), and the image distributes it under the AGPL. The build installs a pinned upstream release tag (`CLAUDE_VAULT_VERSION` in the Containerfile); the source for that tag is linked in the image's `io.github.mariopadilla.claude-vault.source` label:

```bash
podman image inspect quay.io/danclark/claude-vault:latest \
    --format '{{index .Labels "org.opencontainers.image.version"}} {{index .Labels "io.github.mariopadilla.claude-vault.source"}}'
```
