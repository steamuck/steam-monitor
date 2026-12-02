#!/usr/bin/env bash
# One-command install on a fresh Ubuntu/Debian server.
#
#   curl -fsSL https://raw.githubusercontent.com/steamuck/steam-monitor/main/scripts/bootstrap.sh \
#     | sudo -E bash
#
# Token'ı önceden vermek için:
#   export GITHUB_TOKEN=ghp_xxxxxxxx
#   sudo -E bash /tmp/steam-monitor-bootstrap.sh
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "sudo ile çalıştırın (curl ... | sudo -E bash)" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y git curl ca-certificates

TMP_DIR="$(mktemp -d /tmp/steam-monitor-bootstrap.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

BRANCH="${STEAM_MONITOR_BRANCH:-main}"
echo "==> Klonlanıyor ($BRANCH)..."
git clone --depth 1 --branch "$BRANCH" \
  "${STEAM_MONITOR_REPO:-https://github.com/steamuck/steam-monitor.git}" \
  "$TMP_DIR/src"

chmod +x "$TMP_DIR/src/scripts/"*.sh
# install.sh /opt kopyasına exec eder. Bu süreç o bitene kadar bekler, trap tmp'yi siler.
"$TMP_DIR/src/scripts/install.sh"
