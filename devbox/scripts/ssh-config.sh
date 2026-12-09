#!/usr/bin/env bash
# Emit an ~/.ssh/config block for the devbox VM.
#
# The SSH port is fixed in lima.yaml (ssh.localPort: 60022) so this block
# remains valid across destroy + create cycles. Rex connects with it
# (ssh://devbox), and so do `ssh devbox` and scripts.
set -euo pipefail

INSTANCE="devbox"

if ! limactl list --quiet 2>/dev/null | grep -qx "$INSTANCE"; then
  echo "# NOTE: instance '$INSTANCE' is not running - skipping"
  exit 0
fi

PORT=$(limactl list "$INSTANCE" --format '{{.SSHLocalPort}}' 2>/dev/null)

if [ -z "$PORT" ] || [ "$PORT" = "0" ]; then
  echo "# NOTE: could not read SSH port for '$INSTANCE' - is it running?" >&2
  exit 1
fi

cat << EOF
# ---8<--- add to ~/.ssh/config ---8<---
Host devbox
    HostName 127.0.0.1
    Port ${PORT}
    User devbox
    IdentityFile ${HOME}/.lima/_config/user
    IdentitiesOnly yes
    # Local VM: host keys are regenerated whenever the instance is rebuilt.
    NoHostAuthenticationForLocalhost yes
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
    # Keep long-lived connections alive.
    ServerAliveInterval 30
    ServerAliveCountMax 6
# ---8<--- end ---8<---
EOF
