#!/usr/bin/env bash
# Same publish steps as .github/workflows/pattern.yml, for a systemd timer.
# Exit 0 when there is nothing new or a publish succeeded.
# Exit 1 when resolve failed (nothing is pushed).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BRANCH="${STEAM_MONITOR_BRANCH:-main}"
SLUG="${STEAM_MONITOR_REPO_SLUG:-steamuck/steam-monitor}"
TOKEN_FILE="${STEAM_MONITOR_TOKEN_FILE:-$ROOT/.github_token}"
export STEAM_MONITOR_TOKEN_FILE="$TOKEN_FILE"
export STEAM_MONITOR_REPO_SLUG="$SLUG"

if [[ ! -s "$TOKEN_FILE" ]]; then
  echo "ERR: token yok: $TOKEN_FILE" >&2
  exit 1
fi
export GITHUB_TOKEN
GITHUB_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE")"

exec 9>"$ROOT/.pipeline.lock"
if ! flock -n 9; then
  echo "pipeline zaten çalışıyor, bu tur atlandı"
  exit 0
fi

pick_python() {
  local candidate
  if [[ -s "$ROOT/.python" ]]; then
    candidate="$(tr -d '\r\n' < "$ROOT/.python")"
    if [[ -x "$candidate" ]] && "$candidate" -c 'import tomllib' 2>/dev/null; then
      printf '%s\n' "$candidate"
      return
    fi
  fi
  for candidate in python3.13 python3.12 python3.11 python3; do
    if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c 'import sys,tomllib; raise SystemExit(0 if sys.version_info>=(3,11) else 1)' 2>/dev/null; then
      command -v "$candidate"
      return
    fi
  done
  echo "ERR: Python 3.11+ gerekli" >&2
  exit 1
}

PY="$(pick_python)"

export GIT_TERMINAL_PROMPT=0
# /etc/gitconfig is often mode 600. Opening it as the service user
# makes git exit 128 before any network call. Identity, safe.directory
# and the credential helper are passed with -c.
export HOME="$ROOT"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
unset XDG_CONFIG_HOME || true

git_cmd() {
  git -C "$ROOT" \
    -c safe.directory="$ROOT" \
    -c user.name="steam-monitor" \
    -c user.email="41898282+steam-monitor@users.noreply.github.com" \
    -c "credential.helper=!$ROOT/scripts/git-credential.sh" \
    "$@"
}

publish_branch() {
  # --autostash: a stray local edit (chmod, CRLF) must not block every publish.
  if ! git_cmd pull --rebase --autostash origin "$BRANCH"; then
    git_cmd rebase --abort || true
    echo "ERR: origin/$BRANCH ile rebase çakıştı, bu tur itilmedi" >&2
    exit 1
  fi
  git_cmd push origin "HEAD:$BRANCH"
}

sync_code() {
  git_cmd fetch origin "$BRANCH"
  local local_rev remote_rev
  local_rev="$(git_cmd rev-parse HEAD)"
  remote_rev="$(git_cmd rev-parse "origin/$BRANCH")"
  if [[ "$local_rev" == "$remote_rev" ]]; then
    return
  fi
  if git_cmd merge-base --is-ancestor HEAD "origin/$BRANCH" \
      && git_cmd diff --quiet \
      && git_cmd diff --cached --quiet; then
    git_cmd merge --ff-only "origin/$BRANCH"
    if [[ "${STEAM_MONITOR_REEXEC:-}" != "1" ]]; then
      export STEAM_MONITOR_REEXEC=1
      exec "$ROOT/scripts/run-pipeline.sh"
    fi
  fi
}

render_readme() {
  "$PY" "$ROOT/scripts/render_readme.py" "$ROOT/pattern/versions.json" "$ROOT/README.md"
}

sha_of() { sha256sum "$1" | awk '{print $1}'; }

sync_code

mapfile -t published < <(
  {
    if compgen -G "pattern/steamui/*.toml" >/dev/null; then
      basename -s .toml pattern/steamui/*.toml
    fi
    if compgen -G "pattern/steamclient/*.toml" >/dev/null; then
      for f in pattern/steamclient/*.toml; do
        sha="$(basename "$f" .toml)"
        if [[ -f "ipc/steamclient/$sha.toml" ]]; then
          printf '%s\n' "$sha"
        fi
      done
    fi
  } | sort -u
)

set +e
# shellcheck disable=SC2086
"$PY" tools/fetch_client.py --out bins/ --channels stable beta \
  --published-shas ${published[@]+"${published[@]}"} \
  --versions-file pattern/versions.json
CODE=$?
set -e

skip=0
versions_only=0
if [[ "$CODE" -eq 2 || "$CODE" -eq 3 ]]; then
  skip=1
  [[ "$CODE" -eq 3 ]] && versions_only=1
elif [[ "$CODE" -ne 0 ]]; then
  exit "$CODE"
fi

channels=()
declare -A sha_sc sha_sui
for channel in stable beta; do
  if [[ -f "bins/$channel/steamclient64.dll" ]]; then
    channels+=("$channel")
    sha_sc[$channel]="$(sha_of "bins/$channel/steamclient64.dll")"
    sha_sui[$channel]="$(sha_of "bins/$channel/SteamUI.dll")"
  fi
done

if [[ "$versions_only" -eq 1 ]]; then
  render_readme
  git_cmd add pattern/versions.json README.md
  if git_cmd diff --cached --quiet; then
    echo "versions.json değişmedi"
    exit 0
  fi
  git_cmd commit -m "Record Steam build versions published under another channel"
  publish_branch
  exit 0
fi

if [[ "$skip" -eq 1 ]]; then
  echo "yeni Steam derlemesi yok"
  exit 0
fi

: > skips.txt
code_all=0
for channel in "${channels[@]}"; do
  set +e
  "$PY" tools/resolve_patterns.py resolve \
    --dll "bins/$channel/steamclient64.dll" --side steamclient \
    --out-dir pattern/ > "resolve_sc_$channel.log" 2>&1
  code_sc=$?
  "$PY" tools/resolve_patterns.py resolve \
    --dll "bins/$channel/SteamUI.dll" --side steamui \
    --out-dir pattern/ > "resolve_sui_$channel.log" 2>&1
  code_sui=$?
  "$PY" tools/resolve_ipc.py resolve \
    --dll "bins/$channel/steamclient64.dll" --channel "$channel" \
    --out-dir ipc/ > "resolve_ipc_$channel.log" 2>&1
  code_ipc=$?
  set -e
  cat "resolve_sc_$channel.log" "resolve_sui_$channel.log" "resolve_ipc_$channel.log"
  grep -E '^FAIL ' "resolve_sc_$channel.log" "resolve_sui_$channel.log" "resolve_ipc_$channel.log" >> skips.txt || true
  if [[ "$code_sc" -ne 0 || "$code_sui" -ne 0 || "$code_ipc" -ne 0 ]]; then
    code_all=1
  fi
done

read_stable() {
  "$PY" - <<'PY'
import json
v = json.load(open("pattern/versions.json"))
s = {k: d for k, d in v.items() if d.get("channel") == "stable"}
if s:
    d = s[max(s, key=int)]
    print(d.get("steamclient64.dll", ""), d.get("SteamUI.dll", ""))
else:
    print("", "")
PY
}

if [[ "$code_all" -ne 0 ]]; then
  read -r stable_sc stable_sui < <(read_stable)
  beta_sc="${sha_sc[beta]:-}"
  beta_sui="${sha_sui[beta]:-}"
  needle="beta ${beta_sc}/${beta_sui}"
  {
    echo "Resolve blocked on the Ubuntu publisher."
    echo ""
    echo "Nothing was published (block-on-failure). Triage the skipped entries, then re-run:"
    echo "  sudo systemctl start steam-monitor.service"
    echo ""
    cat skips.txt
  } > issue_body.md
  if ISSUE_NEEDLE="$needle" "$PY" "$ROOT/scripts/github_api.py" has-title; then
    echo "blocked issue already open for $needle"
  else
    ISSUE_TITLE="Pattern resolve blocked: stable ${stable_sc}/${stable_sui}, beta ${beta_sc}/${beta_sui}" \
      ISSUE_BODY_FILE="$ROOT/issue_body.md" \
      "$PY" "$ROOT/scripts/github_api.py" create || true
  fi
  echo "ERR: resolve başarısız, bu tur yayınlanmadı" >&2
  exit 1
fi

render_readme
ver() {
  "$PY" -c 'import json,sys; print(json.load(open(sys.argv[1])).get("version","skipped"))' "bins/$1/versions.json" 2>/dev/null || echo skipped
}
git_cmd add pattern/ ipc/ README.md
if git_cmd diff --cached --quiet; then
  echo "yayınlanacak değişiklik yok"
else
  git_cmd commit -m "Update Steam rule patterns (stable $(ver stable), beta $(ver beta))"
  publish_branch
fi

ISSUE_COMMENT="Bu çalıştırmada çözüm ve yayın tamamlandı. Kayıtlı eski derleme yeni sürümle değişti, bu yüzden kapatıldı." \
  "$PY" "$ROOT/scripts/github_api.py" close-blocked || true
