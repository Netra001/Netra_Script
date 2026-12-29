# Certificate validation

$caDir    = "C:\CACert"
$serverIP = "10.206.5.131"
$certName = "appserver_$($serverIP.Replace('.','_'))"
$openssl  = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$certFile = "$caDir\servers\$certName.crt"

# Step 1 -- confirm file exists
if (-not (Test-Path $certFile)) {
    Write-Host "ERROR: Cert file not found: $certFile" -ForegroundColor Red
    exit 1
}
Write-Host "Cert file found: $certFile" -ForegroundColor Green
Write-Host ""

# Step 2 -- get cert details (capture output correctly)
$certText = & $openssl x509 -in $certFile -noout -text 2>$null

# Step 3 -- filter relevant lines
Write-Host "=== Certificate Details ===" -ForegroundColor Cyan

$certText | ForEach-Object {
    if ($_ -match "Subject:|IP Address:|DNS:|Not After|Not Before|Issuer") {
        Write-Host $_.Trim() -ForegroundColor Yellow
    }
}