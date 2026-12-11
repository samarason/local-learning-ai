# Local Learning AI

A self-hosted, privacy-first local AI learning stack built on **Docker Compose**, **Ollama**, **Open WebUI**, and **SearXNG** — tuned specifically for a **20 GB RAM, 200 GB disk, CPU-only Linux laptop**.

## Features

- **Default Model (`qwen3.5:9b`)**: Automatically pulled on first startup and configured as the default model in Open WebUI.
- **Computer Engineering Tutor Profiles**: Preconfigured lightweight Modelfiles (`ce-python-tutor`, `ce-k8s-linux-tutor`, `ce-powershell-tutor`) layered on `qwen3.5:9b` using virtually zero extra disk space.
- **Easy Model Management**: Install specialized coding & reasoning models (Python, Kubernetes, Linux OS, PowerShell, Bash, algorithms) via `./scripts/manage-models.sh` or directly inside Open WebUI.
- **Private Web Search**: Self-hosted **SearXNG** container prewired into Open WebUI with JSON API enabled and developer/CE sources active (GitHub, StackOverflow, Arch Wiki, MDN, Wikipedia, etc.).
- **Local Files & Documents (RAG)**: Upload PDFs, textbooks, lecture notes, YAML manifests, or code into Open WebUI Knowledge Bases using a lightweight local Ollama embedding model (`nomic-embed-text`).
- **Localhost-Only Single-User Security**: Services bind only to `127.0.0.1` with no login friction (`WEBUI_AUTH=false`).

---

## Resource Budget (20 GB RAM / 200 GB Disk / CPU-Only)

| Component | RAM Usage (Typical / Cap) | Disk Usage | Purpose |
| --- | --- | --- | --- |
| `ollama` | ~7–9 GB active / `14g` cap | ~6.9 GB default models | LLM inference (`qwen3.5:9b`) + embeddings (`nomic-embed-text`) |
| `open-webui` | ~0.6–1.0 GB / `2g` cap | ~3–4 GB image + DB | Chat UI, Knowledge Bases, Web RAG |
| `searxng` | ~150 MB / `512m` cap | ~300 MB image | Private metasearch engine for web lookup |
| **Total (Default)** | **~8–10 GB active** | **~11–13 GB** | Leaves ~10 GB RAM for Linux OS, browser, IDE, & labs |

Memory optimizations enabled by default in `.env.example` / `docker-compose.yml`:
- `OLLAMA_FLASH_ATTENTION=1` and `OLLAMA_KV_CACHE_TYPE=q8_0` reduce context RAM footprint.
- `OLLAMA_MAX_LOADED_MODELS=2` keeps your active LLM + `nomic-embed-text` loaded without overflowing RAM when switching models.
- `OLLAMA_NUM_PARALLEL=1` maximizes CPU throughput and prevents RAM spikes.
- `OLLAMA_KEEP_ALIVE=15m` automatically frees laptop RAM after 15 minutes of inactivity.

---

## Prerequisites (Linux)

- Docker Engine (`docker`) and Docker Compose plugin (`docker compose`)
- Internet connection for initial Docker image + model downloads (fully offline capable afterward, except live web search)

---

## Quick Start

1. **Run the setup script** (creates `.env`, generates random secrets, and starts the stack):

   ```bash
   ./scripts/setup.sh
   ```

2. **Watch the initial model download** (`qwen3.5:9b` ~6.6 GB + `nomic-embed-text` ~274 MB + CE tutor profiles):

   ```bash
   docker compose logs -f ollama-init
   ```

3. **Open the Web UI** in your browser:

   ```text
   http://127.0.0.1:3000
   ```

> **Note:** On subsequent restarts, `ollama-init` checks `ollama list` first and exits immediately if models are already installed, so the stack starts cleanly even when offline.

---

## Using Web Search & Local Documents

### 1. Live Web Search (SearXNG)
- Open WebUI is preconfigured to query `http://searxng:8080/search?q=<query>&format=json`.
- In any chat, click the **Web Search** toggle (globe icon / `+` menu in the chat bar) to pull live documentation (e.g., latest Kubernetes release notes, Python stdlib docs, Linux manpages, PowerShell cmdlet docs) into the model's answer.

### 2. Local Files & Documents (RAG)
- **Course / Topic Knowledge Bases (Recommended):**
  1. Go to **Workspace -> Knowledge -> +** in Open WebUI.
  2. Create collections such as `Linux OS`, `Kubernetes`, `Python`, or `PowerShell`.
  3. Upload your PDFs, Markdown notes, scripts, or textbooks (you can organize local copies in `./documents/`).
  4. Type `#` in chat to attach a Knowledge Base to your question.
- **One-Off File Chat:** Drag and drop any file directly into the chat input box (or click `+` -> Upload Files).

---

## Installing Additional Computer Engineering Models

Use `./scripts/manage-models.sh` to browse, install, or remove models sized for your 20 GB RAM laptop:

```bash
# View recommended CE models with RAM & disk sizes
./scripts/manage-models.sh catalog

# Install the recommended coding + reasoning add-on pack (qwen2.5-coder:7b + deepseek-r1:8b)
./scripts/manage-models.sh install-ce-pack

# Or install individual models
./scripts/manage-models.sh install qwen2.5-coder:7b
./scripts/manage-models.sh install deepseek-r1:8b
./scripts/manage-models.sh install qwen2.5-coder:14b

# Rebuild subject tutors on top of a different base model (e.g., qwen2.5-coder:7b)
./scripts/manage-models.sh build-tutors qwen2.5-coder:7b

# Check installed models / currently loaded models in RAM
./scripts/manage-models.sh list
./scripts/manage-models.sh ps

# Remove a model to reclaim disk space
./scripts/manage-models.sh remove deepseek-r1:8b
```

You can also pull any Ollama model directly inside Open WebUI under **Admin Panel -> Settings -> Models**.

---

## Project Structure

```text
local-learning-ai/
├── docker-compose.yml              # Ollama, ollama-init, SearXNG, and Open WebUI services
├── .env.example                    # Configurable ports, models, RAM limits, and RAG settings
├── config/
│   └── searxng/
│       └── settings.yml            # Private SearXNG config (JSON API enabled, limiter off)
├── documents/
│   └── README.md                   # Local folder for organizing study materials
├── modelfiles/
│   ├── python-tutor.Modelfile      # Python Computer Engineering tutor profile
│   ├── k8s-linux-tutor.Modelfile   # Linux OS & Kubernetes tutor profile
│   └── powershell-tutor.Modelfile  # PowerShell & automation tutor profile
└── scripts/
    ├── setup.sh                    # First-time bootstrap script (generates secrets & starts stack)
    ├── init-models.sh              # Container entrypoint that pulls default models on startup
    └── manage-models.sh            # CLI helper for installing/removing CE models & tutors
```

---

## Common Operations

```bash
# Start all services in the background
docker compose up -d

# Stop all services (preserves downloaded models and chats in Docker volumes)
docker compose down

# View logs
docker compose logs -f open-webui
docker compose logs -f ollama

# Check live RAM / CPU usage of containers
docker stats

# Update Docker images to latest versions
docker compose pull && docker compose up -d

# Test SearXNG JSON API from inside the Open WebUI container
docker compose exec open-webui curl -s "http://searxng:8080/search?q=kubernetes+pod&format=json" | head -c 300
```

### CPU Performance Tip
If you want to fine-tune CPU thread usage, check your physical core count (`lscpu | grep "Core(s) per socket"`) and set `OLLAMA_NUM_THREADS` in `.env` to your physical core count, then run `docker compose up -d`.
