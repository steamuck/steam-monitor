#!/usr/bin/env bash
# Shared helpers for install / update / bootstrap.
set -euo pipefail

STEAM_MONITOR_ROOT="${STEAM_MONITOR_ROOT:-/opt/steam-monitor}"
STEAM_MONITOR_REPO="${STEAM_MONITOR_REPO:-https://github.com/steamuck/steam-monitor.git}"
STEAM_MONITOR_BRANCH="${STEAM_MONITOR_BRANCH:-main}"
STEAM_MONITOR_USER="${STEAM_MONITOR_USER:-steam-monitor}"
STEAM_MONITOR_INTERVAL="${STEAM_MONITOR_INTERVAL:-15min}"
STEAM_MONITOR_REPO_SLUG="${STEAM_MONITOR_REPO_SLUG:-steamuck/steam-monitor}"

c_info() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
c_ok()   { printf '\033[1;32mOK\033[0m  %s\n' "$*"; }
c_warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*"; }
c_err()  { printf '\033[1;31mERR\033[0m %s\n' "$*" >&2; }

need_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    c_err "Bu script root olarak çalışmalı (sudo)."
    exit 1
  fi
}

# resolve_patterns.py needs capstone (DepotLicenseGate call-graph rule).
# Without it that rule silently finds 0 candidates and the publish blocks.
ensure_capstone() {
  local py="$1"
  "$py" -c 'import capstone' 2>/dev/null && return 0
  c_info "capstone kuruluyor ($py)"
  apt-get update -y >/dev/null 2>&1 || true
  apt-get install -y python3-capstone >/dev/null 2>&1 || true
  "$py" -c 'import capstone' 2>/dev/null && return 0
  apt-get install -y python3-pip >/dev/null 2>&1 || true
  "$py" -m pip install --break-system-packages capstone \
    || "$py" -m pip install capstone || true
  if ! "$py" -c 'import capstone' 2>/dev/null; then
    c_err "capstone kurulamadı. Elle: sudo $py -m pip install --break-system-packages capstone"
    return 1
  fi
  c_ok "capstone hazır"
}

_ask_tty() {
  local silent=0
  if [[ "${1:-}" == "-s" ]]; then
    silent=1
    shift
  fi
  local prompt="$1"
  if [[ ! -r /dev/tty ]]; then
    c_err "Etkileşimli kurulum için TTY yok. Şunu çalıştır:"
    c_err "  curl -fsSL https://raw.githubusercontent.com/steamuck/steam-monitor/main/scripts/bootstrap.sh -o /tmp/steam-monitor-bootstrap.sh"
    c_err "  sudo -E bash /tmp/steam-monitor-bootstrap.sh"
    exit 1
  fi
  if [[ "$silent" == "1" ]]; then
    read -r -s -p "$prompt" REPLY </dev/tty || true
    echo >/dev/tty
  else
    read -r -p "$prompt" REPLY </dev/tty || true
  fi
}

noninteractive() {
  [[ "${STEAM_MONITOR_NONINTERACTIVE:-}" == "1" || "${1:-}" == "--noninteractive" ]]
}

ask() {
  local __var="$1" __prompt="$2" __default="${3:-}" __input=""
  if noninteractive; then
    printf -v "$__var" '%s' "$__default"
    return
  fi
  if [[ -n "$__default" ]]; then
    _ask_tty "$__prompt [$__default]: "
    __input="${REPLY:-$__default}"
  else
    while [[ -z "${__input}" ]]; do
      _ask_tty "$__prompt: "
      __input="${REPLY:-}"
    done
  fi
  printf -v "$__var" '%s' "$__input"
}

ask_yn() {
  local __var="$1" __prompt="$2" __default="${3:-Y}" __input=""
  if noninteractive; then
    case "$__default" in
      Y|y|yes|1) printf -v "$__var" '%s' 1 ;;
      *) printf -v "$__var" '%s' 0 ;;
    esac
    return
  fi
  _ask_tty "$__prompt [$__default]: "
  __input="${REPLY:-$__default}"
  case "$__input" in
    Y|y|yes|E|e|evet|1) printf -v "$__var" '%s' 1 ;;
    *) printf -v "$__var" '%s' 0 ;;
  esac
}

ask_secret() {
  local __var="$1" __prompt="$2" __input=""
  if noninteractive; then
    printf -v "$__var" '%s' "${GITHUB_TOKEN:-}"
    return
  fi
  while [[ -z "${__input}" ]]; do
    _ask_tty -s "$__prompt: "
    __input="${REPLY:-}"
  done
  printf -v "$__var" '%s' "$__input"
}
