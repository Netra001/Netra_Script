# ── Issue certs for multiple App Servers in one run ──

$openssl = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$caDir   = "C:\CACert"

if (-not (Test-Path $openssl)) {
    Write-Host "ERROR: OpenSSL not found at '$openssl'" -ForegroundColor Red
    exit 1
}

New-Item "$caDir\servers" -ItemType Directory -Force | Out-Null

# Locate OpenSSL config (fixes "can't open config file: /usr/local/ssl/openssl.cnf" on Windows)
$opensslBin  = Split-Path $openssl -Parent
$opensslRoot = Split-Path $opensslBin -Parent
$cnfCandidates = @(
    $env:OPENSSL_CONF,
    (Join-Path $opensslBin "openssl.cnf"),
    (Join-Path $opensslBin "cnf\openssl.cnf"),
    (Join-Path $opensslBin "openssl.cfg"),
    (Join-Path $opensslRoot "ssl\openssl.cnf"),
    (Join-Path $opensslRoot "openssl.cnf"),
    "C:\Program Files\Git\usr\ssl\openssl.cnf"
) | Where-Object { $_ -and (Test-Path $_) }

$opensslCnf = $cnfCandidates | Select-Object -First 1
$tempCnfCreated = $false
if (-not $opensslCnf) {
    $opensslCnf = "$caDir\servers\openssl_temp.cnf"
    Set-Content -Path $opensslCnf -Encoding Ascii -Value @"
[req]
distinguished_name = req_distinguished_name
prompt = no

[req_distinguished_name]
CN = localhost
"@
    $tempCnfCreated = $true
}
$env:OPENSSL_CONF = $opensslCnf

$caCrt = "$caDir\CoreIssue_RootCA.crt"
$caKey = "$caDir\CoreIssue_RootCA.key"
if (-not (Test-Path $caCrt) -or -not (Test-Path $caKey)) {
    Write-Host "ERROR: Root CA files not found in '$caDir' ($caCrt / $caKey)" -ForegroundColor Red
    if ($tempCnfCreated) { Remove-Item $opensslCnf -ErrorAction SilentlyContinue }
    exit 1
}

$serverIPs = @(
    "10.206.4.6"
    #"10.206.5.131",
    #"10.206.5.132"
    # add all 40 IPs here
)

$issuedCount = 0
$failedCount = 0

foreach ($ip in $serverIPs) {
    $name    = "appserver_$($ip.Replace('.','_'))"
    $keyFile = "$caDir\servers\$name.key"
    $csrFile = "$caDir\servers\$name.csr"
    $crtFile = "$caDir\servers\$name.crt"
    $extFile = "$caDir\servers\$name.ext"

    # Generate key
    $genOut = & $openssl genrsa -out $keyFile 2048 2>&1
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $keyFile) -or (Get-Item $keyFile).Length -eq 0) {
        Write-Host "[$ip] FAILED generating key: $($genOut -join ' ')" -ForegroundColor Red
        $failedCount++
        continue
    }

    # Generate CSR
    $reqOut = & $openssl req -new `
        -config $opensslCnf `
        -key    $keyFile `
        -out    $csrFile `
        -subj   "/CN=$ip/O=YourOrg" 2>&1
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $csrFile) -or (Get-Item $csrFile).Length -eq 0) {
        Write-Host "[$ip] FAILED generating CSR: $($reqOut -join ' ')" -ForegroundColor Red
        $failedCount++
        continue
    }

    # Write SAN extension file
    Set-Content -Path $extFile -Encoding Ascii -Value "subjectAltName=IP:$ip"

    # Sign with CA
    $srlFile = "$caDir\CoreIssue_RootCA.srl"
    $result = & $openssl x509 -req `
        -in            $csrFile `
        -CA            $caCrt `
        -CAkey         $caKey `
        -CAserial      $srlFile `
        -CAcreateserial `
        -out           $crtFile `
        -days          1825 `
        -extfile       $extFile 2>&1

    # Cleanup temp ext file
    Remove-Item $extFile -ErrorAction SilentlyContinue

    if ($LASTEXITCODE -eq 0 -and (Test-Path $crtFile) -and (Get-Item $crtFile).Length -gt 0) {
        Write-Host "[$ip] Cert issued OK -> $crtFile" -ForegroundColor Green
        $issuedCount++
    } else {
        Remove-Item $crtFile -ErrorAction SilentlyContinue
        Write-Host "[$ip] FAILED signing cert: $($result -join ' ')" -ForegroundColor Red
        $failedCount++
    }
}

if ($tempCnfCreated) {
    Remove-Item $opensslCnf -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "Issued: $issuedCount / $($serverIPs.Count) certs (Failed: $failedCount)" -ForegroundColor Cyan