#!/usr/bin/env bash
# =============================================================================
#  code-server container entrypoint (used by Dockerfile.code-server)
# =============================================================================
set -Eeuo pipefail

# Ensure SSH host keys exist
if [[ ! -f /etc/ssh/ssh_host_ed25519_key ]]; then
  ssh-keygen -A
fi

# Ensure /workspace is owned by coder
if [[ -d /workspace ]]; then
  chown -R coder:coder /workspace 2>/dev/null || true
fi

# Optional SSH public key injection via env var
if [[ -n "${SSH_PUBLIC_KEY:-}" ]]; then
  mkdir -p /home/coder/.ssh
  chmod 0700 /home/coder/.ssh
  if ! grep -qxF "$SSH_PUBLIC_KEY" /home/coder/.ssh/authorized_keys 2>/dev/null; then
    printf '%s\n' "$SSH_PUBLIC_KEY" >> /home/coder/.ssh/authorized_keys
  fi
  chmod 0600 /home/coder/.ssh/authorized_keys
  chown -R coder:coder /home/coder/.ssh
fi

# Generate a launcher wrapper for supervisord so code-server picks up env vars
cat > /usr/local/bin/code-server-launch.sh <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
ARGS=(
  --bind-addr "0.0.0.0:${CODE_SERVER_PORT:-8080}"
  --user-data-dir /home/coder/.local/share/code-server
)
if [[ "${CODE_SERVER_AUTH:-password}" == "none" ]]; then
  ARGS+=(--auth none)
fi
exec code-server "${ARGS[@]}" "${CODE_SERVER_WORKSPACE:-/workspace}"
EOF
chmod 0755 /usr/local/bin/code-server-launch.sh

exec "$@"
