#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -f "$here/.env" ]; then
  set -a
  . "$here/.env"
  set +a
fi

if [ $# -ne 1 ]; then
  echo "usage: $0 <root-dir>   e.g. platform, clouds/hetzner, clouds/azure" >&2
  exit 1
fi

root="$here/$1"
if [ ! -d "$root" ]; then
  echo "no such root: $root" >&2
  exit 1
fi

: "${TF_STATE_BUCKET:?set TF_STATE_BUCKET in iac/opentofu/.env}"
: "${TF_STATE_ENDPOINT:?set TF_STATE_ENDPOINT in iac/opentofu/.env}"
: "${AWS_ACCESS_KEY_ID:?set AWS_ACCESS_KEY_ID in iac/opentofu/.env}"
: "${AWS_SECRET_ACCESS_KEY:?set AWS_SECRET_ACCESS_KEY in iac/opentofu/.env}"

export AWS_REQUEST_CHECKSUM_CALCULATION=when_required
export AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

endpoint="${TF_STATE_ENDPOINT#https://}"
region="$(printf '%s' "$endpoint" | sed -n 's/^s3\.\([a-z0-9-]*\)\.backblazeb2\.com$/\1/p')"
if [ -z "$region" ]; then
  echo "TF_STATE_ENDPOINT must look like s3.<region>.backblazeb2.com" >&2
  exit 1
fi

cat > "$root/.backend.s3.tfbackend" <<EOF
bucket    = "$TF_STATE_BUCKET"
region    = "$region"
endpoints = { s3 = "https://$endpoint" }
EOF

cd "$root"
tofu init -reconfigure -backend-config=.backend.s3.tfbackend
