#!/usr/bin/env python3
"""Sync learning-module display names and per-model prompt suggestions into Open WebUI.

Runs inside the local-ai-open-webui container (which already ships Python 3 + sqlite3),
updating /app/backend/data/webui.db from /config/open-webui/tutor-presets.json while
preserving existing model metadata, capabilities, and tuning parameters.
"""

from __future__ import annotations

import argparse
import json
import os
import sqlite3
import sys
import time
from pathlib import Path
from typing import Any

DEFAULT_DB_PATH = "/app/backend/data/webui.db"
DEFAULT_PRESETS_PATH = "/config/open-webui/tutor-presets.json"


def parse_json_object(raw: str | None) -> dict[str, Any]:
    if not raw:
        return {}
    try:
        parsed = json.loads(raw)
        return parsed if isinstance(parsed, dict) else {}
    except json.JSONDecodeError:
        return {}


def parse_positive_int(raw: str | None) -> int | None:
    if not raw:
        return None
    raw = raw.strip()
    if raw.isdigit() and int(raw) > 0:
        return int(raw)
    return None


def wait_for_model_table(db_path: Path, wait_seconds: int) -> sqlite3.Connection:
    deadline = time.time() + max(0, wait_seconds)
    while True:
        if db_path.exists():
            conn = sqlite3.connect(str(db_path), timeout=30.0)
            try:
                row = conn.execute(
                    "SELECT name FROM sqlite_master WHERE type='table' AND name='model'"
                ).fetchone()
                if row:
                    return conn
            except sqlite3.OperationalError:
                pass
            conn.close()

        if time.time() >= deadline:
            raise RuntimeError(
                f"Open WebUI database '{db_path}' (or its 'model' table) is not ready yet."
            )
        time.sleep(1.0)


def resolve_user_id(conn: sqlite3.Connection) -> str:
    try:
        row = conn.execute(
            "SELECT id FROM user WHERE role = 'admin' ORDER BY created_at ASC LIMIT 1"
        ).fetchone()
        if row and row[0]:
            return str(row[0])
        row = conn.execute(
            "SELECT id FROM user ORDER BY created_at ASC LIMIT 1"
        ).fetchone()
        if row and row[0]:
            return str(row[0])
    except sqlite3.OperationalError:
        pass
    return "system"


def sync_presets(db_path: Path, presets_path: Path, wait_seconds: int) -> tuple[int, int]:
    data = json.loads(presets_path.read_text(encoding="utf-8"))
    tutors = data.get("tutors", [])
    if not isinstance(tutors, list) or not tutors:
        raise ValueError(f"No tutors found in {presets_path}")

    num_thread = parse_positive_int(os.environ.get("OLLAMA_NUM_THREAD"))
    now = int(time.time())

    conn = wait_for_model_table(db_path, wait_seconds)
    created = 0
    updated = 0
    try:
        user_id = resolve_user_id(conn)
        columns = {
            row[1] for row in conn.execute("PRAGMA table_info(model)").fetchall()
        }

        with conn:
            for tutor in tutors:
                model_id = tutor["id"]
                name = tutor["name"]
                description = tutor.get("description")
                suggestions = tutor.get("suggestion_prompts")

                existing = conn.execute(
                    "SELECT meta, params FROM model WHERE id = ?",
                    (model_id,),
                ).fetchone()

                if existing:
                    meta = parse_json_object(existing[0])
                    params = parse_json_object(existing[1])
                else:
                    meta = {}
                    params = {}

                if description is not None:
                    meta["description"] = description
                if isinstance(suggestions, list):
                    meta["suggestion_prompts"] = suggestions

                capabilities = meta.get("capabilities")
                if not isinstance(capabilities, dict):
                    capabilities = {}
                capabilities["builtin_tools"] = False
                meta["capabilities"] = capabilities

                params.setdefault("function_calling", "legacy")
                if num_thread is not None and "num_thread" not in params:
                    params["num_thread"] = num_thread

                meta_json = json.dumps(meta, ensure_ascii=False)
                params_json = json.dumps(params, ensure_ascii=False)

                if existing:
                    conn.execute(
                        """
                        UPDATE model
                        SET name = ?, meta = ?, params = ?, updated_at = ?, is_active = 1
                        WHERE id = ?
                        """,
                        (name, meta_json, params_json, now, model_id),
                    )
                    updated += 1
                else:
                    insert_cols = [
                        "id",
                        "user_id",
                        "base_model_id",
                        "name",
                        "params",
                        "meta",
                        "updated_at",
                        "created_at",
                        "is_active",
                    ]
                    insert_vals: list[Any] = [
                        model_id,
                        user_id,
                        None,
                        name,
                        params_json,
                        meta_json,
                        now,
                        now,
                        1,
                    ]
                    if "version_id" in columns:
                        insert_cols.append("version_id")
                        insert_vals.append(None)

                    placeholders = ", ".join("?" for _ in insert_cols)
                    col_list = ", ".join(insert_cols)
                    conn.execute(
                        f"INSERT INTO model ({col_list}) VALUES ({placeholders})",
                        insert_vals,
                    )
                    created += 1
    finally:
        conn.close()

    return created, updated


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Sync learning-module names and suggestion prompts into Open WebUI."
    )
    parser.add_argument("--db", default=DEFAULT_DB_PATH, help="Path to Open WebUI webui.db")
    parser.add_argument(
        "--presets",
        default=DEFAULT_PRESETS_PATH,
        help="Path to tutor-presets.json",
    )
    parser.add_argument(
        "--wait",
        type=int,
        default=30,
        help="Seconds to wait for webui.db initialization (default: 30)",
    )
    args = parser.parse_args()

    try:
        created, updated = sync_presets(Path(args.db), Path(args.presets), args.wait)
    except Exception as exc:
        print(f"Error syncing Open WebUI tutor presets: {exc}", file=sys.stderr)
        return 1

    print(
        f"Synced {created + updated} learning-module presets into Open WebUI "
        f"({created} created, {updated} updated)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
