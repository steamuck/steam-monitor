#!/usr/bin/env python3
"""Render README.md from pattern/versions.json.

Matches templates/readme.md (knap) so a publisher without Node still
writes the same table the GitHub Action writes.
"""
from __future__ import annotations

import json
import sys
from datetime import datetime, timezone
from pathlib import Path


def cell(sha: str, folder: str) -> str:
    if not sha:
        return "-"
    return f"[{sha[:12]}]({folder}/{sha}.toml)"


def render(versions: dict) -> str:
    rows = sorted(((int(key), data) for key, data in versions.items()), reverse=True)
    lines = [
        "# Steam Client Pattern TOMLs",
        "",
        "Automatically published by steam-monitor. Do not edit by hand.",
        "",
        "## Latest Steam client versions",
        "",
        "The version number is the client build's Unix timestamp; the Updated column shows it in UTC.",
        "",
        "| Version | Channel | Updated (UTC) | steamclient64.dll | SteamUI.dll | IPC |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for ver, data in rows:
        channel = "Beta" if data.get("channel") == "beta" else "Stable"
        updated = datetime.fromtimestamp(ver, timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")
        steamclient = data.get("steamclient64.dll") or ""
        steamui = data.get("SteamUI.dll") or ""
        lines.append(
            "| {ver} | {channel} | {updated} | {sc} | {sui} | {ipc} |".format(
                ver=ver,
                channel=channel,
                updated=updated,
                sc=cell(steamclient, "pattern/steamclient"),
                sui=cell(steamui, "pattern/steamui"),
                ipc=cell(steamclient, "ipc/steamclient"),
            )
        )
    lines.append("")
    lines.append("Pipeline docs: [docs/pipeline.md](docs/pipeline.md).")
    lines.append("")
    return "\n".join(lines)


def main() -> None:
    src = Path(sys.argv[1])
    dst = Path(sys.argv[2])
    versions = json.loads(src.read_text(encoding="utf-8"))
    dst.write_text(render(versions), encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
