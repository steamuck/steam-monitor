#!/bin/sh
# git credential helper. Reads the token file; never stores it in the remote URL.
cmd="${1:-get}"
if [ "$cmd" != "get" ]; then
  cat >/dev/null
  exit 0
fi
while IFS= read -r line; do
  [ -z "$line" ] && break
done
token_file="${STEAM_MONITOR_TOKEN_FILE:-/opt/steam-monitor/.github_token}"
token=$(tr -d '\r\n' < "$token_file")
printf 'username=x-access-token\npassword=%s\n' "$token"
