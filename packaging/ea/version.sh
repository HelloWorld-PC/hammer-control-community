#!/bin/sh
bin="${HAMMER_CONTROL_BIN:-/usr/local/bin/hammer-control-enterprise}"
[ -x "$bin" ] || bin="/usr/local/bin/hammer-control-community"
json=$("$bin" status --json 2>/dev/null) || json=""
value=""
if [ -n "$json" ]; then
  value=$(printf '%s' "$json" | /usr/bin/plutil -extract engine_version raw -o - - 2>/dev/null) || value=""
fi
[ -n "$value" ] && echo "$value" || echo "unknown"
