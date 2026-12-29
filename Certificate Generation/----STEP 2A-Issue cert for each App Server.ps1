# ── STEP 2: Issue cert for each App Server ──
# Run once per server -- change IP each time

$serverIP  = "10.206.5.130"   # change per server
$certName  = "appserver_$($serverIP.Replace('.','_'))"
$openssl   = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$caDir     = "C:\CA"

# Create servers folder if not exists
New-Item "$caDir\servers" -ItemType Directory -Force | Out-Null

# Generate server private key
& $openssl genrsa -out "$caDir\servers\$certName.key" 2048
Write-Host "Key created" -ForegroundColor Green

# Generate CSR
& $openssl req -new `
    -key  "$caDir\servers\$certName.key" `
    -out  "$caDir\servers\$certName.csr" `
    -subj "/CN=$serverIP/O=YourOrg"
Write-Host "CSR created" -ForegroundColor Green

# ── FIX: Write SAN extension to a temp file ──────────────────
$extFile = "$caDir\servers\$certName.ext"
Set-Content -Path $extFile -Value "subjectAltName=IP:$serverIP"

# Sign with Internal CA using the ext file
$result = & $openssl x509 -req `
    -in            "$caDir\servers\$certName.csr" `
    -CA            "$caDir\CoreIssue_RootCA.crt" `
    -CAkey         "$caDir\CoreIssue_RootCA.key" `
    -CAcreateserial `
    -out           "$caDir\servers\$certName.crt" `
    -days          1825 `
    -extfile       $extFile 2>&1

Write-Host $result -ForegroundColor DarkGray

# Clean up temp ext file
Remove-Item $extFile -ErrorAction SilentlyContinue