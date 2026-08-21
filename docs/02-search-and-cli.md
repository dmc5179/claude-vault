# claude-vault: Search and CLI Usage

claude-vault provides FTS5-powered search across your archived Claude CLI sessions. It is a CLI tool — no MCP server is currently available upstream.

---

## 1. CLI Subcommands

| Command | Description |
|---------|-------------|
| `claude-vault init` | Initialize vault directory structure |
| `claude-vault sync <path>` | One-shot import of Claude CLI session transcripts |
| `claude-vault watch <path>` | Continuous file watcher for real-time syncing |
| `claude-vault search <query>` | FTS5 keyword search across archived sessions |
| `claude-vault status` | Show vault statistics and last sync time |
| `claude-vault retag` | Re-process tags on existing vault entries |
| `claude-vault verify` | Verify vault integrity |
| `claude-vault config` | View or modify vault configuration |

---

## 2. Searching the Vault

### Via CLI

```bash
claude-vault search "dnf setup fedora"
claude-vault search "database migration auth"
```

### Via SQLite Directly

```bash
sqlite3 ~/.claude-vault/.claude-vault.db \
    "SELECT session_id, title FROM conversations WHERE content MATCH 'fedora dnf' LIMIT 5;"
```

### Via Containerized CLI

```bash
podman run --rm \
    -v ~/.claude-vault:/data/vault:ro,z \
    quay.io/danclark/claude-vault:latest search "your search term"
```

---

## 3. Vault Output Structure

claude-vault generates structured Markdown files organized by session. Each session transcript is converted into a readable document with:

- Session metadata (timestamp, project, duration)
- Conversation turns with role labels
- Code blocks preserved from tool output
- Tags extracted from content

The vault directory (`~/.claude-vault/` by default) can be opened directly in Obsidian or any Markdown editor for browsing.

---

## 4. Note on MCP

The upstream claude-vault project does not currently include an MCP server. To query vault data from within Claude Code, use the SQLite database directly or invoke the containerized CLI via a shell command.
