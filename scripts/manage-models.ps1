param(
    [Parameter(Position = 0)]
    [string]$Command = "help",

    [Parameter(Position = 1, ValueFromRemainingArguments = $true)]
    [string[]]$Rest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Assert-OllamaRunning {
    $runningServices = @(& docker compose ps --status running --services 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not ($runningServices -contains "ollama")) {
        Write-Error @"
Ollama container is not running. Start the stack first with:
  docker compose up -d
"@
        exit 1
    }
}

function Show-Usage {
    @'
Usage: .\scripts\manage-models.ps1 <command> [args...]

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
  .\scripts\manage-models.ps1 catalog
  .\scripts\manage-models.ps1 install qwen2.5-coder:7b
  .\scripts\manage-models.ps1 install-ce-pack
  .\scripts\manage-models.ps1 build-tutors qwen2.5-coder:7b
  .\scripts\manage-models.ps1 sync-ui
  .\scripts\manage-models.ps1 remove deepseek-r1:8b
'@ | Write-Host
}

function Show-Catalog {
    @'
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
  .\scripts\manage-models.ps1 install <model-name>
Or install the recommended coding + reasoning add-on pack:
  .\scripts\manage-models.ps1 install-ce-pack
'@ | Write-Host
}

function Invoke-BuildTutors {
    param([string]$BaseModel)

    $NumCtx = ""
    $NumThread = ""
    $envFile = Join-Path $RootDir ".env"
    if (Test-Path $envFile) {
        foreach ($line in [System.IO.File]::ReadAllLines($envFile)) {
            if ([string]::IsNullOrWhiteSpace($BaseModel) -and $line.StartsWith("DEFAULT_MODEL=")) {
                $candidate = $line.Substring("DEFAULT_MODEL=".Length).Trim()
                if (-not [string]::IsNullOrWhiteSpace($candidate)) {
                    $BaseModel = $candidate
                }
            }
            elseif ($line.StartsWith("OLLAMA_CONTEXT_LENGTH=")) {
                $NumCtx = $line.Substring("OLLAMA_CONTEXT_LENGTH=".Length).Trim()
            }
            elseif ($line.StartsWith("OLLAMA_NUM_THREAD=")) {
                $NumThread = $line.Substring("OLLAMA_NUM_THREAD=".Length).Trim()
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($BaseModel)) {
        $BaseModel = "qwen2.5-coder:7b"
    }
    if ([string]::IsNullOrWhiteSpace($NumCtx)) {
        $NumCtx = "16384"
    }

    Assert-OllamaRunning

    Write-Host "==> Ensuring base model '$BaseModel' is available..."
    & docker compose exec -T ollama ollama pull $BaseModel
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $tutors = @(
        @{ Name = "ce-python-tutor"; Path = "/modelfiles/python-tutor.Modelfile" },
        @{ Name = "ce-kubernetes-tutor"; Path = "/modelfiles/kubernetes-tutor.Modelfile" },
        @{ Name = "ce-linux-tutor"; Path = "/modelfiles/linux-tutor.Modelfile" },
        @{ Name = "ce-powershell-tutor"; Path = "/modelfiles/powershell-tutor.Modelfile" },
        @{ Name = "ce-ansible-tutor"; Path = "/modelfiles/ansible-tutor.Modelfile" },
        @{ Name = "ce-terraform-tutor"; Path = "/modelfiles/terraform-tutor.Modelfile" },
        @{ Name = "ce-git-tutor"; Path = "/modelfiles/git-tutor.Modelfile" },
        @{ Name = "ce-crypto-pki-tutor"; Path = "/modelfiles/crypto-pki-tutor.Modelfile" },
        @{ Name = "ce-openshift-tutor"; Path = "/modelfiles/openshift-tutor.Modelfile" },
        @{ Name = "ce-vmware-tutor"; Path = "/modelfiles/vmware-tutor.Modelfile" },
        @{ Name = "ce-jenkins-tutor"; Path = "/modelfiles/jenkins-tutor.Modelfile" }
    )

    foreach ($tutor in $tutors) {
        $name = $tutor.Name
        $path = $tutor.Path
        Write-Host "==> Building tutor profile '$name' from '$BaseModel' (ctx=$NumCtx)..."
        $threadLine = if (-not [string]::IsNullOrWhiteSpace($NumThread)) { " && printf '\nPARAMETER num_thread $NumThread\n' >> '/tmp/$name.Modelfile'" } else { "" }
        $cmd = "sed -e 's|^FROM .*|FROM $BaseModel|' -e 's|^PARAMETER num_ctx .*|PARAMETER num_ctx $NumCtx|' '$path' > '/tmp/$name.Modelfile'$threadLine && ollama create '$name' -f '/tmp/$name.Modelfile' && rm -f '/tmp/$name.Modelfile'"
        & docker compose exec -T ollama sh -c $cmd
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }

    Write-Host "==> Done. Tutor profiles are now available in Open WebUI's model selector."
    $runningServices = @(& docker compose ps --status running --services 2>$null)
    if ($LASTEXITCODE -eq 0 -and ($runningServices -contains "open-webui")) {
        Invoke-SyncWebUiTutors
    }
}

function Invoke-SyncWebUiTutors {
    $runningServices = @(& docker compose ps --status running --services 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not ($runningServices -contains "open-webui")) {
        Write-Error @"
Open WebUI container is not running. Start the stack first with:
  docker compose up -d
"@
        exit 1
    }
    Write-Host "==> Syncing learning-module button names and example questions into Open WebUI..."
    & docker compose exec -T open-webui python3 /scripts/sync-webui-tutors.py
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

Push-Location $RootDir
try {
    switch ($Command.ToLowerInvariant()) {
        "catalog" {
            Show-Catalog
        }
        "list" {
            Assert-OllamaRunning
            & docker compose exec -T ollama ollama list
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        "ps" {
            Assert-OllamaRunning
            & docker compose exec -T ollama ollama ps
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        "install" {
            if ($null -eq $Rest -or $Rest.Count -lt 1) {
                Write-Error "Specify at least one model name (e.g., qwen2.5-coder:7b)."
                exit 1
            }
            Assert-OllamaRunning
            foreach ($model in $Rest) {
                Write-Host "==> Pulling $model..."
                & docker compose exec -T ollama ollama pull $model
                if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            }
        }
        "install-ce-pack" {
            Assert-OllamaRunning
            foreach ($model in @("qwen2.5-coder:7b", "deepseek-r1:8b")) {
                Write-Host "==> Pulling $model..."
                & docker compose exec -T ollama ollama pull $model
                if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            }
            Write-Host "==> Computer Engineering add-on pack installed!"
            & docker compose exec -T ollama ollama list
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        { $_ -eq "remove" -or $_ -eq "rm" } {
            if ($null -eq $Rest -or $Rest.Count -ne 1) {
                Write-Error "Specify exactly one model name to remove."
                exit 1
            }
            Assert-OllamaRunning
            & docker compose exec -T ollama ollama rm $Rest[0]
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        "build-tutors" {
            $base = if ($null -ne $Rest -and $Rest.Count -ge 1) { $Rest[0] } else { "" }
            Invoke-BuildTutors -BaseModel $base
        }
        "sync-ui" {
            Invoke-SyncWebUiTutors
        }
        { $_ -eq "help" -or $_ -eq "-h" -or $_ -eq "--help" } {
            Show-Usage
        }
        default {
            Write-Error "Unknown command: $Command"
            Show-Usage
            exit 1
        }
    }
}
finally {
    Pop-Location
}
