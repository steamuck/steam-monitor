#!/usr/bin/env bash
# Fast-forward the checkout, refresh systemd units, keep token and bins/.
#   sudo steam-monitor-update
#   sudo ./scripts/update.sh --noninteractive
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

APPLY_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --noninteractive) export STEAM_MONITOR_NONINTERACTIVE=1 ;;
    --apply-only) APPLY_ONLY=1 ;;
  esac
done

need_root

if [[ -f "$STEAM_MONITOR_ROOT/.install.env" ]]; then
  # shellcheck source=/dev/null
  source "$STEAM_MONITOR_ROOT/.install.env"
fi

# Older installs never got capstone; the hourly self-update heals them.
PY="python3"
if [[ -s "$STEAM_MONITOR_ROOT/.python" ]]; then
  PY="$(tr -d '\r\n' < "$STEAM_MONITOR_ROOT/.python")"
fi
ensure_capstone "$PY" || c_warn "capstone yok: DepotLicenseGate çözülemez, yayın bloklanır"

apply_units() {
  local unit
  install -d /etc/systemd/system /usr/local/bin
  for unit in steam-monitor.service steam-monitor.timer steam-monitor-self-update.service steam-monitor-self-update.timer; do
    sed -e "s#/opt/steam-monitor#${STEAM_MONITOR_ROOT}#g" \
        -e "s#^User=steam-monitor#User=${STEAM_MONITOR_USER}#" \
        -e "s#^Group=steam-monitor#Group=${STEAM_MONITOR_USER}#" \
        -e "s#^OnUnitActiveSec=15min#OnUnitActiveSec=${STEAM_MONITOR_INTERVAL}#" \
        "$STEAM_MONITOR_ROOT/deploy/$unit" > "/etc/systemd/system/$unit"
  done
  cat > /usr/local/bin/steam-monitor-update <<EOF
#!/bin/bash
exec ${STEAM_MONITOR_ROOT}/scripts/update.sh "\$@"
EOF
  chmod 755 /usr/local/bin/steam-monitor-update
  chmod 755 "$STEAM_MONITOR_ROOT/scripts/"*.sh "$STEAM_MONITOR_ROOT/scripts/git-credential.sh" || true
  systemctl daemon-reload
  systemctl enable steam-monitor.timer steam-monitor-self-update.timer
  systemctl restart steam-monitor.timer steam-monitor-self-update.timer
}

if [[ "$APPLY_ONLY" == "1" ]]; then
  apply_units
  c_ok "systemd birimleri yazıldı (${STEAM_MONITOR_INTERVAL})"
  exit 0
fi

c_info "Kod güncelleniyor ($STEAM_MONITOR_BRANCH)"
exec 9>"$STEAM_MONITOR_ROOT/.pipeline.lock"
flock 9

if [[ -d "$STEAM_MONITOR_ROOT/.git" ]]; then
  # Same reason as run-pipeline.sh: the service user must not open /etc/gitconfig.
  service_git_env=(
    env
    "HOME=$STEAM_MONITOR_ROOT"
    "STEAM_MONITOR_TOKEN_FILE=$STEAM_MONITOR_ROOT/.github_token"
    GIT_TERMINAL_PROMPT=0
    GIT_CONFIG_NOSYSTEM=1
    GIT_CONFIG_GLOBAL=/dev/null
  )
  runuser -u "$STEAM_MONITOR_USER" -- \
    "${service_git_env[@]}" \
    git -C "$STEAM_MONITOR_ROOT" \
      -c safe.directory="$STEAM_MONITOR_ROOT" \
      -c "credential.helper=!$STEAM_MONITOR_ROOT/scripts/git-credential.sh" \
      fetch origin "$STEAM_MONITOR_BRANCH"
  runuser -u "$STEAM_MONITOR_USER" -- \
    "${service_git_env[@]}" \
    git -C "$STEAM_MONITOR_ROOT" \
      -c safe.directory="$STEAM_MONITOR_ROOT" \
      merge --ff-only "origin/$STEAM_MONITOR_BRANCH"
else
  c_err "Checkout yok: $STEAM_MONITOR_ROOT. Önce install.sh çalıştır."
  exit 1
fi

# Re-read in case the update changed the interval default only when unset.
if [[ -f "$STEAM_MONITOR_ROOT/.install.env" ]]; then
  # shellcheck source=/dev/null
  source "$STEAM_MONITOR_ROOT/.install.env"
fi

apply_units
chown -R "$STEAM_MONITOR_USER:$STEAM_MONITOR_USER" "$STEAM_MONITOR_ROOT"
c_ok "Güncel. Sonraki tarama zamanlayıcıda. Hemen taramak için: sudo systemctl start steam-monitor.service"
