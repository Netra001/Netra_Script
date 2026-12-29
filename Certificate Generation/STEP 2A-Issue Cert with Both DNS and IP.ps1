$serverName = "appserver01.internal.corecard.com"
$serverIP   = "10.206.5.130"
$certName   = "appserver01"
$openssl    = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$caDir      = "C:\CACert"

New-Item "$caDir\servers" -ItemType Directory -Force | Out-Null

# Generate key
& $openssl genrsa `
    -out "$caDir\servers\$certName.key" 2048 2>$null

# Generate CSR with hostname as CN
& $openssl req -new `
    -key  "$caDir\servers\$certName.key" `
    -out  "$caDir\servers\$certName.csr" `
    -subj "/CN=$serverName/O=YourOrg" 2>$null

# SAN covers BOTH hostname AND IP
$extFile = "$caDir\servers\$certName.ext"
Set-Content -Path $extFile `
    -Value "subjectAltName=DNS:$serverName,IP:$serverIP"

# Sign with Internal CA
& $openssl x509 -req `
    -in            "$caDir\servers\$certName.csr" `
    -CA            "$caDir\CoreIssue_RootCA.crt" `
    -CAkey         "$caDir\CoreIssue_RootCA.key" `
    -CAcreateserial `
    -out           "$caDir\servers\$certName.crt" `
    -days          1825 `
    -extfile       $extFile 2>$null

Remove-Item $extFile -ErrorAction SilentlyContinue

# Verify both DNS and IP are in SAN
& $openssl x509 -in "$caDir\servers\$certName.crt" `
    -noout -ext subjectAltName 2>$null

# Expected:
# X509v3 Subject Alternative Name:
#     DNS:appserver01.internal.corecard.com
#     IP Address:10.206.5.130