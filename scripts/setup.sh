#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ENV_FILE="${ROOT_DIR}/.env"
EXAMPLE_FILE="${ROOT_DIR}/.env.example"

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
  echo "Error: Docker is not installed. Please install Docker Engine and Docker Compose first." >&2
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "Error: 'docker compose' plugin is not available. Please install docker-compose-plugin." >&2
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo "Error: Docker daemon is not running or current user lacks permission to access it." >&2
  echo "Tip: Run 'sudo systemctl start docker' or add your user to the docker group." >&2
  exit 1
fi

if [ ! -f "$ENV_FILE" ]; then
  echo "==> Creating .env from .env.example..."
  cp "$EXAMPLE_FILE" "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

if grep -q '^SEARXNG_SECRET=replace-with-openssl-rand-hex-32$' "$ENV_FILE"; then
  echo "==> Generating random SEARXNG_SECRET..."
  replace_env_value "SEARXNG_SECRET" "$(generate_secret)" "$ENV_FILE"
fi

if grep -q '^WEBUI_SECRET_KEY=replace-with-openssl-rand-hex-32$' "$ENV_FILE"; then
  echo "==> Generating random WEBUI_SECRET_KEY..."
  replace_env_value "WEBUI_SECRET_KEY" "$(generate_secret)" "$ENV_FILE"
fi

echo "==> Starting Local Learning AI stack (Ollama, SearXNG, Open WebUI)..."
docker compose up -d

WEBUI_PORT="$(awk -F= '/^WEBUI_PORT=/{print $2}' "$ENV_FILE" | tail -n1)"
WEBUI_PORT="${WEBUI_PORT:-3000}"

cat <<EOF

Local Learning AI is starting!

  Open WebUI:  http://127.0.0.1:${WEBUI_PORT}
  Ollama API:  http://127.0.0.1:11434

First startup will pull the default model (qwen3.5:9b, ~6.6 GB) and
embedding model (nomic-embed-text, ~274 MB) automatically.

Track model download progress:
  docker compose logs -f ollama-init

Install additional Computer Engineering models anytime:
  ./scripts/manage-models.sh catalog
  ./scripts/manage-models.sh install qwen2.5-coder:7b
EOF
