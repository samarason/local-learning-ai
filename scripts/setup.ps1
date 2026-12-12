Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$EnvFile = Join-Path $RootDir ".env"
$ExampleFile = Join-Path $RootDir ".env.example"

function New-RandomSecret {
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    }
    finally {
        $rng.Dispose()
    }
    return (($bytes | ForEach-Object { $_.ToString("x2") }) -join "")
}

function Write-Utf8NoBomLf {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string[]]$Lines
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $content = ($Lines -join "`n") + "`n"
    [System.IO.File]::WriteAllText($Path, $content, $utf8NoBom)
}

function Set-EnvValue {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Value,
        [Parameter(Mandatory = $true)][string]$Path
    )
    $lines = [System.IO.File]::ReadAllLines($Path)
    $updated = $false
    $result = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        if ($line.StartsWith("$Key=")) {
            $result.Add("$Key=$Value")
            $updated = $true
        }
        else {
            $result.Add($line)
        }
    }
    if (-not $updated) {
        $result.Add("$Key=$Value")
    }
    Write-Utf8NoBomLf -Path $Path -Lines $result.ToArray()
}

function Get-EnvValue {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Default
    )
    if (-not (Test-Path $Path)) {
        return $Default
    }
    $val = $Default
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ($line.StartsWith("$Key=")) {
            $candidate = $line.Substring($Key.Length + 1).Trim()
            if (-not [string]::IsNullOrEmpty($candidate)) {
                $val = $candidate
            }
        }
    }
    return $val
}

Push-Location $RootDir
try {
    Write-Host "==> Checking Docker prerequisites..."

    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        Write-Error @"
Docker is not installed or not in PATH.
Install Docker Desktop on Windows via winget:
  winget install Docker.DockerDesktop
Or download it from: https://www.docker.com/products/docker-desktop/
"@
        exit 1
    }

    & docker compose version *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Error: 'docker compose' (v2) is not available. Please install or update Docker Desktop."
        exit 1
    }

    & docker info *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Error @"
Docker daemon is not running or cannot be reached.
Tip: Launch Docker Desktop and wait until the Docker engine is ready, then re-run .\scripts\setup.ps1.
"@
        exit 1
    }

    # Check Docker / WSL 2 VM memory allocation (important on a 20 GB RAM laptop)
    $memRaw = (& docker info --format "{{.MemTotal}}" 2>$null)
    [int64]$memBytes = 0
    if ($null -ne $memRaw -and [int64]::TryParse($memRaw.Trim(), [ref]$memBytes) -and $memBytes -gt 0) {
        $memGiB = [math]::Floor($memBytes / 1GB)
        if ($memGiB -lt 11) {
            Write-Warning ("Docker currently has ~{0} GiB of RAM available." -f $memGiB)
            Write-Warning "Running qwen3.5:9b + Open WebUI + SearXNG comfortably needs ~12-16 GB allocated to Docker."
            Write-Warning "Tip: On Windows with WSL 2, create or edit %UserProfile%\.wslconfig with:"
            Write-Warning "  [wsl2]"
            Write-Warning "  memory=16GB"
            Write-Warning "Then run 'wsl --shutdown' and restart Docker Desktop."
        }
    }

    if (-not (Test-Path $EnvFile)) {
        Write-Host "==> Creating .env from .env.example..."
        $exampleLines = [System.IO.File]::ReadAllLines($ExampleFile)
        Write-Utf8NoBomLf -Path $EnvFile -Lines $exampleLines
    }

    $currentSearxSecret = Get-EnvValue -Key "SEARXNG_SECRET" -Path $EnvFile -Default ""
    if ($currentSearxSecret -eq "replace-with-openssl-rand-hex-32" -or [string]::IsNullOrEmpty($currentSearxSecret)) {
        Write-Host "==> Generating random SEARXNG_SECRET..."
        Set-EnvValue -Key "SEARXNG_SECRET" -Value (New-RandomSecret) -Path $EnvFile
    }

    $currentWebUiSecret = Get-EnvValue -Key "WEBUI_SECRET_KEY" -Path $EnvFile -Default ""
    if ($currentWebUiSecret -eq "replace-with-openssl-rand-hex-32" -or [string]::IsNullOrEmpty($currentWebUiSecret)) {
        Write-Host "==> Generating random WEBUI_SECRET_KEY..."
        Set-EnvValue -Key "WEBUI_SECRET_KEY" -Value (New-RandomSecret) -Path $EnvFile
    }

    Write-Host "==> Starting Local Learning AI stack (Ollama, SearXNG, Open WebUI)..."
    & docker compose up -d
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Failed to start Docker Compose stack."
        exit $LASTEXITCODE
    }

    Write-Host "==> Syncing learning-module sidebar buttons & example questions into Open WebUI..."
    & docker compose exec -T open-webui python3 /scripts/sync-webui-tutors.py --wait 60
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Could not sync Open WebUI tutor presets yet. Run '.\scripts\manage-models.ps1 sync-ui' once Open WebUI finishes starting."
    }

    $webUiPort = Get-EnvValue -Key "WEBUI_PORT" -Path $EnvFile -Default "3000"
    $ollamaPort = Get-EnvValue -Key "OLLAMA_PORT" -Path $EnvFile -Default "11434"

    Write-Host ""
    Write-Host "Local Learning AI is starting!"
    Write-Host ""
    Write-Host ("  Open WebUI:  http://127.0.0.1:{0}" -f $webUiPort)
    Write-Host ("  Ollama API:  http://127.0.0.1:{0}" -f $ollamaPort)
    Write-Host ""
    Write-Host "First startup will pull the default model (qwen3.5:9b, ~6.6 GB) and"
    Write-Host "embedding model (nomic-embed-text, ~274 MB) automatically."
    Write-Host ""
    Write-Host "Track model download progress:"
    Write-Host "  docker compose logs -f ollama-init"
    Write-Host ""
    Write-Host "Install additional Computer Engineering models anytime:"
    Write-Host "  .\scripts\manage-models.ps1 catalog"
    Write-Host "  .\scripts\manage-models.ps1 install qwen2.5-coder:7b"
}
finally {
    Pop-Location
}
