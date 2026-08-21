# claude-vault: Containerized Deployment

Build and run claude-vault in a Podman container with user-level systemd services via Quadlets.

---

## Prerequisites

- **Podman 4.x+** (rootless mode)
- **systemd** user session

```bash
podman --version
loginctl enable-linger $USER
```

No Python or other runtime dependencies are needed on the host. The container images are based on Red Hat UBI 9 (`ubi:latest` for the build stage, `ubi-minimal:latest` for the runtime stage).

### RHEL Subscription Leak on Fedora Hosts

On subscribed RHEL or Fedora hosts, Podman automatically mounts host entitlement certificates into containers via `/run/secrets/`. This causes RHEL repos (`rhel-9-for-x86_64-baseos-rpms`, `rhel-9-for-x86_64-appstream-rpms`) to appear **enabled** inside UBI containers alongside the public UBI repos, which can lead to metadata errors, timeouts, or packages resolving from RHEL instead of UBI.

The Containerfile handles this by passing `--disableplugin=subscription-manager` on all `dnf` and `microdnf` commands, which prevents the plugin from injecting RHEL repos. Only the public UBI CDN repos are used. No manual `--disablerepo`/`--enablerepo` flags are needed.

---

## 1. Building the Container Image

```bash
chmod +x build.sh
./build.sh
```

Pin to a specific release:
```bash
CLAUDE_VAULT_VERSION=v0.3.0 ./build.sh
```

Force a clean rebuild:
```bash
./build.sh --no-cache
```

Verify:
```bash
podman images quay.io/danclark/claude-vault
```

### Container Modes

The entrypoint is the `claude-vault` CLI directly. All subcommands are available:

| Mode | Command | Description |
|------|---------|-------------|
| `init` | `podman run --rm ... init` | Initialize vault directory structure |
| `sync` | `podman run --rm ... sync /data/claude` | One-shot import of session history |
| `watch` | `podman run -d ... watch /data/claude` | Continuous file watcher |
| `search` | `podman run --rm ... search "query"` | FTS5 search across the archive |

---

## 2. Manual Ingestion of Existing Sessions

Back-fill your existing session transcripts from `~/.claude/projects/`:

```bash
mkdir -p ~/.claude-vault

# Initialize vault structure
podman run --rm \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest init

# One-shot sync
podman run --rm \
    -v ~/.claude:/data/claude:ro,z \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest sync /data/claude
```

Verify:
```bash
ls ~/.claude-vault/

podman run --rm \
    -v ~/.claude-vault:/data/vault:ro,z \
    quay.io/danclark/claude-vault:latest search "your search term"
```

### Standalone Python Fallback

If the built-in sync fails, use the standalone Python script on the host:

```bash
python3 import_sessions.py
```

---

## 3. Continuous Syncing with Quadlets

Podman Quadlets are declarative `.container` files that systemd generators translate into native systemd units.

### Install the Quadlet and Resume Handler

```bash
mkdir -p ~/.config/containers/systemd/
mkdir -p ~/.config/systemd/user/

cp quadlets/claude-vault-watch.container  ~/.config/containers/systemd/
cp quadlets/claude-vault-resume.service   ~/.config/systemd/user/
systemctl --user daemon-reload
```

### Enable and Start the Watcher

```bash
systemctl --user enable --now claude-vault-watch claude-vault-resume
systemctl --user status claude-vault-watch
```

Check logs:
```bash
journalctl --user -u claude-vault-watch -f
```

### Suspend and Resume Handling

When the system suspends, the container process freezes with the kernel and resumes afterward — it does not crash, so `Restart=on-failure` alone would not trigger. However, inotify watchers can miss events and internal timers go stale after resume.

The `claude-vault-resume.service` monitors D-Bus for logind's `PrepareForSleep(false)` signal. When the system wakes, it waits 2 seconds for the filesystem to stabilize, then restarts the watcher container. This is necessary because systemd's `sleep.target` is system-level only — user services cannot bind to it directly.

Verify the resume handler is running:
```bash
systemctl --user status claude-vault-resume
```

Test manually (simulate what happens on resume):
```bash
systemctl --user restart claude-vault-watch
```

---

## 4. Managing the Service

```bash
systemctl --user stop claude-vault-watch
systemctl --user restart claude-vault-watch
systemctl --user disable claude-vault-watch
systemctl --user list-units 'claude-vault-*'
```

---

## 5. Rebuilding and Updating

```bash
./build.sh --no-cache
systemctl --user restart claude-vault-watch
```

With `AutoUpdate=local` in the quadlet (already configured):
```bash
podman auto-update
```

---

## 6. Directory Layout

| Path | Purpose | Container Mount |
|------|---------|-----------------|
| `~/.claude/` | Claude CLI sessions and config | `/data/claude` (read-only) |
| `~/.claude-vault/` | Markdown archive and SQLite index | `/data/vault` (read-write) |
| `~/.config/containers/systemd/` | Quadlet files | — (host only) |

---

## 7. Troubleshooting

### SELinux Denials

The `:z` suffix on volume flags handles relabeling. If problems persist:
```bash
sudo ausearch -m AVC -ts recent
```

### Container Fails to Start

```bash
podman run --rm -it \
    -v ~/.claude:/data/claude:ro,z \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest watch /data/claude
```

### Quadlet Unit Not Generated

```bash
ls -la ~/.config/containers/systemd/
systemctl --user daemon-reload
/usr/lib/systemd/system-generators/podman-system-generator --user --dryrun 2>&1
```

### Stale Database After Rebuild

```bash
cp ~/.claude-vault/.claude-vault.db ~/.claude-vault/.claude-vault.db.bak
# Then re-run sync (see Section 2)
```
