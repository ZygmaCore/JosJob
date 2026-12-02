param()

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$overridePath = Join-Path $repoRoot 'envs/askai-local.compose.yml'
$credentialsPath = Join-Path $repoRoot 'envs/.dev.overrides.env'
if (-not (Test-Path -LiteralPath $overridePath) -or -not (Test-Path -LiteralPath $credentialsPath)) {
    throw 'Configure the ignored AskAI local overrides described in docs/api/askai.md first.'
}

$composeArgs = @(
    'compose', '--project-directory', $repoRoot,
    '--env-file', (Join-Path $repoRoot 'envs/.env'),
    '-f', (Join-Path $repoRoot 'docker-compose.fullstack.yml'),
    '-f', $overridePath
)
& docker @composeArgs up -d --no-build paradedb josjob_ragpdf josjob_fe josjob_be
if ($LASTEXITCODE -ne 0) { throw 'The local AskAI stack could not be started.' }

$apiReady = $false
$readyDeadline = [DateTime]::UtcNow.AddSeconds(30)
while (-not $apiReady -and [DateTime]::UtcNow -lt $readyDeadline) {
    try {
        $null = Invoke-WebRequest -Uri 'http://localhost:4000/api/jobs?page_size=1' -UseBasicParsing -TimeoutSec 2
        $apiReady = $true
    } catch {
        Start-Sleep -Milliseconds 500
    }
}
if (-not $apiReady) { throw 'The backend did not become ready within 30 seconds.' }

$webBundle = Join-Path $repoRoot 'apps/josjob_fe/build/web'
if (Test-Path -LiteralPath (Join-Path $webBundle 'index.html')) {
    $frontendId = & docker @composeArgs ps -q josjob_fe
    & docker cp (Join-Path $webBundle '.') "${frontendId}:/usr/share/nginx/html"
    if ($LASTEXITCODE -ne 0) { throw 'The current Flutter bundle could not be copied.' }
}

Write-Host 'AskAI: http://localhost:8081/askai?mode=career'
Write-Host 'API:   http://localhost:4000'
