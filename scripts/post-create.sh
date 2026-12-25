#!/usr/bin/env bash
# =============================================================================
#  Post-create bootstrap (runs once per container creation, as remoteUser)
# =============================================================================
#  - zsh: powerlevel10k, autosuggestions, syntax-highlighting, zoxide, direnv
#  - git: shared aliases, delta pager, SSH commit signing, safe.directory
#  - convenience: "vscode-web" command, identity hint, environment summary
#
#  Safe to re-run: every step is idempotent.
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
WORKSPACE_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd -P)"
ZSH_PLUGIN_DIR="/usr/local/share/zsh/plugins"

log() { printf '[post-create] %s\n' "$*"; }
warn() { printf '[post-create] WARNING: %s\n' "$*" >&2; }

if [[ "$(id -u)" -eq 0 ]]; then
  warn "running as root; run this script as the devcontainer user (vscode)."
fi

mkdir -p "$HOME/.local/bin" "$HOME/.local/state" "$HOME/.config/git" "$HOME/.ssh"
chmod 0700 "$HOME/.ssh"

# -----------------------------------------------------------------------------
# zsh
# -----------------------------------------------------------------------------
if [[ -f "$HOME/.zshrc" ]]; then
  if ! grep -q '>>> devcontainer-zsh >>>' "$HOME/.zshrc"; then
    log "adding managed zsh configuration to ~/.zshrc"
    cat >>"$HOME/.zshrc" <<'ZSH_BLOCK'

# >>> devcontainer-zsh >>>
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.dotnet/tools:$PATH"
export PNPM_HOME="${PNPM_HOME:-$HOME/.local/share/pnpm}"
export PATH="$PNPM_HOME:$PATH"
export EDITOR="nano"
export VISUAL="$EDITOR"
export DOCKER_BUILDKIT=1
export COMPOSE_DOCKER_CLI_BUILD=1

# powerlevel10k, installed system-wide by the image
POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true
if [[ -r /usr/local/share/zsh/plugins/powerlevel10k/powerlevel10k.zsh-theme ]]; then
  source /usr/local/share/zsh/plugins/powerlevel10k/powerlevel10k.zsh-theme
  [[ -r "$HOME/.p10k.zsh" ]] && source "$HOME/.p10k.zsh"
fi

# shell QoL
[[ -r /usr/share/doc/fzf/examples/key-bindings.zsh ]] && source /usr/share/doc/fzf/examples/key-bindings.zsh
[[ -r /usr/share/doc/fzf/examples/completion.zsh ]] && source /usr/share/doc/fzf/examples/completion.zsh
command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh)"
command -v direnv >/dev/null 2>&1 && eval "$(direnv hook zsh)"

alias ls='eza --group-directories-first'
alias ll='eza -lah --git --group-directories-first'
alias la='eza -a --group-directories-first'
alias lt='eza --tree --level=2'
alias cat='bat --paging=never'
alias lg='lazygit'
alias gs='git status -sb'
alias gd='git diff'
alias gds='git diff --staged'
alias gl='git log --oneline --graph --decorate -20'
alias gco='git checkout'
alias gb='git branch'
alias gp='git pull --rebase --autostash'
alias gP='git push'
alias dps='docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"'
alias dcp='docker compose'
# DATABASE_URL carries "?schema=public" for Prisma, which libpq rejects, so the
# query string is stripped before handing the URL to psql.
alias psql-dev='psql "${DATABASE_URL%%\?*}"'
alias vw='vscode-web'

HISTSIZE=100000
SAVEHIST=100000
setopt HIST_IGNORE_ALL_DUPS HIST_REDUCE_BLANKS SHARE_HISTORY INC_APPEND_HISTORY

# zsh-autosuggestions, then syntax highlighting last
[[ -r /usr/local/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh ]] \
  && source /usr/local/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
[[ -r /usr/local/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] \
  && source /usr/local/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
# <<< devcontainer-zsh <<<
ZSH_BLOCK
  else
    log "zsh configuration already present"
  fi
  if command -v zsh >/dev/null 2>&1; then
    zsh -n "$HOME/.zshrc" || warn "$HOME/.zshrc has a syntax error (check the managed block)"
  fi
else
  warn "$HOME/.zshrc not found; skipping zsh setup"
fi

# powerlevel10k lean config (avoids the interactive wizard on first prompt)
if [[ ! -f "$HOME/.p10k.zsh" && -r "$ZSH_PLUGIN_DIR/powerlevel10k/config/p10k-lean.zsh" ]]; then
  cp "$ZSH_PLUGIN_DIR/powerlevel10k/config/p10k-lean.zsh" "$HOME/.p10k.zsh"
  log "installed powerlevel10k lean configuration"
fi

# -----------------------------------------------------------------------------
# git: shared config, identities, commit signing
# -----------------------------------------------------------------------------
GITCONFIG_INCLUDE="${WORKSPACE_ROOT}/.devcontainer/git/gitconfig"
if [[ -r "$GITCONFIG_INCLUDE" ]]; then
  if git config --global --get-all include.path 2>/dev/null | grep -qxF "$GITCONFIG_INCLUDE"; then
    log "git config include already registered"
  else
    git config --global --add include.path "$GITCONFIG_INCLUDE"
    log "registered $GITCONFIG_INCLUDE in ~/.gitconfig"
  fi
fi

if ! git config --global --get-all safe.directory 2>/dev/null | grep -qxF "$WORKSPACE_ROOT"; then
  git config --global --add safe.directory "$WORKSPACE_ROOT"
fi

# Best-effort identity from an authenticated GitHub CLI session.
if [[ -z "$(git config --global user.email || true)" ]] \
  && command -v gh >/dev/null 2>&1 \
  && gh auth status >/dev/null 2>&1; then
  GH_LOGIN="$(gh api user --jq .login 2>/dev/null || true)"
  GH_NAME="$(gh api user --jq '.name // .login' 2>/dev/null || true)"
  if [[ -n "$GH_LOGIN" ]]; then
    git config --global user.name "${GH_NAME:-$GH_LOGIN}"
    git config --global user.email "${GH_LOGIN}@users.noreply.github.com"
    log "configured git identity from gh: ${GH_NAME:-$GH_LOGIN} <${GH_LOGIN}@users.noreply.github.com>"
  fi
fi

SIGNING_KEY="${GIT_SIGNING_SSH_KEY:-}"
if [[ -n "$SIGNING_KEY" && "$SIGNING_KEY" == *.pub ]]; then
  SIGNING_KEY="${SIGNING_KEY%.pub}"
fi
if [[ -z "$SIGNING_KEY" ]]; then
  for candidate in "$HOME/.ssh/id_ed25519" "$HOME/.ssh/id_rsa"; do
    if [[ -f "$candidate" ]]; then
      SIGNING_KEY="$candidate"
      break
    fi
  done
fi
if [[ -z "$SIGNING_KEY" ]]; then
  if command -v ssh-keygen >/dev/null 2>&1; then
    ssh-keygen -t ed25519 -N '' -C "devcontainer@$(hostname)" -f "$HOME/.ssh/id_ed25519" >/dev/null
    SIGNING_KEY="$HOME/.ssh/id_ed25519"
    log "generated a commit-signing key at ${SIGNING_KEY} (add ${SIGNING_KEY}.pub to GitHub for 'Verified' commits)"
  else
    warn "ssh-keygen is not available; commit signing is disabled"
  fi
fi

if [[ -n "$SIGNING_KEY" && -f "${SIGNING_KEY}.pub" ]]; then
  git config --global gpg.format ssh
  git config --global user.signingkey "${SIGNING_KEY}.pub"
  git config --global commit.gpgsign true
  git config --global tag.gpgsign true
  printf '* %s\n' "$(cat "${SIGNING_KEY}.pub")" >"$HOME/.config/git/allowed_signers"
  chmod 0600 "$HOME/.config/git/allowed_signers"
  git config --global gpg.ssh.allowedSignersFile "$HOME/.config/git/allowed_signers"
  log "SSH commit signing enabled with ${SIGNING_KEY}"
fi

if [[ -z "$(git config --global user.email || true)" ]]; then
  warn "no git identity yet. Run:"
  printf '    git config --global user.name  "Your Name"\n' >&2
  printf '    git config --global user.email "you@example.com"\n' >&2
fi

# -----------------------------------------------------------------------------
# convenience wrappers
# -----------------------------------------------------------------------------
cat >"$HOME/.local/bin/vscode-web" <<WRAPPER
#!/usr/bin/env bash
set -Eeuo pipefail
exec bash "${WORKSPACE_ROOT}/.devcontainer/scripts/install-code-insiders.sh" "\${1:-start}" "\${@:2}"
WRAPPER
chmod 0755 "$HOME/.local/bin/vscode-web"

cat >"$HOME/.local/bin/devex-doctor" <<WRAPPER
#!/usr/bin/env bash
set -Eeuo pipefail
exec bash "${WORKSPACE_ROOT}/.devcontainer/scripts/devex-doctor.sh" "\$@"
WRAPPER
chmod 0755 "$HOME/.local/bin/devex-doctor"

# -----------------------------------------------------------------------------
# summary
# -----------------------------------------------------------------------------
version_line() {
  local label="$1" cmd="$2"
  shift 2
  if command -v "$cmd" >/dev/null 2>&1; then
    printf '  %-10s %s\n' "$label" "$("$cmd" "$@" 2>/dev/null | sed -n '1p' || true)"
  else
    printf '  %-10s %s\n' "$label" "not installed"
  fi
}

printf '\n'
printf '=====================================================================\n'
printf ' Ultra DevEx workspace ready — %s\n' "$(date -u '+%Y-%m-%d %H:%M UTC')"
printf '%s\n' '---------------------------------------------------------------------'
version_line "Node" node --version
version_line "pnpm" pnpm --version
version_line ".NET" dotnet --version
version_line "Rust" rustc --version
version_line "Cargo" cargo --version
version_line "gh" gh --version
version_line "az" az --version
version_line "aws" aws --version
version_line "docker" docker --version
printf '%s\n' '---------------------------------------------------------------------'
printf '  Web IDE    vscode-web url   (then open the printed URL)\n'
printf '  Doctor     devex-doctor     (check runtimes, DB, Valkey, DinD)\n'
printf '  Postgres   postgresql://%s:%s@postgres:5432/%s\n' \
  "${POSTGRES_USER:-dev}" "${POSTGRES_PASSWORD:-devpassword}" "${POSTGRES_DB:-devdb}"
printf '  Valkey     redis://valkey:6379/0\n'
printf '  Adminer    http://localhost:8080 (system: PostgreSQL, server: postgres)\n'
printf '=====================================================================\n\n'
