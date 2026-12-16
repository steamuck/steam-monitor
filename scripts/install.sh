#!/usr/bin/env bash
# First install and re-install for the Steamuck steam-monitor publisher.
#   sudo ./scripts/install.sh
#   curl .../scripts/bootstrap.sh | sudo -E bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

need_root
export DEBIAN_FRONTEND=noninteractive

HERE_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
if [[ "$HERE_ROOT" != "$STEAM_MONITOR_ROOT" ]]; then
  apt-get update -y
  apt-get install -y git curl ca-certificates
  if [[ ! -d "$STEAM_MONITOR_ROOT/.git" ]]; then
    c_info "Klonlanıyor: $STEAM_MONITOR_REPO ($STEAM_MONITOR_BRANCH)"
    mkdir -p "$(dirname "$STEAM_MONITOR_ROOT")"
    git clone --branch "$STEAM_MONITOR_BRANCH" "$STEAM_MONITOR_REPO" "$STEAM_MONITOR_ROOT"
  fi
  chmod +x "$STEAM_MONITOR_ROOT/scripts/"*.sh "$STEAM_MONITOR_ROOT/scripts/"*.py || true
  exec "$STEAM_MONITOR_ROOT/scripts/install.sh"
fi

c_info "Kod eşitleniyor"
before="$(git -c safe.directory="$STEAM_MONITOR_ROOT" -C "$STEAM_MONITOR_ROOT" rev-parse HEAD)"
git -c safe.directory="$STEAM_MONITOR_ROOT" -C "$STEAM_MONITOR_ROOT" fetch origin "$STEAM_MONITOR_BRANCH"
if ! git -c safe.directory="$STEAM_MONITOR_ROOT" -C "$STEAM_MONITOR_ROOT" merge --ff-only "origin/$STEAM_MONITOR_BRANCH"; then
  c_warn "Fast-forward yapılamadı. Yerel yayın commit'i duruyor, kurulum ona göre sürüyor."
fi
after="$(git -c safe.directory="$STEAM_MONITOR_ROOT" -C "$STEAM_MONITOR_ROOT" rev-parse HEAD)"
if [[ "$before" != "$after" && "${STEAM_MONITOR_INSTALL_REEXEC:-}" != "1" ]]; then
  export STEAM_MONITOR_INSTALL_REEXEC=1
  exec "$STEAM_MONITOR_ROOT/scripts/install.sh"
fi

c_info "steam-monitor kurulumu"
echo "  Dizin : $STEAM_MONITOR_ROOT"
echo "  Repo  : $STEAM_MONITOR_REPO ($STEAM_MONITOR_BRANCH)"
echo

apt-get update -y
apt-get install -y git curl ca-certificates python3

ensure_python() {
  local candidate
  for candidate in python3.13 python3.12 python3.11 python3; do
    if command -v "$candidate" >/dev/null 2>&1 \
      && "$candidate" -c 'import sys,tomllib; raise SystemExit(0 if sys.version_info>=(3,11) else 1)' 2>/dev/null; then
      command -v "$candidate"
      return
    fi
  done
  apt-get install -y python3.12 || apt-get install -y python3.11
  for candidate in python3.13 python3.12 python3.11 python3; do
    if command -v "$candidate" >/dev/null 2>&1 \
      && "$candidate" -c 'import sys,tomllib; raise SystemExit(0 if sys.version_info>=(3,11) else 1)' 2>/dev/null; then
      command -v "$candidate"
      return
    fi
  done
  c_err "Python 3.11 veya üstü kurulamadı (tomllib şart)."
  exit 1
}

PY="$(ensure_python)"
printf '%s\n' "$PY" > "$STEAM_MONITOR_ROOT/.python"
c_ok "Python: $PY"
ensure_capstone "$PY" || exit 1

if ! id "$STEAM_MONITOR_USER" >/dev/null 2>&1; then
  useradd --system --home-dir "$STEAM_MONITOR_ROOT" --shell /usr/sbin/nologin "$STEAM_MONITOR_USER"
  c_ok "Kullanıcı: $STEAM_MONITOR_USER"
fi

TOKEN=""
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  TOKEN="$GITHUB_TOKEN"
elif [[ -s "$STEAM_MONITOR_ROOT/.github_token" ]]; then
  TOKEN="$(tr -d '\r\n' < "$STEAM_MONITOR_ROOT/.github_token")"
  c_info "Kayıtlı token kullanılacak"
elif [[ -s /opt/steamuck/.github_token ]]; then
  ask_yn USE_SERVER_TOKEN "Mevcut /opt/steamuck/.github_token kullanılsın mı?" "Y"
  if [[ "$USE_SERVER_TOKEN" == "1" ]]; then
    TOKEN="$(tr -d '\r\n' < /opt/steamuck/.github_token)"
  fi
fi
if [[ -z "$TOKEN" ]]; then
  ask_secret TOKEN "GitHub token (steamuck/steam-monitor için yazma yetkisi, repo)"
fi

c_info "Token kontrol ediliyor"
GITHUB_TOKEN="$TOKEN" "$PY" - <<'PY'
import json, os, sys, urllib.request
token = os.environ["GITHUB_TOKEN"]
slug = os.environ.get("STEAM_MONITOR_REPO_SLUG", "steamuck/steam-monitor")
req = urllib.request.Request(
    f"https://api.github.com/repos/{slug}",
    headers={
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "User-Agent": "steam-monitor",
    },
)
with urllib.request.urlopen(req, timeout=30) as resp:
    data = json.load(resp)
perms = data.get("permissions") or {}
if not perms.get("push"):
    sys.exit("token bu repoya push edemiyor")
PY
c_ok "Token push yetkili"

umask 077
printf '%s\n' "$TOKEN" > "$STEAM_MONITOR_ROOT/.github_token"
chmod 600 "$STEAM_MONITOR_ROOT/.github_token"

ask INTERVAL "Kontrol aralığı (systemd)" "$STEAM_MONITOR_INTERVAL"
STEAM_MONITOR_INTERVAL="$INTERVAL"

cat > "$STEAM_MONITOR_ROOT/.install.env" <<EOF
STEAM_MONITOR_ROOT=$(printf '%q' "$STEAM_MONITOR_ROOT")
STEAM_MONITOR_REPO=$(printf '%q' "$STEAM_MONITOR_REPO")
STEAM_MONITOR_BRANCH=$(printf '%q' "$STEAM_MONITOR_BRANCH")
STEAM_MONITOR_USER=$(printf '%q' "$STEAM_MONITOR_USER")
STEAM_MONITOR_INTERVAL=$(printf '%q' "$STEAM_MONITOR_INTERVAL")
STEAM_MONITOR_REPO_SLUG=$(printf '%q' "$STEAM_MONITOR_REPO_SLUG")
EOF
chmod 644 "$STEAM_MONITOR_ROOT/.install.env"

chown -R "$STEAM_MONITOR_USER:$STEAM_MONITOR_USER" "$STEAM_MONITOR_ROOT"
bash "${SCRIPT_DIR}/update.sh" --apply-only

ask_yn RUN_NOW "İlk tarama şimdi başlasın mı?" "Y"
chown -R "$STEAM_MONITOR_USER:$STEAM_MONITOR_USER" "$STEAM_MONITOR_ROOT"
if [[ "$RUN_NOW" == "1" ]]; then
  c_info "İlk tarama başlıyor (Steam paketleri inebilir, birkaç dakika sürebilir)"
  systemctl start steam-monitor.service
  c_ok "Tarama bitti. Günlük: journalctl -u steam-monitor -n 80 --no-pager"
fi

c_ok "Kurulum tamam"
echo "  Zamanlayıcı : systemctl status steam-monitor.timer"
echo "  Elle tarama : sudo systemctl start steam-monitor.service"
echo "  Güncelleme  : sudo steam-monitor-update"
echo "  Steamuck    : https://raw.githubusercontent.com/${STEAM_MONITOR_REPO_SLUG}/main/{channel}/{component}/{sha256}.toml"
