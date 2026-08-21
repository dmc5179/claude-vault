# claude-vault: Installation and Session Ingestion on Fedora 43

This document covers system dependency setup, native installation of **claude-vault**, and manual ingestion of existing Claude CLI session history.

---

## 1. System Dependencies (Fedora 43)

```bash
sudo dnf update -y

sudo dnf install -y \
    python3 \
    python3-pip \
    python3-devel \
    sqlite \
    sqlite-devel \
    gcc \
    git
```

---

## 2. Installing claude-vault

claude-vault processes `.jsonl` transcripts into structured Markdown documents for local storage and builds an offline SQLite search index.

```bash
git clone https://github.com/MarioPadilla/claude-vault.git ~/.claude-vault-src
cd ~/.claude-vault-src
python3 -m venv venv
source venv/bin/activate
pip install -e .

claude-vault --help
```

---

## 3. Ingesting Existing Claude CLI Sessions

Existing sessions live in `~/.claude/projects/*/` as raw `.jsonl` transcripts.

### Step 1: Initialize the Vault

```bash
mkdir -p ~/.claude-vault
cd ~/.claude-vault
~/.claude-vault-src/venv/bin/claude-vault init
```

### Step 2: Back-fill Sync

```bash
~/.claude-vault-src/venv/bin/claude-vault sync ~/.claude
```

### Option: Standalone Python Fallback

A standalone Python import script is provided at `import_sessions.py` in this directory. It reads `.jsonl` transcripts and writes sessions into a SQLite database that matches claude-vault's schema:

```bash
python3 import_sessions.py
```

This is useful when the full claude-vault installation is unavailable.

---

## 4. Automation and Continuous Ingestion

### Option A: Shell Alias (Light Use)

Add a sync trigger to your `~/.bashrc` or `~/.zshrc`:

```bash
alias claude='claude; ~/.claude-vault-src/venv/bin/claude-vault sync ~/.claude >/dev/null 2>&1 &'
```

### Option B: Systemd User Service (Native)

Create `~/.config/systemd/user/claude-vault-watch.service`:

```ini
[Unit]
Description=Claude Vault Continuous Session Watcher
After=network.target

[Service]
Type=simple
ExecStart=/home/%u/.claude-vault-src/venv/bin/claude-vault watch ~/.claude
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now claude-vault-watch.service
systemctl --user status claude-vault-watch.service
```

### Option C: Containerized Quadlet Service (Recommended)

See [03-containerized-deployment.md](03-containerized-deployment.md) for running claude-vault as a Podman Quadlet.
