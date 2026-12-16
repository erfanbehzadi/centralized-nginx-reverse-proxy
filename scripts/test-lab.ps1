$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

$inventory = Get-Content 'inventory/lab.json' -Raw | ConvertFrom-Json
$failed = 0
foreach ($service in $inventory.services) {
    $domain = $service.domain
    $url = "https://${domain}:8443/health"
    $resolve = "${domain}:8443:127.0.0.1"
    $body = & curl.exe --silent --show-error --insecure --fail --resolve $resolve $url
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAIL  $domain" -ForegroundColor Red
        $failed++
        continue
    }
    try { $response = $body | ConvertFrom-Json }
    catch {
        Write-Host "FAIL  $domain - invalid JSON" -ForegroundColor Red
        $failed++
        continue
    }
    if ($response.service -ne $service.upstream.host -or $response.status -ne 'ok') {
        Write-Host "FAIL  $domain - unexpected backend" -ForegroundColor Red
        $failed++
    } else {
        Write-Host "PASS  $domain -> $($response.service)" -ForegroundColor Green
    }
}
if ($failed -gt 0) { throw "$failed route checks failed." }
Write-Host "All $($inventory.services.Count) routes passed." -ForegroundColor Green
