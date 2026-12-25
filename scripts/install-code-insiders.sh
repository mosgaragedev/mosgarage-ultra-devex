#!/usr/bin/env bash
# =============================================================================
#  VS Code Insiders — official CLI web server (serve-web)
# =============================================================================
#  Downloads the official VS Code Insiders CLI (checksum verified), installs it
#  per-user under ~/.local/share/vscode-insiders-cli and runs:
#
#      code-insiders serve-web --host 0.0.0.0 --port 8000 \
#        --connection-token-file ~/.local/state/vscode-insiders-web/token
#
#  Usage:
#      install-code-insiders.sh [command]
#
#  Commands:
#      start      Install if needed, then start the server (default)
#      stop       Stop the server
#      restart    Stop + start
#      status     Show state (exit 0 when running, 3 when not)
#      url        Print the tokened URL on stdout
#      install    Install/refresh the CLI only when missing
#      update     Force download of the latest Insiders build, then restart
#      uninstall  Stop and remove the CLI (tokens/state are kept)
#
#  Environment:
#      VSCODE_WEB_PORT            port to listen on            (default 8000)
#      VSCODE_WEB_HOST            bind address                 (default 0.0.0.0)
#      VSCODE_WEB_TOKEN           fixed token (else generated)
#      VSCODE_WEB_STATE_DIR       token/log/pid directory      (~/.local/state/vscode-insiders-web)
#      VSCODE_WEB_INSTALL_DIR     CLI install directory        (~/.local/share/vscode-insiders-cli)
#      VSCODE_WEB_DEFAULT_FOLDER  folder opened by the web UI  (repo root)
#      VSCODE_WEB_ALLOW_NO_TOKEN  1 = start without a token (only behind a proxy)
#      FORCE_REINSTALL            1 = re-download even if installed
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
WORKSPACE_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd -P)"

PORT="${VSCODE_WEB_PORT:-8000}"
HOST="${VSCODE_WEB_HOST:-0.0.0.0}"
STATE_DIR="${VSCODE_WEB_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/vscode-insiders-web}"
INSTALL_ROOT="${VSCODE_WEB_INSTALL_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/vscode-insiders-cli}"
DEFAULT_FOLDER="${VSCODE_WEB_DEFAULT_FOLDER:-$WORKSPACE_ROOT}"

BIN="${INSTALL_ROOT}/code-insiders"
TOKEN_FILE="${STATE_DIR}/token"
LOG_FILE="${STATE_DIR}/serve-web.log"
PID_FILE="${STATE_DIR}/serve-web.pid"
SERVER_DATA_DIR="${STATE_DIR}/server"

CLEANUP_DIRS=()
cleanup() {
  local dir
  for dir in ${CLEANUP_DIRS[@]+"${CLEANUP_DIRS[@]}"}; do
    [[ -n "$dir" ]] && rm -rf "$dir"
  done
}
trap cleanup EXIT

log() { printf '[vscode-web] %s\n' "$*" >&2; }
die() { printf '[vscode-web] ERROR: %s\n' "$*" >&2; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "required command '$1' is not installed"
}

require_tools() {
  need curl
  need tar
  need sha256sum
  need openssl
}

platform_id() {
  case "$(uname -m)" in
    x86_64 | amd64) printf 'cli-linux-x64' ;;
    aarch64 | arm64) printf 'cli-linux-arm64' ;;
    armv7l | armhf) printf 'cli-linux-armhf' ;;
    *) die "unsupported architecture: $(uname -m)" ;;
  esac
}

validate_config() {
  [[ "$PORT" =~ ^[0-9]+$ ]] || die "VSCODE_WEB_PORT must be numeric (got '$PORT')"
  ((PORT > 0 && PORT < 65536)) || die "VSCODE_WEB_PORT out of range: $PORT"
  [[ -n "$HOME" ]] || die "HOME is not set"
}

install_cli() {
  local force="${1:-0}"
  local platform tmp headers archive expected actual

  if [[ -x "$BIN" && "$force" != "1" && "${FORCE_REINSTALL:-0}" != "1" ]]; then
    log "VS Code Insiders CLI already installed: $("$BIN" --version 2>/dev/null | head -n1)"
    return 0
  fi

  require_tools
  platform="$(platform_id)"
  tmp="$(mktemp -d)"
  CLEANUP_DIRS+=("$tmp")
  headers="${tmp}/headers.txt"
  archive="${tmp}/cli.tar.gz"

  log "downloading VS Code Insiders CLI (${platform})…"
  curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 \
    -D "$headers" -o "$archive" \
    "https://update.code.visualstudio.com/latest/${platform}/insider" \
    || die "download failed (network/proxy?)"

  # The download endpoint publishes the artifact checksum in x-sha256.
  expected="$(grep -i '^x-sha256:' "$headers" | tail -n1 | tr -d '\r' | awk '{print $2}')"
  [[ -n "$expected" ]] || die "could not read x-sha256 checksum from download headers"
  expected="$(printf '%s' "$expected" | tr '[:upper:]' '[:lower:]')"
  actual="$(sha256sum "$archive" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]] \
    || die "checksum mismatch (expected $expected, got $actual) — refusing to install"
  log "checksum verified (sha256 ${expected:0:12}…)"

  mkdir -p "${tmp}/extract"
  tar -xzf "$archive" -C "${tmp}/extract" || die "failed to extract CLI archive"
  [[ -x "${tmp}/extract/code-insiders" ]] || die "archive did not contain a code-insiders binary"

  mkdir -p "$(dirname "$INSTALL_ROOT")"
  rm -rf "$INSTALL_ROOT"
  mv "${tmp}/extract" "$INSTALL_ROOT"
  chmod 0755 "$BIN"

  # Convenience symlink (does not touch /usr/local, so it works for non-root).
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$BIN" "$HOME/.local/bin/code-insiders"

  "$BIN" --version
  log "installed to $INSTALL_ROOT"
}

ensure_token() {
  local token
  mkdir -p "$STATE_DIR"
  chmod 0700 "$STATE_DIR"

  if [[ -n "${VSCODE_WEB_TOKEN:-}" ]]; then
    (umask 077 && printf '%s' "$VSCODE_WEB_TOKEN" >"$TOKEN_FILE")
  fi

  if [[ ! -s "$TOKEN_FILE" ]]; then
    need openssl
    token="$(openssl rand -hex 32)"
    (umask 077 && printf '%s' "$token" >"$TOKEN_FILE")
    log "generated a new connection token at $TOKEN_FILE"
  fi

  chmod 0600 "$TOKEN_FILE"
  TOKEN="$(cat "$TOKEN_FILE")"
}

server_pid() {
  [[ -s "$PID_FILE" ]] || return 1
  local pid
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  # Guard against PID reuse after a container restart.
  if [[ -r "/proc/$pid/cmdline" ]]; then
    tr '\0' ' ' <"/proc/$pid/cmdline" | grep -q 'serve-web' || return 1
  fi
  printf '%s' "$pid"
}

is_running() { server_pid >/dev/null 2>&1; }

port_in_use() {
  local code
  code="$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://127.0.0.1:${PORT}/" || true)"
  [[ -n "$code" && "$code" != "000" ]]
}

current_url() {
  if [[ "${VSCODE_WEB_ALLOW_NO_TOKEN:-0}" == "1" ]]; then
    printf 'http://localhost:%s/\n' "$PORT"
  else
    printf 'http://localhost:%s/?tkn=%s\n' "$PORT" "$TOKEN"
  fi
}

rotate_log() {
  [[ -f "$LOG_FILE" ]] || return 0
  local size
  size="$(wc -c <"$LOG_FILE" | tr -d ' ')"
  if ((size > 10485760)); then
    mv -f "$LOG_FILE" "${LOG_FILE}.1"
  fi
}

start_server() {
  local pid ready code deadline announced

  if is_running; then
    ensure_token
    log "already running (pid $(server_pid)) on ${HOST}:${PORT}"
    current_url
    return 0
  fi

  install_cli
  ensure_token

  port_in_use && die "port ${PORT} is already used by another process (set VSCODE_WEB_PORT)"

  mkdir -p "$SERVER_DATA_DIR"
  rotate_log
  rm -f "$PID_FILE"

  local args=(
    serve-web
    --host "$HOST"
    --port "$PORT"
    --accept-server-license-terms
    --disable-telemetry
    --server-data-dir "$SERVER_DATA_DIR"
    --default-folder "$DEFAULT_FOLDER"
  )
  if [[ "${VSCODE_WEB_ALLOW_NO_TOKEN:-0}" == "1" ]]; then
    log "WARNING: starting without a connection token (VSCODE_WEB_ALLOW_NO_TOKEN=1)"
    args+=(--without-connection-token)
  else
    args+=(--connection-token-file "$TOKEN_FILE")
  fi

  log "starting web server on ${HOST}:${PORT}…"
  if command -v setsid >/dev/null 2>&1; then
    setsid "$BIN" "${args[@]}" >>"$LOG_FILE" 2>&1 </dev/null &
  else
    nohup "$BIN" "${args[@]}" >>"$LOG_FILE" 2>&1 </dev/null &
  fi
  pid=$!
  printf '%s' "$pid" >"$PID_FILE"

  # The first request triggers a download of the web client runtime (~350 MB
  # extracted) into ~/.vscode-insiders. Wait for it so the first browser load
  # is instant; 202 means "still downloading" and 000 means "not listening yet".
  ready=0
  announced=0
  deadline=$((SECONDS + ${VSCODE_WEB_STARTUP_TIMEOUT:-180}))
  while ((SECONDS < deadline)); do
    if ! kill -0 "$pid" 2>/dev/null; then
      log "server exited during startup; last log lines:"
      tail -n 25 "$LOG_FILE" >&2 || true
      rm -f "$PID_FILE"
      die "failed to start VS Code Insiders web server"
    fi
    code="$(curl -s -o /dev/null -m 2 -w '%{http_code}' "http://127.0.0.1:${PORT}/" || true)"
    if [[ -z "$code" || "$code" == "000" ]]; then
      sleep 0.5
      continue
    fi
    if [[ "$code" == "202" ]]; then
      if ((announced == 0)); then
        log "first run: downloading the VS Code web client runtime (this takes a minute)…"
        announced=1
      fi
      sleep 2
      continue
    fi
    ready=1
    break
  done

  if [[ "$ready" != "1" ]]; then
    if [[ -n "${code:-}" && "$code" != "000" ]]; then
      log "WARNING: runtime download is still in progress (HTTP ${code}); the browser will finish it on first load"
    else
      log "server did not answer within ${VSCODE_WEB_STARTUP_TIMEOUT:-180}s; last log lines:"
      tail -n 25 "$LOG_FILE" >&2 || true
      die "VS Code Insiders web server is not responding on port ${PORT}"
    fi
  fi

  log "ready (pid ${pid}); log: $LOG_FILE"
  current_url
}

stop_server() {
  local pid
  if ! pid="$(server_pid)"; then
    rm -f "$PID_FILE"
    log "not running"
    return 0
  fi

  log "stopping pid ${pid}…"
  # Negative PID targets the whole process group created by setsid.
  kill -TERM -- "-${pid}" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
  for _ in $(seq 1 40); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.25
  done
  if kill -0 "$pid" 2>/dev/null; then
    log "graceful stop timed out, sending SIGKILL"
    kill -KILL -- "-${pid}" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
  fi
  rm -f "$PID_FILE"
  log "stopped"
}

show_status() {
  ensure_token
  if is_running; then
    printf 'running: yes\npid: %s\nurl: %s\nport: %s\nhost: %s\ninstall: %s\nlog: %s\n' \
      "$(server_pid)" "$(current_url)" "$PORT" "$HOST" "$INSTALL_ROOT" "$LOG_FILE"
    return 0
  fi
  printf 'running: no\nport: %s\nhost: %s\ninstall: %s\nlog: %s\n' \
    "$PORT" "$HOST" "$INSTALL_ROOT" "$LOG_FILE"
  return 3
}

print_url() {
  ensure_token
  current_url
  if ! is_running; then
    log "note: the server is not running yet; use '$0 start'"
  fi
}

usage() {
  sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

main() {
  validate_config

  case "${1:-start}" in
    start | --start) start_server ;;
    stop | --stop) stop_server ;;
    restart | --restart)
      stop_server
      start_server
      ;;
    status | --status) show_status ;;
    url | --url) print_url ;;
    install | --install) install_cli && log "installation complete" ;;
    update | --update)
      stop_server
      FORCE_REINSTALL=1 install_cli 1
      start_server
      ;;
    uninstall | --uninstall)
      stop_server
      rm -rf "$INSTALL_ROOT"
      rm -f "$HOME/.local/bin/code-insiders"
      log "removed $INSTALL_ROOT (state/token kept in $STATE_DIR)"
      ;;
    help | -h | --help) usage ;;
    *) die "unknown command '$1' (try --help)" ;;
  esac
}

main "$@"
