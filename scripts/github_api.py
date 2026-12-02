#!/usr/bin/env python3
"""Small GitHub Issues client used when a resolve run is blocked or recovers."""
from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

API = "https://api.github.com"


def token() -> str:
    value = os.environ.get("GITHUB_TOKEN", "").strip()
    if value:
        return value
    path = Path(os.environ.get("STEAM_MONITOR_TOKEN_FILE", "/opt/steam-monitor/.github_token"))
    return path.read_text(encoding="utf-8").strip()


def slug() -> str:
    return os.environ.get("STEAM_MONITOR_REPO_SLUG", "steamuck/steam-monitor")


def request(method: str, path: str, body: dict | None = None) -> object:
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(
        API + path,
        data=data,
        method=method,
        headers={
            "Authorization": "Bearer " + token(),
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "steam-monitor",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            raw = resp.read().decode("utf-8")
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")
        raise SystemExit(f"GitHub API {method} {path} -> {exc.code}: {detail}") from exc
    return json.loads(raw) if raw else None


def list_open() -> list[dict]:
    found: list[dict] = []
    page = 1
    while True:
        batch = request("GET", f"/repos/{slug()}/issues?state=open&per_page=100&page={page}")
        if not isinstance(batch, list) or not batch:
            break
        found.extend(item for item in batch if "pull_request" not in item)
        if len(batch) < 100:
            break
        page += 1
    return found


def blocked(issues: list[dict]) -> list[dict]:
    return [item for item in issues if "Pattern resolve blocked" in item.get("title", "")]


def cmd_has_title() -> None:
    needle = os.environ["ISSUE_NEEDLE"]
    for item in list_open():
        if needle in item.get("title", ""):
            print(item["number"])
            return
    raise SystemExit(1)


def cmd_create() -> None:
    title = os.environ["ISSUE_TITLE"]
    body = Path(os.environ["ISSUE_BODY_FILE"]).read_text(encoding="utf-8")
    created = request("POST", f"/repos/{slug()}/issues", {"title": title, "body": body})
    print(created.get("html_url", ""))


def cmd_close_blocked() -> None:
    comment = os.environ.get("ISSUE_COMMENT", "Resolve recovered; closing.")
    for item in blocked(list_open()):
        number = item["number"]
        request("POST", f"/repos/{slug()}/issues/{number}/comments", {"body": comment})
        request("PATCH", f"/repos/{slug()}/issues/{number}", {"state": "closed"})
        print(f"closed #{number}")


def main() -> None:
    action = sys.argv[1] if len(sys.argv) > 1 else ""
    if action == "has-title":
        cmd_has_title()
    elif action == "create":
        cmd_create()
    elif action == "close-blocked":
        cmd_close_blocked()
    else:
        raise SystemExit("usage: github_api.py has-title|create|close-blocked")


if __name__ == "__main__":
    main()
