#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ENV_FILE="${ROOT_DIR}/.env"
EXAMPLE_FILE="${ROOT_DIR}/.env.example"

detect_os() {
  case "$(uname -s)" in
    Darwin*) echo "macos" ;;
    MINGW*|MSYS*|CYGWIN*) echo "windows" ;;
    Linux*) echo "linux" ;;
    *) echo "other" ;;
  esac
}

OS_TYPE="$(detect_os)"

generate_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import secrets; print(secrets.token_hex(32))'
  else
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n'
  fi
}

replace_env_value() {
  local key="$1"
  local value="$2"
  local file="$3"
  local tmp_file="${file}.tmp"
  awk -v k="$key" -v v="$value" '
    BEGIN { updated = 0 }
    index($0, k "=") == 1 { print k "=" v; updated = 1; next }
    { print }
    END { if (!updated) print k "=" v }
  ' "$file" > "$tmp_file"
  mv "$tmp_file" "$file"
}

echo "==> Checking Docker prerequisites..."
if ! command -v docker >/dev/null 2>&1; then
  echo "Error: Docker is not installed." >&2
  case "$OS_TYPE" in
    macos)
      echo "Install Docker Desktop on macOS via Homebrew: brew install --cask docker" >&2
      echo "Or download it from: https://www.docker.com/products/docker-desktop/" >&2
      ;;
    windows)
      echo "Install Docker Desktop on Windows via winget: winget install Docker.DockerDesktop" >&2
      echo "Tip: On Windows PowerShell, you can also run .\\scripts\\setup.ps1" >&2
      ;;
    *)
      echo "Please install Docker Engine and the Docker Compose plugin first." >&2
      ;;
  esac
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "Error: 'docker compose' (v2) is not available." >&2
  case "$OS_TYPE" in
    macos|windows)
      echo "Please install or update Docker Desktop (which includes Docker Compose v2)." >&2
      ;;
    *)
      echo "Please install the docker-compose-plugin package." >&2
      ;;
  esac
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo "Error: Docker daemon is not running or cannot be reached." >&2
  case "$OS_TYPE" in
    macos)
      echo "Tip: Open Docker Desktop (or start OrbStack/Colima) and wait until it is ready." >&2
      ;;
    windows)
      echo "Tip: Open Docker Desktop and wait until the Docker engine is running." >&2
      ;;
    *)
      echo "Tip: Ensure the Docker daemon is running and your user has permission to access it." >&2
      ;;
  esac
  exit 1
fi

# On macOS/Windows, Docker runs inside a Linux VM whose default RAM limit may be < 12 GB.
DOCKER_MEM_BYTES="$(docker info --format '{{.MemTotal}}' 2>/dev/null || true)"
if [[ "$DOCKER_MEM_BYTES" =~ ^[0-9]+$ ]] && [ "$DOCKER_MEM_BYTES" -gt 0 ]; then
  DOCKER_MEM_GIB="$(( DOCKER_MEM_BYTES / 1073741824 ))"
  if [ "$DOCKER_MEM_GIB" -lt 11 ]; then
    echo "Warning: Docker currently has ~${DOCKER_MEM_GIB} GiB of RAM available." >&2
    echo "         Running qwen3.5:9b + Open WebUI + SearXNG comfortably needs ~12-16 GB allocated to Docker." >&2
    if [ "$OS_TYPE" = "macos" ]; then
      echo "         macOS tip: Docker Desktop -> Settings -> Resources -> Memory (set to 12-16 GB on a 20 GB laptop)." >&2
    elif [ "$OS_TYPE" = "windows" ]; then
      echo "         Windows tip: Increase WSL 2 / Docker Desktop memory to 12-16 GB in %UserProfile%\\.wslconfig or Docker Desktop Settings." >&2
    fi
  fi
fi

if [ ! -f "$ENV_FILE" ]; then
  echo "==> Creating .env from .env.example..."
  cp "$EXAMPLE_FILE" "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

if grep -q '^SEARXNG_SECRET=replace-with-openssl-rand-hex-32' "$ENV_FILE"; then
  echo "==> Generating random SEARXNG_SECRET..."
  replace_env_value "SEARXNG_SECRET" "$(generate_secret)" "$ENV_FILE"
fi

if grep -q '^WEBUI_SECRET_KEY=replace-with-openssl-rand-hex-32' "$ENV_FILE"; then
  echo "==> Generating random WEBUI_SECRET_KEY..."
  replace_env_value "WEBUI_SECRET_KEY" "$(generate_secret)" "$ENV_FILE"
fi

echo "==> Starting Local Learning AI stack (Ollama, SearXNG, Open WebUI)..."
docker compose up -d

echo "==> Syncing learning-module sidebar buttons & example questions into Open WebUI..."
if ! docker compose exec -T open-webui python3 /scripts/sync-webui-tutors.py --wait 60; then
  echo "Warning: Could not sync Open WebUI tutor presets yet. Run './scripts/manage-models.sh sync-ui' once Open WebUI finishes starting." >&2
fi

WEBUI_PORT="$(awk -F= '/^WEBUI_PORT=/{print $2}' "$ENV_FILE" | tr -d '\r' | tail -n1)"
WEBUI_PORT="${WEBUI_PORT:-3000}"
OLLAMA_PORT="$(awk -F= '/^OLLAMA_PORT=/{print $2}' "$ENV_FILE" | tr -d '\r' | tail -n1)"
OLLAMA_PORT="${OLLAMA_PORT:-11434}"

cat <<EOF

Local Learning AI is starting!

  Open WebUI:  http://127.0.0.1:${WEBUI_PORT}
  Ollama API:  http://127.0.0.1:${OLLAMA_PORT}

First startup will pull the default model (qwen3.5:9b, ~6.6 GB) and
embedding model (nomic-embed-text, ~274 MB) automatically.

Track model download progress:
  docker compose logs -f ollama-init

Install additional Computer Engineering models anytime:
  ./scripts/manage-models.sh catalog
  ./scripts/manage-models.sh install qwen2.5-coder:7b
EOF
