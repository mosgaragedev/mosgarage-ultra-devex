#!/usr/bin/env bash
# =============================================================================
#  Mosgarage Ultra DevEx — Environment Health & Diagnostics ("devex-doctor")
# =============================================================================
set -Euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

pass() { printf "${GREEN}[OK]${NC}   %s\n" "$*"; }
warn() { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }
fail() { printf "${RED}[FAIL]${NC} %s\n" "$*"; }
head_sec() { printf "\n${CYAN}== %s ==${NC}\n" "$*"; }

check_cmd() {
  local name="$1"
  shift
  if command -v "$name" >/dev/null 2>&1; then
    local ver
    ver="$("$name" "$@" 2>/dev/null | head -n1 || echo "installed")"
    pass "$name: $ver"
  else
    warn "$name: not found"
  fi
}

head_sec "Core Runtimes & Toolchains"
check_cmd node --version
check_cmd pnpm --version
check_cmd dotnet --version
check_cmd rustc --version
check_cmd cargo --version
check_cmd python3 --version
check_cmd uv --version

head_sec "Cloud & DevOps CLIs"
check_cmd gh --version
check_cmd az version --output tsv 2>/dev/null || check_cmd az --version
check_cmd aws --version
check_cmd docker --version
check_cmd docker compose version
check_cmd lazygit --version
check_cmd yq --version
check_cmd jq --version

head_sec "Modern Shell & Search Tools"
check_cmd zsh --version
check_cmd bat --version
check_cmd fd --version
check_cmd rg --version
check_cmd delta --version
check_cmd zoxide --version
check_cmd fzf --version
check_cmd psql --version
check_cmd valkey-cli --version

head_sec "Backing Services & Daemons"
if [[ -n "${DATABASE_URL:-}" ]] && command -v psql >/dev/null 2>&1; then
  if psql "${DATABASE_URL%%\?*}" -c "SELECT extname FROM pg_extension WHERE extname='vector';" -tA 2>/dev/null | grep -q vector; then
    pass "PostgreSQL 18 + pgvector extension ready"
  elif pg_isready -h "${PGHOST:-postgres}" -p "${PGPORT:-5432}" >/dev/null 2>&1; then
    warn "PostgreSQL reachable, but pgvector check failed (check credentials/DB)"
  else
    fail "PostgreSQL not reachable at ${PGHOST:-postgres}:${PGPORT:-5432}"
  fi
else
  warn "DATABASE_URL or psql not set; skipping PostgreSQL check"
fi

if command -v valkey-cli >/dev/null 2>&1; then
  if valkey-cli -h valkey -p 6379 ping 2>/dev/null | grep -q PONG; then
    pass "Valkey 9 responding to PING"
  else
    fail "Valkey 9 not reachable at valkey:6379"
  fi
fi

if curl -sf -m 2 http://adminer:8080 >/dev/null 2>&1 || curl -sf -m 2 http://127.0.0.1:8080 >/dev/null 2>&1; then
  pass "Adminer web UI reachable"
else
  warn "Adminer web UI not reachable on port 8080"
fi

if docker info >/dev/null 2>&1; then
  pass "Docker daemon (DinD/socket) accessible"
else
  warn "Docker daemon not accessible"
fi

if command -v vscode-web >/dev/null 2>&1; then
  if vscode-web status >/dev/null 2>&1; then
    pass "VS Code Insiders Web IDE running ($(vscode-web url 2>/dev/null | head -n1))"
  else
    warn "VS Code Insiders Web IDE stopped (run: vscode-web start)"
  fi
else
  warn "vscode-web wrapper not in PATH"
fi

head_sec "Git & SSH"
if git config --global user.email >/dev/null 2>&1; then
  pass "Git identity: $(git config --global user.name) <$(git config --global user.email)>"
else
  warn "Git user.email not configured"
fi
if [[ "$(git config --global commit.gpgsign || true)" == "true" ]]; then
  pass "Git commit signing enabled ($(git config --global gpg.format || echo gpg))"
else
  warn "Git commit signing not enabled"
fi

head_sec "Kernel & File Limits"
pass "ulimit -n (nofile): $(ulimit -n)"
if [[ -r /proc/sys/fs/inotify/max_user_watches ]]; then
  watches="$(cat /proc/sys/fs/inotify/max_user_watches)"
  if ((watches >= 524288)); then
    pass "fs.inotify.max_user_watches: $watches"
  else
    warn "fs.inotify.max_user_watches is low ($watches); raise on Linux host to 1048576"
  fi
fi
printf '\n'
