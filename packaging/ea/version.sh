#!/bin/sh
json=$(/usr/local/bin/hammer-control-enterprise status --json 2>/dev/null) || json=""
value=""
if [ -n "$json" ]; then
  value=$(printf '%s' "$json" | /usr/bin/plutil -extract engine_version raw -o - - 2>/dev/null) || value=""
fi
[ -n "$value" ] && echo "$value" || echo "unknown"
