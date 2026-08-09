#!/usr/bin/env python3
"""Reduce privileged Hermes service state to a tiny, content-free JSON snapshot.

This file is a deployment artifact only. OpenUsage never runs it and it is not installed by the
local fork build. A root-owned systemd timer may run it on Hermes after separate approval.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path

AGENTS = (
    ("nia", "hermes-general-isolated.service"),
    ("gilfoyle", "hermes-coder-isolated.service"),
)
SAFE_PROJECT = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._ -]{0,79}$")


def service_is_active(unit: str) -> bool:
    try:
        result = subprocess.run(
            ["/usr/bin/systemctl", "is-active", "--quiet", unit],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=2,
            check=False,
        )
        return result.returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def safe_marker(directory: Path, agent_id: str, suffix: str) -> str | None:
    path = directory / f"{agent_id}.{suffix}"
    try:
        value = path.read_text(encoding="utf-8").strip()
    except OSError:
        return None
    return value


def agent_record(agent_id: str, unit: str, state_directory: Path, generated_at: str) -> dict[str, object]:
    active = service_is_active(unit)
    record: dict[str, object] = {
        "id": agent_id,
        "activity": "idle" if active else "unavailable",
        "health": "healthy" if active else "offline",
        "started_at": None,
        "last_seen_at": generated_at,
    }
    activity = safe_marker(state_directory, agent_id, "activity")
    if active and activity in {"running", "idle"}:
        record["activity"] = activity
    project = safe_marker(state_directory, agent_id, "project")
    if project and SAFE_PROJECT.fullmatch(project):
        record["project"] = project
    return record


def write_snapshot(output: Path, state_directory: Path) -> None:
    generated_at = datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
    payload = {
        "schema_version": 1,
        "generated_at": generated_at,
        "agents": [agent_record(agent_id, unit, state_directory, generated_at) for agent_id, unit in AGENTS],
    }
    output.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
    fd, temporary_name = tempfile.mkstemp(prefix=".agent-status.", dir=output.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, separators=(",", ":"), sort_keys=True)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary_name, 0o644)
        os.replace(temporary_name, output)
    finally:
        try:
            os.unlink(temporary_name)
        except FileNotFoundError:
            pass


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--state-directory", type=Path, default=Path("/run/openusage-agent-status"))
    args = parser.parse_args()
    write_snapshot(args.output, args.state_directory)


if __name__ == "__main__":
    main()
