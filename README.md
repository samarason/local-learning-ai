# Local Learning AI

A self-hosted, privacy-first local AI learning stack built on **Docker Compose**, **Ollama**, **Open WebUI**, and **SearXNG** — tuned for a **20 GB RAM laptop** (CPU-only by default) and running identically in Docker across **macOS**, **Windows**, and **Linux**.

## Features

- **Default Model (`qwen3.5:9b`)**: Automatically pulled on first startup and configured as the default model in Open WebUI.
- **Computer Engineering Tutor Profiles**: Preconfigured lightweight Modelfiles (`ce-python-tutor`, `ce-kubernetes-tutor`, `ce-linux-tutor`, `ce-powershell-tutor`, `ce-ansible-tutor`, `ce-terraform-tutor`, `ce-git-tutor`, `ce-crypto-pki-tutor`, `ce-openshift-tutor`, `ce-vmware-tutor`, `ce-jenkins-tutor`) layered on `qwen3.5:9b` using virtually zero extra disk space, pinned as clickable module buttons in the Open WebUI sidebar with per-module example question cards.
- **Easy Model Management**: Install specialized coding & reasoning models (Python, Kubernetes, OpenShift, Linux OS, VMware, PowerShell, Bash, Ansible, Terraform, Jenkins, Git, Cryptography/PKI, algorithms) via `./scripts/manage-models.sh` (macOS / Linux), `.\scripts\manage-models.ps1` (Windows PowerShell), or directly inside Open WebUI.
- **Private Web Search**: Self-hosted **SearXNG** container prewired into Open WebUI with JSON API enabled and developer/CE sources active (GitHub, StackOverflow, Arch Wiki, MDN, Wikipedia, etc.).
- **Local Files & Documents (RAG)**: Upload PDFs, textbooks, lecture notes, YAML manifests, or code into Open WebUI Knowledge Bases using a lightweight local Ollama embedding model (`nomic-embed-text`).
- **Localhost-Only Single-User Security**: Services bind only to `127.0.0.1` with no login friction (`WEBUI_AUTH=false`).

---

## Resource Budget (20 GB RAM Laptop)

| Component | RAM Usage (Typical / Cap) | Disk Usage (Approx.) | Purpose |
| --- | --- | --- | --- |
| `ollama` | ~7–9 GB active / `13g` cap | ~6.9 GB default models | LLM inference (`qwen3.5:9b`) + embeddings (`nomic-embed-text`) |
| `open-webui` | ~0.8–1.5 GB / `3g` cap | ~3–4 GB image + DB | Chat UI, Knowledge Bases, Web RAG |
| `searxng` | ~150 MB / `512m` cap | ~300 MB image | Private metasearch engine for web lookup |
| **Total (Default)** | **~8–11 GB active** | **~11–13 GB** | Leaves ~9–10 GB RAM for your OS, browser, IDE, & labs |

> **Disk Space Guidance:** Plan for ~15–20 GB of free disk space for the default stack and Docker images, plus ~5–9 GB for each optional add-on model you choose to install.

Memory & stability optimizations enabled by default in `.env.example` / `docker-compose.yml`:
- `OLLAMA_FLASH_ATTENTION=0` and `OLLAMA_KV_CACHE_TYPE=f16` use CPU-safe defaults (avoiding CPU-only Flash Attention / quantized KV cache hangs on `qwen3.5:9b`; GPU users can opt into `1` and `q8_0` in `.env`).
- `OLLAMA_MAX_LOADED_MODELS=2` keeps your active LLM + `nomic-embed-text` loaded without overflowing RAM when switching models.
- `OLLAMA_NUM_PARALLEL=1` maximizes CPU throughput and prevents RAM spikes, paired with Open WebUI background tasks (`ENABLE_TITLE_GENERATION`, `ENABLE_TAGS_GENERATION`, `ENABLE_FOLLOW_UP_GENERATION`, `ENABLE_AUTOCOMPLETE_GENERATION`) disabled by default so extra requests never queue behind your chat.
- `OLLAMA_KEEP_ALIVE=15m` automatically frees laptop RAM after 15 minutes of inactivity, while `OLLAMA_LOAD_TIMEOUT=10m` and `AIOHTTP_CLIENT_TIMEOUT=1200` prevent premature timeouts during CPU inference.

### Hardware Notes (CPU-Only, Apple Silicon, & Optional GPU)
- **CPU-only by default:** The stack requires no dedicated GPU and runs identically across platforms inside Docker.
- **Apple Silicon Macs (M1/M2/M3/M4):** Because Docker runs containers inside a Linux VM without Metal GPU passthrough, Ollama runs on the CPU cores allocated to your Docker VM. Allocate **12–16 GB RAM** and most of your performance cores in Docker Desktop (or OrbStack) for responsive 7B–9B inference.
- **Laptops with an NVIDIA GPU (Windows WSL 2 / Linux):** If your laptop has a supported NVIDIA GPU and Docker Desktop WSL 2 GPU support (Windows) or the NVIDIA Container Toolkit (Linux) enabled, you can optionally pass GPUs to the `ollama` service in `docker-compose.yml` for faster inference.

---

## Installation & Prerequisites

You need **Docker** with **Docker Compose v2** (`docker compose`) and an internet connection for initial image and model downloads (fully offline capable afterward, except live web search).

### macOS

1. **Install Docker Desktop** via [Homebrew](https://brew.sh/):

   ```bash
   brew install --cask docker
   ```

   *(Alternatively, download Docker Desktop from [docker.com](https://www.docker.com/products/docker-desktop/), or use OrbStack / Colima with the Docker Compose plugin.)*

2. **Launch Docker Desktop** from Applications and wait until the engine shows as running.

3. **Allocate RAM for Docker (Important on a 20 GB laptop):**
   - Open **Docker Desktop -> Settings -> Resources -> Memory**.
   - Set Memory to **12–16 GB** (defaulting to 8–10 GB can cause out-of-memory restarts when loading 9B–14B models alongside Open WebUI).
   - Click **Apply & restart**.

### Windows (10 / 11)

1. **Install Docker Desktop** via `winget` in PowerShell:

   ```powershell
   winget install Docker.DockerDesktop
   ```

   *(Alternatively, download Docker Desktop from [docker.com](https://www.docker.com/products/docker-desktop/). Keep the default **WSL 2** backend enabled.)*

2. **Launch Docker Desktop** and wait until the Docker engine is ready.

3. **Allocate RAM for WSL 2 / Docker (Important on a 20 GB laptop):**
   - By default, WSL 2 caps VM memory at 50% of host RAM (~10 GB on a 20 GB laptop).
   - Create or edit `%UserProfile%\.wslconfig` with:

     ```ini
     [wsl2]
     memory=16GB
     ```

   - Apply the change in PowerShell, then reopen Docker Desktop:

     ```powershell
     wsl --shutdown
     ```

4. **Allow local PowerShell scripts (one-time, if prompted):**

   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
   ```

### Linux

1. **Install Docker Engine and Docker Compose v2** using your distribution's package manager or [Docker's official repository](https://docs.docker.com/engine/install/) (for example, on Ubuntu/Debian: `docker-ce`, `docker-ce-cli`, `containerd.io`, and `docker-compose-plugin`).

2. **Enable and start the Docker service:**

   ```bash
   sudo systemctl enable --now docker
   ```

3. **Allow your user to run Docker without `sudo` (optional, recommended):**

   ```bash
   sudo usermod -aG docker "$USER"
   ```

   Log out and back in (or run `newgrp docker`) for the group change to take effect.

4. **Memory allocation:** Docker Engine runs containers natively on Linux without a separate VM memory cap — the container `mem_limit` caps in `docker-compose.yml` (`13g` for Ollama, `3g` for Open WebUI, `512m` for SearXNG) manage RAM directly on your 20 GB laptop.

---

## Quick Start

1. **Run the setup script** (creates `.env`, generates random secrets, checks Docker resources, and starts the stack):

   **macOS / Linux:**
   ```bash
   ./scripts/setup.sh
   ```

   **Windows (PowerShell):**
   ```powershell
   .\scripts\setup.ps1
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
  2. Create collections such as `Linux OS`, `Kubernetes`, `OpenShift`, `VMware`, `Jenkins`, `Python`, `PowerShell`, `Ansible`, `Terraform`, `Git`, or `Cryptography & PKI`.
  3. Upload your PDFs, Markdown notes, scripts, or textbooks (you can organize local copies in `./documents/`).
  4. Type `#` in chat to attach a Knowledge Base to your question.
- **One-Off File Chat:** Drag and drop any file directly into the chat input box (or click `+` -> Upload Files).

---

## Installing Additional Computer Engineering Models

Browse, install, or remove models sized for a 20 GB RAM laptop using the helper script for your platform:

**macOS / Linux:**
```bash
# View recommended CE models with RAM & disk sizes
./scripts/manage-models.sh catalog

# Install the recommended coding + reasoning add-on pack (qwen2.5-coder:7b + deepseek-r1:8b)
./scripts/manage-models.sh install-ce-pack

# Or install individual models
./scripts/manage-models.sh install qwen2.5-coder:7b
./scripts/manage-models.sh install deepseek-r1:8b
./scripts/manage-models.sh install qwen2.5-coder:14b

# Rebuild subject tutors on top of a different base model (also syncs Open WebUI buttons & example prompts)
./scripts/manage-models.sh build-tutors qwen2.5-coder:7b

# Sync learning-module names & clickable example questions into Open WebUI (after editing config/open-webui/tutor-presets.json)
./scripts/manage-models.sh sync-ui

# Check installed models / currently loaded models in RAM
./scripts/manage-models.sh list
./scripts/manage-models.sh ps

# Remove a model to reclaim disk space
./scripts/manage-models.sh remove deepseek-r1:8b
```

**Windows (PowerShell):**
```powershell
# View recommended CE models with RAM & disk sizes
.\scripts\manage-models.ps1 catalog

# Install the recommended coding + reasoning add-on pack (qwen2.5-coder:7b + deepseek-r1:8b)
.\scripts\manage-models.ps1 install-ce-pack

# Or install individual models
.\scripts\manage-models.ps1 install qwen2.5-coder:7b
.\scripts\manage-models.ps1 install deepseek-r1:8b
.\scripts\manage-models.ps1 install qwen2.5-coder:14b

# Rebuild subject tutors on top of a different base model (also syncs Open WebUI buttons & example prompts)
.\scripts\manage-models.ps1 build-tutors qwen2.5-coder:7b

# Sync learning-module names & clickable example questions into Open WebUI (after editing config/open-webui/tutor-presets.json)
.\scripts\manage-models.ps1 sync-ui

# Check installed models / currently loaded models in RAM
.\scripts\manage-models.ps1 list
.\scripts\manage-models.ps1 ps

# Remove a model to reclaim disk space
.\scripts\manage-models.ps1 remove deepseek-r1:8b
```

You can also pull any Ollama model directly inside Open WebUI under **Admin Panel -> Settings -> Models**.

---

## Project Structure

```text
local-learning-ai/
├── docker-compose.yml              # Ollama, ollama-init, SearXNG, and Open WebUI services
├── .env.example                    # Configurable ports, models, RAM limits, and RAG settings
├── .gitattributes                  # Enforces LF line endings for container-mounted scripts/configs
├── TROUBLESHOOTING.md              # Step-by-step troubleshooting, debugging, and reset guide
├── config/
│   ├── open-webui/
│   │   └── tutor-presets.json      # Learning-module display names & clickable example questions
│   └── searxng/
│       └── settings.yml            # Private SearXNG config (JSON API enabled, limiter off)
├── documents/
│   └── README.md                   # Local folder for organizing study materials
├── modelfiles/
│   ├── python-tutor.Modelfile      # Python Computer Engineering tutor profile
│   ├── kubernetes-tutor.Modelfile  # Kubernetes & container orchestration tutor profile
│   ├── linux-tutor.Modelfile       # Linux OS internals & shell scripting tutor profile
│   ├── powershell-tutor.Modelfile  # PowerShell & automation tutor profile
│   ├── ansible-tutor.Modelfile     # Ansible configuration management tutor profile
│   ├── terraform-tutor.Modelfile   # Terraform / OpenTofu IaC tutor profile
│   ├── git-tutor.Modelfile         # Git version control & workflows tutor profile
│   ├── crypto-pki-tutor.Modelfile  # Encryption, Cryptography & PKI tutor profile
│   ├── openshift-tutor.Modelfile   # Red Hat OpenShift Container Platform tutor profile
│   ├── vmware-tutor.Modelfile      # VMware vSphere, ESXi & vCenter tutor profile
│   └── jenkins-tutor.Modelfile     # Jenkins CI/CD & Pipeline engineering tutor profile
└── scripts/
    ├── setup.sh                    # First-time bootstrap script (macOS / Linux)
    ├── setup.ps1                   # First-time bootstrap script (Windows PowerShell)
    ├── init-models.sh              # Container entrypoint that pulls default models on startup
    ├── sync-webui-tutors.py        # Syncs tutor names & example prompt cards into Open WebUI
    ├── manage-models.sh            # CLI helper for CE models & tutors (macOS / Linux)
    └── manage-models.ps1           # CLI helper for CE models & tutors (Windows PowerShell)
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
docker compose exec open-webui curl -s "http://searxng:8080/search?q=kubernetes+pod&format=json"
```

### CPU Performance Tip
Ollama automatically detects your physical CPU core count. If you want to manually cap CPU threads for a model, check your physical core count and set `num_thread` in Open WebUI (**Chat Controls -> Advanced Params -> `num_thread`**) or add `PARAMETER num_thread <N>` to a Modelfile and rebuild tutors:

- **macOS:** `sysctl -n hw.physicalcpu`
- **Windows (PowerShell):** `(Get-CimInstance Win32_Processor).NumberOfCores`
- **Linux:** `lscpu | grep "Core(s) per socket"`

---

## Troubleshooting & Debugging

For full diagnostic workflows, debug logging, layer-by-layer checks, and volume reset procedures, see the **[Troubleshooting & Debugging Guide](./TROUBLESHOOTING.md)**.

### Quick Diagnostics

```bash
# Check container states and healthchecks (ollama-init should show Exited (0) once done)
docker compose ps -a

# Check if any container was OOM-killed (ExitCode=137 / OOMKilled=true)
docker inspect local-ai-ollama local-ai-open-webui local-ai-searxng \
  --format '{{.Name}}: Status={{.State.Status}} ExitCode={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}'

# Verify Open WebUI -> Ollama and Open WebUI -> SearXNG connectivity on ai-net
docker compose exec open-webui curl -sf http://ollama:11434/api/tags
docker compose exec open-webui curl -sf http://searxng:8080/healthz
```

### Quick Symptom Reference

| Symptom | Likely Cause | First Step |
| --- | --- | --- |
| New chat hangs and never returns a response | CPU-incompatible Flash Attention / `q8_0` KV cache, competing background tasks (`OLLAMA_NUM_PARALLEL=1`), `AIOHTTP_CLIENT_TIMEOUT` drop, or tight `WEBUI_MEM_LIMIT` | Ensure `.env` uses CPU-safe defaults (`OLLAMA_FLASH_ATTENTION=0`, `OLLAMA_KV_CACHE_TYPE=f16`, `WEBUI_MEM_LIMIT=3g`, `ENABLE_TITLE_GENERATION=false`) and run `docker compose up -d --force-recreate` |
| `SEARXNG_SECRET` / `WEBUI_SECRET_KEY` missing on `docker compose up` | `.env` was not initialized | Run `./scripts/setup.sh` (macOS/Linux) or `.\scripts\setup.ps1` (Windows) |
| Model dropdown is empty after first startup | `ollama-init` is still pulling default models | Run `docker compose logs -f ollama-init` until `Initialization complete` |
| Ollama restarts or exits with code `137` (`OOMKilled=true`) | Docker VM RAM < 12 GB or model + KV cache exceeded `OLLAMA_MEM_LIMIT` | Allocate 12–16 GB RAM to Docker/WSL 2, lower `OLLAMA_CONTEXT_LENGTH`, or use a 7B–9B model |
| Open WebUI settings reset on restart | `ENABLE_PERSISTENT_CONFIG=false` applies `.env` on startup (chats & Knowledge Bases are still preserved) | Put settings in `.env`, or set `ENABLE_PERSISTENT_CONFIG=true` in `.env` |
| Web Search returns empty results or `403` | Web Search toggle is off, offline mode, or `settings.yml` JSON format/limiter misconfigured | Test `curl` against `http://searxng:8080/search?q=test&format=json` from `open-webui` |
| Document upload / RAG fails | `nomic-embed-text` is missing or Ollama hit memory limits | Run `docker compose exec ollama ollama list` and verify `nomic-embed-text` is installed |
| `port is already allocated` (`3000` or `11434`) | Host Ollama or another local app already binds that port | Update `WEBUI_PORT` or `OLLAMA_PORT` in `.env` and run `docker compose up -d` |
