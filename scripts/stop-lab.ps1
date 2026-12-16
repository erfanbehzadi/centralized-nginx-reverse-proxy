$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
docker compose -f lab/docker-compose.yml down
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose shutdown failed.' }
