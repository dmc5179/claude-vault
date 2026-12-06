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

The build is pinned to an upstream release tag (default in `build.sh` and the `Containerfile`). To build a different tag or upstream `main`:
```bash
CLAUDE_VAULT_VERSION=v0.9.2 ./build.sh
CLAUDE_VAULT_VERSION=main ./build.sh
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
| `watch-add` | `podman run --rm ... watch-add /data/claude --source code` | Add a path to the persisted watch list |
| `watch` | `podman run -d ... watch` | Continuous file watcher over the watch list (takes no path argument) |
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
    -v ~/.claude/projects:/data/claude/projects:ro,z \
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

Register the path to watch. The watch list is stored in the vault volume; `watch` with an empty list runs but syncs nothing:

```bash
podman run --rm \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest watch-add /data/claude --source code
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

`build.sh` tags `quay.io/danclark/claude-vault:latest` by default, the image the quadlet runs. If you override `IMAGE_NAME`, the service keeps running the old image.

Upgrading claude-vault means building a newer upstream tag, and the CLI can change between releases (`watch` once dropped its path argument). Build it under a test tag, try it on a copy of the vault, and only then move `:latest`: if the `podman-auto-update` timer is enabled, its next run restarts the service on whatever `:latest` points to. Bump the default tag in `build.sh` and the `Containerfile`, then:

```bash
# Build under a test tag
CLAUDE_VAULT_VERSION=v0.9.2 IMAGE_TAG=candidate ./build.sh --no-cache

# Try it on a copy of the vault (drop the copied PID file first)
t=$(mktemp -d); cp -a ~/.claude-vault/. "$t"/; rm -f "$t"/.claude-vault/watch.pid
podman run --rm -v "$t":/data/vault:z quay.io/danclark/claude-vault:candidate status
podman run --rm -v "$t":/data/vault:z quay.io/danclark/claude-vault:candidate search "test"
podman run -d --name cv-candidate -e PYTHONUNBUFFERED=1 \
    -v ~/.claude/projects:/data/claude/projects:ro,z -v "$t":/data/vault:z \
    quay.io/danclark/claude-vault:candidate watch
sleep 30; podman logs cv-candidate | tail; podman rm -f cv-candidate; rm -rf "$t"

# Swap it in, keeping a rollback tag and a database backup
podman tag quay.io/danclark/claude-vault:latest quay.io/danclark/claude-vault:previous
cp ~/.claude-vault/.claude-vault/state.db ~/.claude-vault/.claude-vault/state.db.bak
podman tag quay.io/danclark/claude-vault:candidate quay.io/danclark/claude-vault:latest
systemctl --user restart claude-vault-watch
journalctl --user -u claude-vault-watch -n 20
```

With `AutoUpdate=local` in the quadlet (already configured), `podman auto-update` restarts the service when the local `:latest` tag points to a newer image than the running container:
```bash
podman auto-update
```

Roll back:
```bash
podman tag quay.io/danclark/claude-vault:previous quay.io/danclark/claude-vault:latest
systemctl --user restart claude-vault-watch
```

---

## 6. Directory Layout

| Path | Purpose | Container Mount |
|------|---------|-----------------|
| `~/.claude/projects/` | Claude CLI session transcripts | `/data/claude/projects` (read-only) |
| `~/.claude/` (everything else) | Credentials, settings, hooks | Not mounted |
| `~/.claude-vault/` | Markdown archive and SQLite index | `/data/vault` (read-write) |
| `~/.config/containers/systemd/` | Quadlet files | — (host only) |

---

## 7. Troubleshooting

### SELinux

Rootless containers run as `container_t`, which can't read files labeled `user_home_t`, the normal label for your home directory. The `:z` volume option gets around this by relabeling the mounted files to `container_file_t:s0`, a shared label that every container may access. The relabel is persistent: it changes the labels on the host, and new files created in a relabeled directory inherit the label.

What that means here:

- **Mount only what the container needs.** The quadlet mounts `~/.claude/projects` (transcripts), not all of `~/.claude`. Mounting the parent would relabel `.credentials.json` and `settings.json` too, putting your OAuth credentials and hook configuration under a label that any container process that escaped its mount namespace could read or write. The `:ro` mount option limits only this container; it doesn't change what the label allows.
- **Don't run `restorecon` on a mounted path while the service uses it.** That restores `user_home_t` and the watcher loses access. Do run it on the parts of `~/.claude` that are no longer mounted, for example after moving from the old whole-directory mount:
  ```bash
  systemctl --user stop claude-vault-watch
  restorecon -RFv ~/.claude           # -F: container_file_t is a "customizable" type, which restorecon skips without it
  systemctl --user start claude-vault-watch   # :z relabels only projects/
  ls -Zd ~/.claude ~/.claude/.credentials.json ~/.claude/projects
  ```
  A full-system relabel (`fixfiles relabel`, `/.autorelabel`) has the same effect on `projects/`. The next service start relabels it again.
- **Use `:z`, not `:Z`, for the vault.** `:Z` applies a label private to one container, so each one-shot `podman run` against the vault would take it away from the running watcher.

Alternatives, if you don't want host labels changed:

- `SecurityLabelDisable=true` in the quadlet (`--security-opt label=disable`) skips relabeling, but the container then runs without SELinux confinement, so an escape gets your user's full access.
- A custom policy from [udica](https://github.com/containers/udica) can give the container type read access to `user_home_t` without relabeling. It keeps confinement but needs root to install the policy module.

Check for denials:
```bash
sudo ausearch -m AVC -ts recent
```

### Container Fails to Start

```bash
podman run --rm -it \
    -v ~/.claude/projects:/data/claude/projects:ro,z \
    -v ~/.claude-vault:/data/vault:z \
    quay.io/danclark/claude-vault:latest watch
```

After a crash, a stale `~/.claude-vault/.claude-vault/watch.pid` can be left behind. The quadlet removes it before each start; remove it by hand when running the container manually.

### Quadlet Unit Not Generated

```bash
ls -la ~/.config/containers/systemd/
systemctl --user daemon-reload
/usr/lib/systemd/system-generators/podman-system-generator --user --dryrun 2>&1
```

### Stale Database After Rebuild

```bash
cp ~/.claude-vault/.claude-vault/state.db ~/.claude-vault/.claude-vault/state.db.bak
# Then re-run sync (see Section 2)
```
