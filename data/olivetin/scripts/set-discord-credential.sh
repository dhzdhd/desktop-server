#!/usr/bin/env bash
set -euo pipefail

# OliveTin cron may not pass container env; load from process env if missing
if [ -z "${DISCORD_BOT_TOKEN:-}" ] && [ -f /proc/1/environ ]; then
  while IFS= read -r -d '' line; do export "$line"; done < /proc/1/environ || true
fi

GRAFANA="${GRAFANA_URL:-http://grafana:3000}"
USER="${GF_SECURITY_ADMIN_USER:-admin}"
PASS="${GF_SECURITY_ADMIN_PASSWORD:-admin}"
TOKEN="${DISCORD_BOT_TOKEN:-}"
CHANNEL="${DISCORD_CHANNEL_ID:-}"
RECEIVER="YWRtaW4tYWxlcnRz"
URL_API="$GRAFANA/apis/notifications.alerting.grafana.app/v1beta1/namespaces/default/receivers/$RECEIVER"

if [ -z "$TOKEN" ] || [ -z "$CHANNEL" ]; then
  echo "DISCORD_BOT_TOKEN or DISCORD_CHANNEL_ID missing; skipping"
  exit 0
fi

# Wait for Grafana
for i in $(seq 1 60); do
  if curl -sf -u "$USER:$PASS" "$GRAFANA/api/health" >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

# GET current receiver (keeps resourceVersion)
curl -sf -u "$USER:$PASS" "$URL_API" > /tmp/receiver.json

# Inject/update credentials and channel URL using sed (no python/jq in image)
sed -i \
  -e "s|\"url\": \"https://discord.com/api/v10/channels/[^\"]*/messages\"|\"url\": \"https://discord.com/api/v10/channels/${CHANNEL}/messages\"|g" \
  -e "s|\"authorization_credentials\": \"[^\"]*\"|\"authorization_credentials\": \"${TOKEN}\"|g" \
  -e "s|\"secureFields\": {\"authorization_credentials\": true}|\"secureFields\": {}|g" \
  /tmp/receiver.json

# If authorization_credentials wasn't present, inject it
if ! grep -q '"authorization_credentials"' /tmp/receiver.json; then
  sed -i "s|\"authorization_scheme\": \"Bot\"|\"authorization_scheme\": \"Bot\", \"authorization_credentials\": \"${TOKEN}\"|g" /tmp/receiver.json
fi

curl -sf -u "$USER:$PASS" -X PUT \
  -H "Content-Type: application/json" \
  -d @/tmp/receiver.json \
  "$URL_API" >/dev/null

rm -f /tmp/receiver.json
echo "discord credential applied"
