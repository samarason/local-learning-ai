#!/bin/sh
set -eu

DEFAULT_MODEL="${DEFAULT_MODEL:-qwen2.5-coder:7b}"
EMBEDDING_MODEL="${EMBEDDING_MODEL:-nomic-embed-text}"
EXTRA_MODELS="${EXTRA_MODELS:-}"
CREATE_CE_TUTORS="${CREATE_CE_TUTORS:-true}"
OLLAMA_CONTEXT_LENGTH="${OLLAMA_CONTEXT_LENGTH:-16384}"
OLLAMA_NUM_THREAD="${OLLAMA_NUM_THREAD:-}"

model_exists() {
  target="$1"
  # Match either exact name or name:latest when no tag was specified
  if ollama list | awk 'NR>1 {print $1}' | grep -Fxq "$target"; then
    return 0
  fi
  case "$target" in
    *:*) return 1 ;;
    *) ollama list | awk 'NR>1 {print $1}' | grep -Fxq "${target}:latest" ;;
  esac
}

ensure_model() {
  model="$1"
  if [ -z "$model" ]; then
    return 0
  fi
  if model_exists "$model"; then
    echo "[ollama-init] Model already installed: ${model}"
  else
    echo "[ollama-init] Pulling model: ${model} ..."
    ollama pull "$model"
    echo "[ollama-init] Finished pulling: ${model}"
  fi
}

create_tutor_from_modelfile() {
  tutor_name="$1"
  modelfile_path="$2"

  if [ ! -f "$modelfile_path" ]; then
    echo "[ollama-init] Skipping ${tutor_name}: ${modelfile_path} not found."
    return 0
  fi

  if model_exists "$tutor_name"; then
    echo "[ollama-init] Tutor profile already exists: ${tutor_name}"
    return 0
  fi

  tmp_file="/tmp/${tutor_name}.Modelfile"
  # Point FROM to DEFAULT_MODEL and sync num_ctx / optional num_thread with .env
  sed \
    -e "s|^FROM .*|FROM ${DEFAULT_MODEL}|" \
    -e "s|^PARAMETER num_ctx .*|PARAMETER num_ctx ${OLLAMA_CONTEXT_LENGTH}|" \
    "$modelfile_path" > "$tmp_file"
  if [ -n "$OLLAMA_NUM_THREAD" ]; then
    printf '\nPARAMETER num_thread %s\n' "$OLLAMA_NUM_THREAD" >> "$tmp_file"
  fi
  echo "[ollama-init] Creating tutor profile: ${tutor_name} (base: ${DEFAULT_MODEL}, ctx: ${OLLAMA_CONTEXT_LENGTH}) ..."
  ollama create "$tutor_name" -f "$tmp_file"
  rm -f "$tmp_file"
}

echo "[ollama-init] Connected to Ollama at ${OLLAMA_HOST:-http://ollama:11434}"

ensure_model "$DEFAULT_MODEL"
ensure_model "$EMBEDDING_MODEL"

for extra in $EXTRA_MODELS; do
  ensure_model "$extra"
done

if [ "$CREATE_CE_TUTORS" = "true" ]; then
  create_tutor_from_modelfile "ce-python-tutor" "/modelfiles/python-tutor.Modelfile"
  create_tutor_from_modelfile "ce-kubernetes-tutor" "/modelfiles/kubernetes-tutor.Modelfile"
  create_tutor_from_modelfile "ce-linux-tutor" "/modelfiles/linux-tutor.Modelfile"
  create_tutor_from_modelfile "ce-powershell-tutor" "/modelfiles/powershell-tutor.Modelfile"
  create_tutor_from_modelfile "ce-ansible-tutor" "/modelfiles/ansible-tutor.Modelfile"
  create_tutor_from_modelfile "ce-terraform-tutor" "/modelfiles/terraform-tutor.Modelfile"
  create_tutor_from_modelfile "ce-git-tutor" "/modelfiles/git-tutor.Modelfile"
  create_tutor_from_modelfile "ce-crypto-pki-tutor" "/modelfiles/crypto-pki-tutor.Modelfile"
  create_tutor_from_modelfile "ce-openshift-tutor" "/modelfiles/openshift-tutor.Modelfile"
  create_tutor_from_modelfile "ce-vmware-tutor" "/modelfiles/vmware-tutor.Modelfile"
  create_tutor_from_modelfile "ce-jenkins-tutor" "/modelfiles/jenkins-tutor.Modelfile"
fi

echo "[ollama-init] Initialization complete. Installed models:"
ollama list
