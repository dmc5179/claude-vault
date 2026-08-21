#!/usr/bin/env python3
"""
Standalone fallback ingestion for claude-vault.

Reads .jsonl transcripts from ~/.claude/projects/ and writes conversations
to a SQLite database matching claude-vault's search index schema.

Use this when the full claude-vault installation is unavailable:
    python3 import_sessions.py
    python3 import_sessions.py --claude-dir /path/to/.claude --vault /path/to/.claude-vault
"""

import argparse
import json
import sqlite3
from pathlib import Path


DEFAULT_CLAUDE_DIR = Path.home() / ".claude" / "projects"
DEFAULT_VAULT_PATH = Path.home() / ".claude-vault"


def setup_db(conn):
    with conn:
        conn.execute("""
            CREATE TABLE IF NOT EXISTS conversations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id TEXT NOT NULL UNIQUE,
                project TEXT,
                title TEXT,
                content TEXT NOT NULL,
                first_timestamp TEXT,
                last_timestamp TEXT,
                message_count INTEGER DEFAULT 0,
                source_file TEXT
            );
        """)
        conn.execute("""
            CREATE VIRTUAL TABLE IF NOT EXISTS conversations_fts
            USING fts5(title, content, content=conversations, content_rowid=id);
        """)
        conn.execute("""
            CREATE INDEX IF NOT EXISTS idx_conversations_project
            ON conversations(project);
        """)


def extract_title(messages):
    for msg in messages:
        role = msg.get("type") or msg.get("role", "")
        if role in ("human", "user"):
            text = str(msg.get("message") or msg.get("content", ""))
            if text.strip():
                return text.strip()[:120]
    return "Untitled session"


def import_sessions(claude_dir, vault_path):
    vault_path.mkdir(parents=True, exist_ok=True)
    db_path = vault_path / ".claude-vault.db"
    conn = sqlite3.connect(db_path)
    setup_db(conn)

    if not claude_dir.exists():
        print(f"Directory {claude_dir} does not exist.")
        return

    jsonl_files = list(claude_dir.rglob("*.jsonl"))
    print(f"Found {len(jsonl_files)} transcript files.")

    imported = 0
    skipped = 0
    for file_path in jsonl_files:
        session_id = file_path.stem
        project_name = file_path.parent.name

        existing = conn.execute(
            "SELECT 1 FROM conversations WHERE session_id = ?", (session_id,)
        ).fetchone()
        if existing:
            skipped += 1
            continue

        messages = []
        with open(file_path, "r", encoding="utf-8") as f:
            for line in f:
                try:
                    messages.append(json.loads(line))
                except json.JSONDecodeError:
                    continue

        if not messages:
            continue

        title = extract_title(messages)
        content_parts = []
        timestamps = []

        for msg in messages:
            role = msg.get("type") or msg.get("role", "unknown")
            text = str(msg.get("message") or msg.get("content", ""))
            ts = msg.get("timestamp", "")
            if ts:
                timestamps.append(ts)
            if text.strip():
                content_parts.append(f"[{role}] {text}")

        full_content = "\n\n".join(content_parts)
        first_ts = timestamps[0] if timestamps else ""
        last_ts = timestamps[-1] if timestamps else ""

        with conn:
            cur = conn.execute(
                """INSERT OR IGNORE INTO conversations
                   (session_id, project, title, content, first_timestamp,
                    last_timestamp, message_count, source_file)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
                (session_id, project_name, title, full_content,
                 first_ts, last_ts, len(messages), str(file_path)),
            )
            if cur.lastrowid:
                conn.execute(
                    """INSERT INTO conversations_fts(rowid, title, content)
                       VALUES (?, ?, ?)""",
                    (cur.lastrowid, title, full_content),
                )
                imported += 1

    conn.close()
    print(f"Imported {imported} sessions into {db_path} ({skipped} already existed)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Import Claude CLI sessions into claude-vault format")
    parser.add_argument(
        "--claude-dir", type=Path, default=DEFAULT_CLAUDE_DIR,
        help=f"Path to Claude projects directory (default: {DEFAULT_CLAUDE_DIR})",
    )
    parser.add_argument(
        "--vault", type=Path, default=DEFAULT_VAULT_PATH,
        help=f"Path to vault directory (default: {DEFAULT_VAULT_PATH})",
    )
    args = parser.parse_args()
    import_sessions(args.claude_dir, args.vault)
