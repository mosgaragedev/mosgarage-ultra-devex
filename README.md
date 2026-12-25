# Mosgarage Ultra DevEx

A batteries-included, full-stack & AI/RAG development container workspace built on Ubuntu 24.04 (`ghcr.io/mosgaragedev/vscode-devcontainer-base:latest`), paired with PostgreSQL 18 + `pgvector`, Valkey 9, Adminer, Docker-in-Docker, and an optional standalone `code-server` image.

---

## Architecture

| Service / Component | Image / Build | Port(s) | Purpose |
|---|---|---|---|
| `workspace` | `mosgarage/mosgarage-ultra-devex-workspace:latest` (`./Dockerfile`) | `8000` (Web IDE), `3000` (API), `5173` (Vite) | Primary dev container with Node 24, pnpm, .NET 10, Rust, Python + `uv`, DinD, `gh`, `az`, `aws`, AI CLIs, `zsh` + Powerlevel10k |
| `postgres` | `pgvector/pgvector:pg18` | `127.0.0.1:5432` | PostgreSQL 18 with `vector` (`pgvector`), `pg_trgm`, `pg_stat_statements`, and `uuid-ossp` pre-enabled |
| `valkey` | `valkey/valkey:9.0-alpine` | `127.0.0.1:6379` | Redis-compatible cache, queues, pub/sub, and streams (`AOF` + `volatile-lru`) |
| `adminer` | `adminer:6` | `127.0.0.1:8080` | Lightweight database web UI (Dracula theme, defaults to `postgres`) |
| `ollama` *(profile: `ai`)* | `ollama/ollama:latest` | `127.0.0.1:11434` | Optional local LLM inference server |
| `mailpit` *(profile: `tools`)* | `axllent/mailpit:latest` | `127.0.0.1:1025`, `127.0.0.1:8025` | Optional local SMTP catcher & web inbox |
| `code-server` *(standalone)* | `./Dockerfile.code-server` | `8080` (Web), `22` (SSH) | Standalone multi-stage (`base → sdk → python → full`) `code-server` + `sshd` image |

---

## Prerequisites

- **Docker Engine / Docker Desktop** with BuildKit and Compose v2 (`docker compose version`)
- **VS Code** or **VS Code Insiders** with the **Dev Containers** extension (`ms-vscode-remote.remote-containers`)
- Recommended host resources: **4+ CPUs**, **8 GB+ RAM**, **32 GB+ free disk**

### Linux / WSL2 Host Tuning (Recommended)

Docker refuses to set `fs.inotify.*` sysctls inside a container. To prevent `ENOSPC` file-watcher errors on large Node/Rust/.NET repos, run once on your Linux/WSL2 host:

```bash
sudo tee /etc/sysctl.d/99-devcontainer.conf >/dev/null <<'EOF'
fs.inotify.max_user_watches = 1048576
fs.inotify.max_user_instances = 8192
fs.inotify.max_queued_events = 32768
EOF
sudo sysctl --system
```

---

## Running on IDE Startup (VS Code / VS Code Insiders)

1. **Optional configuration**: copy the example environment file and customize ports, database credentials, or a fixed Web IDE token:
   ```bash
   cp .env.example .env
   ```
2. **Open in IDE**:
   - Open the repository folder in **VS Code** or **VS Code Insiders**.
   - When prompted **"Folder contains a Dev Container configuration file"**, click **Reopen in Container** (or run Command Palette → `Dev Containers: Reopen in Container`).
3. **What happens automatically on startup**:
   - Docker Compose starts `postgres`, `valkey`, `adminer`, and `workspace` (pulling `mosgarage/mosgarage-ultra-devex-workspace:latest` or building from `Dockerfile` if needed).
   - Dev Container features install **Node 24 + pnpm**, **.NET 10.0**, **Rust** (`rustfmt`, `clippy`, `rust-src`), **GitHub CLI**, **Azure CLI + Bicep**, **AWS CLI**, **Docker-in-Docker**, and **zsh + Oh-My-Zsh**.
   - **`postCreateCommand`** (`scripts/post-create.sh`):
     - Configures `zsh` with Powerlevel10k, `zsh-autosuggestions`, `zsh-syntax-highlighting`, `zoxide`, `fzf`, `direnv`, `eza`, `bat`, and `lazygit`.
     - Links `git/gitconfig` (`delta` pager, `zdiff3` merge, histogram diff, rebase-on-pull) and configures Git identity + SSH commit signing from `gh` / `~/.ssh/id_ed25519`.
     - Installs `vscode-web` and `devex-doctor` into `~/.local/bin/`.
   - **`postStartCommand`** (`scripts/install-code-insiders.sh --start`):
     - Downloads (SHA-256 verified) and starts **VS Code Insiders Web** (`serve-web`) on port `8000`.
   - **`postAttachCommand`** (`scripts/install-code-insiders.sh --url`):
     - Prints the tokenized Web IDE URL (`http://localhost:8000/?tkn=...`) in the terminal.

---

## Manual CLI / Docker Compose Startup

If you want to run the stack directly without opening VS Code first:

```bash
# Start core stack (pulling prebuilt workspace image or building locally)
DOCKER_BUILDKIT=1 docker compose up -d --build

# Or start with optional AI (Ollama) and Mailpit profiles
docker compose --profile ai --profile tools up -d

# Run one-time user bootstrap inside the container
docker compose exec -u vscode workspace bash -lc "bash .devcontainer/scripts/post-create.sh"

# Start VS Code Insiders Web IDE and print its URL
docker compose exec -u vscode workspace bash -lc "vscode-web start && vscode-web url"
```

Using the `@devcontainers/cli`:

```bash
npm install -g @devcontainers/cli
devcontainer up --workspace-folder ..
```

---

## Diagnostics & Helper Commands

Inside the `workspace` container:

- **`devex-doctor`** — verifies all runtimes, CLIs, PostgreSQL + `pgvector`, Valkey, Adminer, Docker-in-Docker, VS Code Web IDE, Git signing, and host `inotify` limits.
- **`vscode-web [start|stop|restart|status|url|update]`** — manages the VS Code Insiders `serve-web` daemon on port `8000`.
- **`psql-dev`** — connects directly to PostgreSQL 18 (`$DATABASE_URL` with Prisma's `?schema=public` stripped).
- **`lg`** — launches `lazygit`.

---

## Building & Publishing Images

### 1. Workspace Image (`mosgarage/mosgarage-ultra-devex-workspace`)

```bash
DOCKER_BUILDKIT=1 docker build -t mosgarage/mosgarage-ultra-devex-workspace:latest -f Dockerfile .
docker push mosgarage/mosgarage-ultra-devex-workspace:latest
```

### 2. Standalone `code-server` Image (`mosgarage/code-server`)

Multi-stage targets: `base`, `sdk` (.NET 10 + Node 24), `python`, `full` (Docker CLI + VS Code extensions + `supervisord` + `sshd`).

```bash
DOCKER_BUILDKIT=1 docker build --target full -t mosgarage/code-server:full -f Dockerfile.code-server .
docker push mosgarage/code-server:full

# Run standalone
docker run -d --name mosgarage-code-server \
  -p 8080:8080 -p 2222:22 \
  -e CODE_SERVER_AUTH=none \
  -v "$(pwd):/workspace" \
  mosgarage/code-server:full
```

### 3. CI/CD (`.github/workflows/build.yml`)

Pushing to `main` (or triggering `workflow_dispatch`) builds and publishes both images to GHCR (`ghcr.io/mosgaragedev/...`). If `DOCKERHUB_TOKEN` is set in repository secrets, it also logs into Docker Hub (`mosgarage`).

---

## Included Tooling Highlights

- **Languages & Runtimes**: Node.js 24 (`pnpm`, `@nestjs/cli`, `prisma`), .NET 10.0 SDK, Rust (`cargo`, `rustfmt`, `clippy`), Python 3 + `uv`
- **AI Coding CLIs**: `@anthropic-ai/claude-code`, `@qwen-code/qwen-code`, `freebuff`, `omniroute`
- **Cloud & Infra CLIs**: `gh`, `az` (+ Bicep), `aws`, `docker` + `buildx` + `compose`
- **Modern CLI Utilities**: `zsh` + Powerlevel10k, `lazygit`, `git-delta`, `bat`, `eza`, `fd`, `ripgrep`, `fzf`, `zoxide`, `direnv`, `jq`, `yq`, `httpie`, `tmux`, `ncdu`, `postgresql-client-18`, `redis-tools`
