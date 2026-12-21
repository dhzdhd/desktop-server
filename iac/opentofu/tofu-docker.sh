#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
image="${TOFU_IMAGE:-local/opentofu-runner:1.13.12}"

if [ $# -lt 2 ]; then
  echo "usage: $0 <dir> <command...>   e.g. $0 platform tofu plan, $0 . ./tofu-init.sh platform" >&2
  exit 1
fi

dir="$1"
shift

if [ ! -d "$here/$dir" ]; then
  echo "no such directory: $here/$dir" >&2
  exit 1
fi

if ! docker image inspect "$image" >/dev/null 2>&1; then
  docker build -t "$image" "$here"
fi

mkdir -p "$HOME/.ssh" "$HOME/.cache/opentofu-docker/ansible"

exec docker run --rm -i \
  --security-opt label=disable \
  -u "$(id -u):$(id -g)" \
  --group-add "$(stat -c %g /var/run/docker.sock)" \
  -e HOME="$HOME" \
  -e REPO="$repo" \
  -e ANSIBLE_HOME=/ansible \
  -e ANSIBLE_ROLES_PATH=/ansible/roles \
  -e ANSIBLE_COLLECTIONS_PATH=/ansible/collections \
  -e ANSIBLE_LOCAL_TEMP=/tmp/ansible/tmp \
  -e ANSIBLE_REMOTE_TMP=/tmp/ansible/tmp \
  -e ANSIBLE_SSH_CONTROL_PATH_DIR=/tmp/ansible/cp \
  -v "$repo:$repo" \
  -v "$HOME/.ssh:$HOME/.ssh" \
  -v "$HOME/.cache/opentofu-docker/ansible:/ansible" \
  -v /etc/passwd:/etc/passwd:ro \
  -v /etc/group:/etc/group:ro \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -w "$here/$dir" \
  "$image" \
  bash -c 'set -a; . "$REPO/iac/opentofu/.env"; set +a; export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required; exec "$@"' tofu-docker "$@"
