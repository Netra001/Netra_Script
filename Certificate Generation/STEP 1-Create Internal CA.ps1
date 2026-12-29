# ── STEP 1: Create Internal CA (run ONCE on a secure machine) ──

$openssl = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$caDir   = "C:\CACert"

# Your custom filenames
$caKey   = "$caDir\CoreIssue_RootCA.key"   # <-- change this
$caCrt   = "$caDir\CoreIssue_RootCA.crt"   # <-- change this

# Create folder
New-Item $caDir -ItemType Directory -Force | Out-Null

# Step 1 — Generate CA private key
& $openssl genrsa -out $caKey 4096
Write-Host "CA key created: $caKey" -ForegroundColor Green

# Step 2 — Generate CA root certificate
& $openssl req -new -x509 `
    -key  $caKey `
    -out  $caCrt `
    -days 3650 `
    -subj "/CN=CoreIssue-Internal-CA/O=YourOrg/C=IN"

#$CertName = $CaCrt.Split('.')[0]

Write-Host "CA cert created: $caCrt" -ForegroundColor Green
Write-Host ($CaCrt.Split('.')[0] + ".key = private key (KEEP SECURE)") -ForegroundColor Red
Write-Host ($CaCrt.Split('.')[0] + ".crt = public root  (distribute to Web Server)") -ForegroundColor Yellow
