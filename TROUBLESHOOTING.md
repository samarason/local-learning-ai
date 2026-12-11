# Troubleshooting & Debugging Guide

This guide covers diagnostic commands, debugging workflows, common failure modes, and recovery procedures for the **Local Learning AI** stack (`ollama`, `ollama-init`, `searxng`, and `open-webui`).

## Contents

- [Quick Health Check (First 60 Seconds)](#quick-health-check-first-60-seconds)
- [Debugging Workflows](#debugging-workflows)
  - [Inspecting Logs](#inspecting-logs)
  - [Isolating Issues by Layer](#isolating-issues-by-layer)
  - [Checking Memory, OOM Kills, and Loaded Models](#checking-memory-oom-kills-and-loaded-models)
  - [Enabling Debug Logging Temporarily](#enabling-debug-logging-temporarily)
  - [Inspecting SearXNG Directly in a Browser](#inspecting-searxng-directly-in-a-browser)
  - [Verifying Effective Compose Configuration](#verifying-effective-compose-configuration)
- [Common Issues & Solutions](#common-issues--solutions)
  - [1. Startup, Docker, and Script Errors](#1-startup-docker-and-script-errors)
  - [2. Model Downloads & `ollama-init` Issues](#2-model-downloads--ollama-init-issues)
  - [3. Out-of-Memory (OOM), Exit Code 137 & Slow Inference](#3-out-of-memory-oom-exit-code-137--slow-inference)
  - [4. Open WebUI Access, Connections & Persistent Settings](#4-open-webui-access-connections--persistent-settings)
  - [5. Private Web Search (SearXNG) Issues](#5-private-web-search-searxng-issues)
  - [6. Local Documents & RAG Issues](#6-local-documents--rag-issues)
- [Recovery & Clean Reset](#recovery--clean-reset)

---

## Quick Health Check (First 60 Seconds)

Run these commands from the repository root to get a snapshot of the stack:

```bash
# 1. Check container status and healthchecks (include exited containers like ollama-init)
docker compose ps -a

# 2. Check live RAM and CPU usage against container memory caps
docker stats --no-stream

# 3. Check installed models and models currently loaded in RAM
docker compose exec ollama ollama list
docker compose exec ollama ollama ps

# 4. Check Open WebUI -> Ollama and Open WebUI -> SearXNG connectivity on ai-net
docker compose exec open-webui curl -sf http://ollama:11434/api/tags
docker compose exec open-webui curl -sf http://searxng:8080/healthz
```

What healthy output looks like:
- `local-ai-ollama`: `Up ... (healthy)`
- `local-ai-searxng`: `Up ... (healthy)`
- `local-ai-open-webui`: `Up ...`
- `local-ai-ollama-init`: `Exited (0)` once initial model pulls and tutor profile creation finish (`restart: "no"` is intentional). If it is still `Up`, models are still downloading; if it shows a non-zero exit code, check its logs.

---

## Debugging Workflows

### Inspecting Logs

```bash
# Follow logs for a specific service
docker compose logs -f ollama
docker compose logs -f ollama-init
docker compose logs -f open-webui
docker compose logs -f searxng

# View the last 100 lines with timestamps across all services
docker compose logs --tail=100 -t

# View only recent logs (e.g., last 10 minutes)
docker compose logs --since=10m open-webui ollama
```

### Isolating Issues by Layer

When a chat fails or behaves unexpectedly, test each layer independently so you know whether the problem is in **Ollama**, **SearXNG**, or **Open WebUI**:

1. **Test Ollama directly (bypasses Open WebUI):**

   ```bash
   # Verify Ollama API on the host (uses OLLAMA_PORT, default 11434)
   curl -s http://127.0.0.1:11434/api/tags

   # Run a quick non-interactive inference test inside the container
   docker compose exec ollama ollama run qwen3.5:9b "Reply with OK only."
   ```

   If Ollama responds quickly here but fails in Open WebUI, focus on Open WebUI logs and settings. If Ollama fails or stalls here, check memory/OOM status and `ollama` logs.

2. **Test SearXNG JSON API from inside `open-webui` (matches the exact URL Open WebUI calls):**

   ```bash
   docker compose exec open-webui curl -s "http://searxng:8080/search?q=kubernetes+pod&format=json"
   ```

   Healthy output is a JSON object containing a non-empty `"results"` array. If you get `403 Forbidden`, empty results, or a connection error, see [Section 5: Private Web Search (SearXNG) Issues](#5-private-web-search-searxng-issues).

3. **Test Ollama embeddings directly (for RAG issues):**

   ```bash
   docker compose exec open-webui curl -s http://ollama:11434/api/embeddings \
     -d '{"model":"nomic-embed-text","prompt":"hello world"}'
   ```

   Healthy output returns a JSON object with an `"embedding"` array of floats.

### Checking Memory, OOM Kills, and Loaded Models

On a 20 GB RAM laptop, memory pressure is the most common cause of sudden restarts or errors.

```bash
# Check if any container was OOM-killed by the kernel (ExitCode 137 + OOMKilled=true)
docker inspect local-ai-ollama local-ai-open-webui local-ai-searxng \
  --format '{{.Name}}: Status={{.State.Status}} ExitCode={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}'

# Check how much total RAM Docker's engine/VM has available (bytes)
docker info --format '{{.MemTotal}}'

# Check which models are currently resident in RAM and their size/context
docker compose exec ollama ollama ps
```

To convert Docker's reported `MemTotal` to GiB quickly:
- **macOS / Linux:** `docker info --format '{{.MemTotal}}' | awk '{printf "%.1f GiB\n", $1/1073741824}'`
- **Windows (PowerShell):** `[math]::Round(([int64](docker info --format '{{.MemTotal}}')) / 1GB, 1)`

### Enabling Debug Logging Temporarily

If standard logs do not show enough detail, you can enable verbose logging temporarily without committing changes to `docker-compose.yml` by creating an untracked `docker-compose.override.yml` (or editing `docker-compose.yml` temporarily):

```yaml
# Example: temporary docker-compose.override.yml (remove when done debugging)
services:
  ollama:
    environment:
      - OLLAMA_DEBUG=1
  open-webui:
    environment:
      - GLOBAL_LOG_LEVEL=DEBUG
```

Apply and inspect:

```bash
docker compose up -d
docker compose logs -f ollama open-webui
```

Remove `docker-compose.override.yml` and run `docker compose up -d` again when finished so verbose logs do not add noise or overhead.

### Inspecting SearXNG Directly in a Browser

By default, `searxng` is only reachable inside the `ai-net` Docker network. To inspect its web UI, preferences, or engine status directly:

1. Uncomment the `ports` mapping under `searxng` in `docker-compose.yml`:

   ```yaml
   ports:
     - "127.0.0.1:${SEARXNG_PORT:-8080}:8080"
   ```

2. Recreate the container:

   ```bash
   docker compose up -d searxng
   ```

3. Open `http://127.0.0.1:8080` in your browser and test a query (or visit `http://127.0.0.1:8080/search?q=test&format=json`).
4. Re-comment the `ports` lines and run `docker compose up -d searxng` when done if you want to keep SearXNG internal-only.

### Verifying Effective Compose Configuration

To confirm `.env` values are being read and interpolated as expected:

```bash
docker compose config
```

> **Caution:** `docker compose config` prints resolved `SEARXNG_SECRET` and `WEBUI_SECRET_KEY` values. Redact them before sharing output in bug reports or screenshots.

---

## Common Issues & Solutions

### 1. Startup, Docker, and Script Errors

#### `required variable SEARXNG_SECRET / WEBUI_SECRET_KEY is missing`
- **Cause:** `docker compose up -d` was run directly before `.env` was created or populated with secrets.
- **Fix:** Run the setup script once to create `.env` and generate random 32-byte hex secrets:
  - **macOS / Linux:** `./scripts/setup.sh`
  - **Windows (PowerShell):** `.\scripts\setup.ps1`
- Alternatively, copy `.env.example` to `.env` and replace both placeholder secrets with outputs from `openssl rand -hex 32`.

#### `Docker daemon is not running` or `permission denied`
- **macOS / Windows:** Launch Docker Desktop (or OrbStack / Colima on macOS) and wait until the engine reports as running before re-running the setup script.
- **Linux:** Start Docker and verify group membership:
  ```bash
  sudo systemctl enable --now docker
  sudo usermod -aG docker "$USER"
  newgrp docker
  ```

#### Windows PowerShell refuses to run `.\scripts\setup.ps1` or `.\scripts\manage-models.ps1`
- **Cause:** Default PowerShell execution policy blocks local scripts.
- **Fix:** Allow locally authored scripts for your user:
  ```powershell
  Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
  ```

#### `Bind for 127.0.0.1:3000 failed: port is already allocated` (or port `11434`)
- **Cause:** Another local service (for example, a native host Ollama install on `11434` or a dev server on `3000`) is already listening on that port.
- **Identify what is using the port:**
  - **macOS / Linux:** `lsof -iTCP:3000 -sTCP:LISTEN` (or `11434`)
  - **Windows (PowerShell):** `Get-NetTCPConnection -LocalPort 3000 -State Listen | Select-Object LocalAddress,LocalPort,OwningProcess`
- **Fix:** Stop the conflicting process, or change `WEBUI_PORT` / `OLLAMA_PORT` in `.env` (e.g., `WEBUI_PORT=3001`, `OLLAMA_PORT=11435`) and run `docker compose up -d`.

#### `exec /scripts/init-models.sh: no such file or directory` or `\r: not found` (Windows)
- **Cause:** Mounted shell scripts or Modelfiles were saved with Windows `CRLF` line endings instead of Unix `LF`.
- **Fix:** `.gitattributes` enforces `LF` for `*.sh`, `*.Modelfile`, `*.yml`, and `.env.example`. Re-normalize your working tree and recreate `ollama-init`:
  ```bash
  git add --renormalize .
  git checkout -- scripts/ config/ modelfiles/
  docker compose up -d --force-recreate ollama-init
  ```

---

### 2. Model Downloads & `ollama-init` Issues

#### Model selector in Open WebUI is empty right after first startup
- **Cause:** `open-webui` starts as soon as `ollama` and `searxng` are healthy, while `ollama-init` is still pulling `qwen3.5:9b` (~6.6 GB) and `nomic-embed-text` (~274 MB) in the background.
- **Fix:** Watch progress until you see `Initialization complete`, then refresh Open WebUI:
  ```bash
  docker compose logs -f ollama-init
  ```

#### `ollama-init` exited with a non-zero exit code
- **Common causes:** Temporary network interruption during download, typo in `DEFAULT_MODEL` / `EXTRA_MODELS` in `.env`, or insufficient disk space in Docker's storage volume.
- **Diagnose:**
  ```bash
  docker compose logs ollama-init
  docker system df
  ```
- **Fix:** After resolving the network, typo, or disk space issue, re-run only the initializer (already-pulled models are skipped automatically):
  ```bash
  docker compose up ollama-init
  ```

#### Subject tutor profiles (`ce-*-tutor`) are missing or still use an older base model
- **Cause:** `init-models.sh` skips any tutor profile name that already exists (and skips all of them if `CREATE_CE_TUTORS=false`). Changing `DEFAULT_MODEL` in `.env` or editing a file in `modelfiles/` will not overwrite existing tutor profiles automatically.
- **Fix:** Rebuild all tutor profiles explicitly:
  - **macOS / Linux:** `./scripts/manage-models.sh build-tutors` (or pass a specific base model: `./scripts/manage-models.sh build-tutors qwen2.5-coder:7b`)
  - **Windows (PowerShell):** `.\scripts\manage-models.ps1 build-tutors` (or `.\scripts\manage-models.ps1 build-tutors qwen2.5-coder:7b`)

---

### 3. Out-of-Memory (OOM), Exit Code 137 & Slow Inference

#### Ollama crashes mid-response, restarts, or logs `signal: killed` / `ExitCode=137`
- **Cause:** Either the Docker VM (macOS/Windows) has less than 12 GB RAM allocated, or the active model + KV cache + embedding model exceeded `OLLAMA_MEM_LIMIT` (default `13g`).
- **Fix:**
  1. **Check Docker VM memory allocation (macOS & Windows):**
     - **macOS:** Docker Desktop -> **Settings -> Resources -> Memory** -> set to **12–16 GB** -> **Apply & restart**.
     - **Windows (WSL 2):** Set `memory=16GB` under `[wsl2]` in `%UserProfile%\.wslconfig`, run `wsl --shutdown`, and restart Docker Desktop.
  2. **Reduce Ollama's memory footprint in `.env`**, then apply with `docker compose up -d`:
     - Lower `OLLAMA_CONTEXT_LENGTH` (e.g., `4096` instead of `8192`).
       > **Note:** The `ce-*-tutor` profiles set `PARAMETER num_ctx 8192` inside `modelfiles/*.Modelfile`, which overrides `OLLAMA_CONTEXT_LENGTH` for those tutor models. If you lower the context window to save RAM, update `num_ctx` in `modelfiles/*.Modelfile` and run `manage-models.sh build-tutors` (or `manage-models.ps1 build-tutors`).
     - Set `OLLAMA_MAX_LOADED_MODELS=1` if switching between large models (like 14B models) causes spikes.
     - Shorten `OLLAMA_KEEP_ALIVE` (e.g., `5m`) so idle models unload sooner.
     - Prefer 7B–9B models (`qwen3.5:9b`, `qwen2.5-coder:7b`, `deepseek-r1:8b`) over 14B models when running other heavy apps alongside the stack.

#### Responses are very slow (1–2 tokens/sec or long pause before first token)
- **Causes & checks:**
  1. **Cold model load:** The first prompt after `OLLAMA_KEEP_ALIVE=15m` expires reloads the model weights from disk into RAM (taking several seconds).
  2. **Docker CPU core limit (macOS / Windows):** Check `docker stats` while generating. If CPU usage caps well below your physical cores, increase CPU cores in Docker Desktop / OrbStack settings.
  3. **Thread count tuning:** Ollama auto-detects physical CPU cores. To cap threads manually for a model, check your physical core count and set `num_thread` in Open WebUI (**Chat Controls -> Advanced Params -> `num_thread`**) or add `PARAMETER num_thread <N>` to `modelfiles/*.Modelfile` and rebuild tutors:
     - **macOS:** `sysctl -n hw.physicalcpu`
     - **Windows (PowerShell):** `(Get-CimInstance Win32_Processor).NumberOfCores`
     - **Linux:** `lscpu | grep "Core(s) per socket"`
  4. **Model size / prompt size:** 14B models are significantly slower on CPU than 7B–9B models. Large RAG attachments or long chat histories also increase prompt-evaluation time before the first token streams.

---

### 4. Open WebUI Access, Connections & Persistent Settings

#### New chat hangs and never returns a response (especially on CPU-only Linux)
- **Common causes:**
  1. **GPU-only Ollama flags on CPU:** Setting `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0` on CPU-only Linux can stall `qwen3.5:9b` during KV cache allocation or prompt evaluation with zero tokens streamed.
  2. **Background task queue lockup (`OLLAMA_NUM_PARALLEL=1`):** When Open WebUI's auto title, tag, follow-up, or autocomplete generation tasks are enabled, a new chat queues multiple heavy requests against the same 9B reasoning model on a single-slot Ollama queue.
  3. **Short HTTP / model-load timeouts:** Open WebUI's default `AIOHTTP_CLIENT_TIMEOUT` (`300s`) can expire before a cold-loaded CPU 9B thinking model finishes its reasoning phase and starts streaming.
  4. **Tight Open WebUI container memory limit:** On Linux, `WEBUI_MEM_LIMIT=2g` can cause cgroup throttling or silent OOM kills (`ExitCode=137`) on `open-webui:main`, leaving the browser spinner stuck indefinitely.
- **Fix (for existing `.env` files created before the fix):**
  1. Ensure your `.env` contains the CPU-safe defaults from `.env.example`:
     ```env
     OLLAMA_FLASH_ATTENTION=0
     OLLAMA_KV_CACHE_TYPE=f16
     OLLAMA_LOAD_TIMEOUT=10m
     OLLAMA_MEM_LIMIT=13g
     WEBUI_MEM_LIMIT=3g
     ENABLE_PERSISTENT_CONFIG=false
     AIOHTTP_CLIENT_TIMEOUT=1200
     AIOHTTP_CLIENT_TIMEOUT_MODEL_LIST=30
     ENABLE_TITLE_GENERATION=false
     ENABLE_TAGS_GENERATION=false
     ENABLE_FOLLOW_UP_GENERATION=false
     ENABLE_AUTOCOMPLETE_GENERATION=false
     ```
  2. Recreate the containers so the updated environment and memory caps take effect:
     ```bash
     docker compose up -d --force-recreate ollama open-webui
     ```
  3. Verify Ollama responds directly first, then test a new chat in Open WebUI:
     ```bash
     docker compose exec ollama ollama run qwen3.5:9b "Reply with OK only."
     ```

#### `http://127.0.0.1:3000` is unreachable or refuses connection
- **Checks:**
  1. Confirm the port in `.env` (`WEBUI_PORT`, default `3000`).
  2. Check `docker compose ps`: `open-webui` waits for both `ollama` and `searxng` healthchecks (`depends_on: condition: service_healthy`) before starting. If either dependency is unhealthy, `open-webui` will not start.
  3. On first boot, Open WebUI runs database migrations and takes ~15–45 seconds before listening. Watch `docker compose logs -f open-webui` until Uvicorn reports it is listening on port `8080`.
  4. Note that ports are intentionally bound to `127.0.0.1` only — accessing via your laptop's LAN IP or from another device will fail by design.

#### Changes in `.env` (or Admin Panel UI settings) do not persist as expected
- **Behavior:** By default, `docker-compose.yml` sets `ENABLE_PERSISTENT_CONFIG=false`, which means `.env` and `docker-compose.yml` act as the source of truth on container startup (while **chats, users, and Knowledge Bases are always preserved** in `local-learning-ai-open-webui-data`).
- If you prefer Admin Panel UI changes to persist across restarts instead of `.env`, set `ENABLE_PERSISTENT_CONFIG=true` in `.env` and recreate `open-webui`. Note that with `ENABLE_PERSISTENT_CONFIG=true`, subsequent `.env` edits for `DEFAULT_MODELS`, RAG settings, Web Search settings, and background task toggles are ignored in favor of the database values. Similarly, `WEBUI_AUTH=false` only applies on first boot before any user accounts exist.

#### Open WebUI shows `Connection Error` or cannot list Ollama models
- **Diagnose:**
  ```bash
  docker compose ps ollama
  docker compose exec open-webui curl -sf http://ollama:11434/api/tags
  ```
- **Fix:**
  - If `ollama` is restarting or unhealthy, check `docker compose logs ollama` and [Section 3](#3-out-of-memory-oom-exit-code-137--slow-inference).
  - If `curl` succeeds from inside the container but the UI still errors, check **Admin Panel -> Settings -> Connections** in Open WebUI and confirm the Ollama API URL is `http://ollama:11434` (not `localhost` or `127.0.0.1`, which point inside the `open-webui` container itself).

---

### 5. Private Web Search (SearXNG) Issues

#### Web Search returns no results, `403 Forbidden`, or fails in Open WebUI
- **Checks:**
  1. Remember Web Search is opt-in per chat: click the **Web Search** toggle (globe icon / `+` menu in the chat bar) before sending your prompt, and ensure your laptop is online.
  2. Test SearXNG's JSON API from inside `open-webui`:
     ```bash
     docker compose exec open-webui curl -i "http://searxng:8080/search?q=python+venv&format=json"
     ```
  3. **If you see `403 Forbidden`:** Verify `config/searxng/settings.yml` still contains `json` under `search.formats` and `limiter: false` under `server`, then run `docker compose restart searxng`.
  4. **If JSON returns `"results": []` or engine timeouts:** Check `docker compose logs --tail=100 searxng`. Upstream search engines occasionally rate-limit or serve CAPTCHAs (especially over VPNs or shared campus networks). Try a simpler query, check internet/DNS from inside SearXNG (`docker compose exec searxng wget -qO- --spider https://en.wikipedia.org`), or temporarily disable a failing engine in `config/searxng/settings.yml`.
  5. **Verify Open WebUI's stored Web Search URL:** In **Admin Panel -> Settings -> Web Search**, ensure the engine is `searxng` and the query URL is:
     ```text
     http://searxng:8080/search?q=<query>&format=json
     ```

#### `local-ai-searxng` container is `unhealthy` or crash-looping
- **Diagnose:**
  ```bash
  docker compose logs searxng
  docker compose exec searxng wget -qO- http://127.0.0.1:8080/healthz
  ```
- **Common causes:** Invalid YAML syntax in `config/searxng/settings.yml`, missing `SEARXNG_SECRET` in `.env`, or a stale cache volume. Fix `settings.yml` / `.env` and run `docker compose up -d --force-recreate searxng`.

---

### 6. Local Documents & RAG Issues

#### Uploading a PDF or document fails with an embedding error
- **Cause:** `open-webui` is configured with `RAG_EMBEDDING_ENGINE=ollama` and `RAG_EMBEDDING_MODEL=nomic-embed-text`. Upload fails if `nomic-embed-text` is not installed yet or if Ollama is out of memory.
- **Fix:**
  1. Check installed models:
     ```bash
     docker compose exec ollama ollama list
     ```
  2. If `nomic-embed-text` is missing, install it:
     - **macOS / Linux:** `./scripts/manage-models.sh install nomic-embed-text`
     - **Windows (PowerShell):** `.\scripts\manage-models.ps1 install nomic-embed-text`
  3. Ensure `OLLAMA_MAX_LOADED_MODELS` is at least `2` (the default) so your chat LLM and `nomic-embed-text` can stay loaded together without thrashing.

#### Files placed in `./documents/` do not automatically appear in Knowledge Bases
- **Cause:** `./documents` is bind-mounted read-only at `/documents` inside `open-webui` for local organization, but Open WebUI only indexes files that you upload into a Knowledge Base (**Workspace -> Knowledge -> +**) or attach directly in chat (`+` -> Upload Files).
- **Fix:** Upload your files from `./documents/` through the Open WebUI interface, then type `#` in chat to attach the Knowledge Base to your question.

#### RAG answers miss content from a PDF or return irrelevant chunks
- **Checks:**
  1. Make sure the Knowledge Base is explicitly attached to the current message via `#<collection-name>`.
  2. Check whether the PDF is a **scanned image** (try highlighting/copying text in a PDF viewer). Image-only PDFs have no extractable text unless OCR'd first.
  3. Adjust chunking and retrieval count (`RAG_CHUNK_SIZE`, `RAG_CHUNK_OVERLAP`, `RAG_TOP_K`) in `.env` (or in Open WebUI under **Admin Panel -> Settings -> Documents** if you set `ENABLE_PERSISTENT_CONFIG=true`).

---

## Recovery & Clean Reset

Choose the least destructive recovery option that solves your issue:

### Restart or Recreate a Single Service (Preserves All Data)

```bash
# Restart a stuck container
docker compose restart open-webui

# Recreate a container after changing .env or docker-compose.yml
docker compose up -d --force-recreate ollama
```

### Reset Open WebUI State Only (Preserves Downloaded Ollama Models)

Use this if Open WebUI's database is corrupted or you want `.env` defaults (such as `WEBUI_AUTH=false` or RAG/Web Search defaults) re-applied cleanly **without re-downloading 7+ GB of models**:

> **Warning:** This deletes your Open WebUI chat history, Knowledge Base index, and UI settings, while keeping all Ollama models intact.

```bash
docker compose down
docker volume rm local-learning-ai-open-webui-data
docker compose up -d
```

### Reset SearXNG Cache Only

```bash
docker compose down
docker volume rm local-learning-ai-searxng-cache
docker compose up -d
```

### Full Factory Reset (Deletes Everything)

> **Warning:** This permanently removes **all** Docker volumes for this project (`local-learning-ai-ollama-data`, `local-learning-ai-open-webui-data`, and `local-learning-ai-searxng-cache`), including all downloaded models, chats, and Knowledge Bases. Your local files in `./documents/` and `.env` are not deleted.

```bash
docker compose down -v
docker compose up -d
```
