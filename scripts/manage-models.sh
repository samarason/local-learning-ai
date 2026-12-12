#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

require_ollama_running() {
  if ! docker compose ps --status running --services | grep -Fxq "ollama"; then
    echo "Error: Ollama container is not running. Start the stack first with:" >&2
    echo "  docker compose up -d" >&2
    exit 1
  fi
}

print_usage() {
  cat <<'EOF'
Usage: ./scripts/manage-models.sh <command> [args...]

Commands:
  catalog                      Show recommended Computer Engineering models for 20 GB RAM
  list                         List currently installed Ollama models
  ps                           Show models currently loaded in RAM
  install <model> [model...]   Download one or more models from the Ollama library
  install-ce-pack              Install curated CE coding + reasoning pack (qwen2.5-coder:7b, deepseek-r1:8b)
  remove <model>               Remove an installed model to free disk space
  build-tutors [base_model]    Create or rebuild all subject tutor profiles (Python, Kubernetes, Linux, PowerShell, Ansible, Terraform, Git, Crypto/PKI, OpenShift, VMware, Jenkins)
  sync-ui                      Sync learning-module names & clickable example questions into Open WebUI

Examples:
  ./scripts/manage-models.sh catalog
  ./scripts/manage-models.sh install qwen2.5-coder:7b
  ./scripts/manage-models.sh install-ce-pack
  ./scripts/manage-models.sh build-tutors qwen2.5-coder:7b
  ./scripts/manage-models.sh sync-ui
  ./scripts/manage-models.sh remove deepseek-r1:8b
EOF
}

print_catalog() {
  cat <<'EOF'
Curated Computer Engineering Models (sized for a 20 GB RAM laptop, CPU-only by default)
=======================================================================================

DEFAULT STACK (installed automatically):
  qwen3.5:9b             ~6.6 GB   General CE tutor, multimodal, strong coding & reasoning
  nomic-embed-text       ~0.3 GB   Fast local embedding model for PDF/document RAG

CODING & DEVOPS (Python, Kubernetes, OpenShift, Linux OS, VMware, PowerShell, Bash, Ansible, Terraform, Jenkins, Git):
  qwen2.5-coder:7b       ~4.7 GB   Fast, accurate coding specialist (best CPU speed/quality ratio)
  qwen2.5-coder:14b      ~9.0 GB   Stronger code generation/refactoring (slower on CPU; fits in 20 GB RAM)

DEEP REASONING (Algorithms, OS internals, Networking, Debugging):
  deepseek-r1:8b         ~4.9 GB   Step-by-step chain-of-thought reasoning for hard problems
  deepseek-r1:14b        ~9.0 GB   Deeper reasoning model (slower on CPU)

ALTERNATIVE GENERAL / RAG MODELS:
  llama3.1:8b            ~4.9 GB   Well-rounded general tutor & technical writer
  bge-m3                 ~1.2 GB   Multilingual / high-accuracy RAG embedding model

CUSTOM SUBJECT TUTOR PROFILES (~0 extra disk space; layered via Modelfiles):
  ce-python-tutor                  Python programming, testing, data structures
  ce-kubernetes-tutor              Kubernetes architecture, manifests, Helm, kubectl debugging
  ce-linux-tutor                   Linux OS internals, systemd, networking, bash scripting
  ce-powershell-tutor              PowerShell 7+ & Windows PowerShell automation
  ce-ansible-tutor                 Ansible playbooks, roles, inventories, Vault, automation
  ce-terraform-tutor               Terraform/OpenTofu HCL, state, modules, IaC workflows
  ce-git-tutor                     Git internals, branching, rebasing, conflict recovery
  ce-crypto-pki-tutor              Encryption, cryptography essentials, X.509, TLS, PKI
  ce-openshift-tutor               OpenShift Projects, Routes, SCCs, Operators, oc CLI
  ce-vmware-tutor                  VMware vSphere, ESXi, vCenter, networking, storage, PowerCLI
  ce-jenkins-tutor                 Jenkins Declarative/Scripted Pipelines, agents, CI/CD, JCasC

Install any model with:
  ./scripts/manage-models.sh install <model-name>
Or install the recommended coding + reasoning add-on pack:
  ./scripts/manage-models.sh install-ce-pack
EOF
}

build_tutors() {
  local base_model="${1:-}"
  local num_ctx=""
  local num_thread=""
  if [ -f "${ROOT_DIR}/.env" ]; then
    if [ -z "$base_model" ]; then
      base_model="$(awk -F= '/^DEFAULT_MODEL=/{print $2}' "${ROOT_DIR}/.env" | tr -d '\r' | tail -n1)"
    fi
    num_ctx="$(awk -F= '/^OLLAMA_CONTEXT_LENGTH=/{print $2}' "${ROOT_DIR}/.env" | tr -d '\r' | tail -n1)"
    num_thread="$(awk -F= '/^OLLAMA_NUM_THREAD=/{print $2}' "${ROOT_DIR}/.env" | tr -d '\r' | tail -n1)"
  fi
  base_model="${base_model:-qwen2.5-coder:7b}"
  num_ctx="${num_ctx:-16384}"

  require_ollama_running

  echo "==> Ensuring base model '${base_model}' is available..."
  docker compose exec -T ollama ollama pull "$base_model"

  local pairs=(
    "ce-python-tutor:/modelfiles/python-tutor.Modelfile"
    "ce-kubernetes-tutor:/modelfiles/kubernetes-tutor.Modelfile"
    "ce-linux-tutor:/modelfiles/linux-tutor.Modelfile"
    "ce-powershell-tutor:/modelfiles/powershell-tutor.Modelfile"
    "ce-ansible-tutor:/modelfiles/ansible-tutor.Modelfile"
    "ce-terraform-tutor:/modelfiles/terraform-tutor.Modelfile"
    "ce-git-tutor:/modelfiles/git-tutor.Modelfile"
    "ce-crypto-pki-tutor:/modelfiles/crypto-pki-tutor.Modelfile"
    "ce-openshift-tutor:/modelfiles/openshift-tutor.Modelfile"
    "ce-vmware-tutor:/modelfiles/vmware-tutor.Modelfile"
    "ce-jenkins-tutor:/modelfiles/jenkins-tutor.Modelfile"
  )

  for pair in "${pairs[@]}"; do
    local name="${pair%%:*}"
    local path="${pair#*:}"
    echo "==> Building tutor profile '${name}' from '${base_model}' (ctx=${num_ctx}${num_thread:+, threads=${num_thread}})..."
    docker compose exec -T ollama sh -c "
      sed -e 's|^FROM .*|FROM ${base_model}|' -e 's|^PARAMETER num_ctx .*|PARAMETER num_ctx ${num_ctx}|' '${path}' > '/tmp/${name}.Modelfile'
      if [ -n '${num_thread}' ]; then
        printf '\nPARAMETER num_thread %s\n' '${num_thread}' >> '/tmp/${name}.Modelfile'
      fi
      ollama create '${name}' -f '/tmp/${name}.Modelfile'
      rm -f '/tmp/${name}.Modelfile'
    "
  done

  echo "==> Done. Tutor profiles are now available in Open WebUI's model selector."
  if docker compose ps --status running --services | grep -Fxq "open-webui"; then
    sync_webui_tutors
  fi
}

sync_webui_tutors() {
  if ! docker compose ps --status running --services | grep -Fxq "open-webui"; then
    echo "Error: Open WebUI container is not running. Start the stack first with:" >&2
    echo "  docker compose up -d" >&2
    exit 1
  fi
  echo "==> Syncing learning-module button names and example questions into Open WebUI..."
  docker compose exec -T open-webui python3 /scripts/sync-webui-tutors.py
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  catalog)
    print_catalog
    ;;
  list)
    require_ollama_running
    docker compose exec -T ollama ollama list
    ;;
  ps)
    require_ollama_running
    docker compose exec -T ollama ollama ps
    ;;
  install)
    if [ "$#" -lt 1 ]; then
      echo "Error: Specify at least one model name (e.g., qwen2.5-coder:7b)." >&2
      exit 1
    fi
    require_ollama_running
    for model in "$@"; do
      echo "==> Pulling ${model}..."
      docker compose exec -T ollama ollama pull "$model"
    done
    ;;
  install-ce-pack)
    require_ollama_running
    for model in "qwen2.5-coder:7b" "deepseek-r1:8b"; do
      echo "==> Pulling ${model}..."
      docker compose exec -T ollama ollama pull "$model"
    done
    echo "==> Computer Engineering add-on pack installed!"
    docker compose exec -T ollama ollama list
    ;;
  remove|rm)
    if [ "$#" -ne 1 ]; then
      echo "Error: Specify exactly one model name to remove." >&2
      exit 1
    fi
    require_ollama_running
    docker compose exec -T ollama ollama rm "$1"
    ;;
  build-tutors)
    build_tutors "${1:-}"
    ;;
  sync-ui)
    sync_webui_tutors
    ;;
  help|-h|--help)
    print_usage
    ;;
  *)
    echo "Unknown command: $cmd" >&2
    print_usage
    exit 1
    ;;
esac
