$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Docker Desktop is required. Start Docker Desktop and retry.'
}
docker compose version | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose v2 is required.' }

New-Item -ItemType Directory -Force -Path 'lab/certs' | Out-Null
if (-not (Test-Path 'lab/certs/lab.crt') -or -not (Test-Path 'lab/certs/lab.key')) {
    Write-Host 'Generating a local-only self-signed certificate...'
    $certPath = (Resolve-Path 'lab/certs').Path
    docker run --rm -v "${certPath}:/certs" alpine:3.22 sh -c "apk add --no-cache openssl >/dev/null && openssl req -x509 -nodes -days 3650 -newkey rsa:2048 -keyout /certs/lab.key -out /certs/lab.crt -config /certs/openssl.cnf -extensions v3_req -subj '/CN=service01.lab.test'"
    if ($LASTEXITCODE -ne 0) { throw 'Certificate generation failed.' }
}

python scripts/generate.py --inventory inventory/lab.json --mode lab --output build/lab
if ($LASTEXITCODE -ne 0) { throw 'Nginx configuration generation failed.' }
docker compose -f lab/docker-compose.yml up --build -d
if ($LASTEXITCODE -ne 0) { throw 'Docker Compose startup failed.' }
Write-Host ''
Write-Host 'Lab started. HTTPS is exposed on https://<service-name>.lab.test:8443'
Write-Host 'Run .\scripts\test-lab.ps1 to verify all 20 routes.'
