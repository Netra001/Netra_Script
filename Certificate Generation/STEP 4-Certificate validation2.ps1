$caDir    = "C:\CACert"
$serverIP = "10.206.5.130"
$certName = "appserver_$($serverIP.Replace('.','_'))"
$openssl  = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$certFile = "$caDir\servers\$certName.crt"

Write-Host "=== Cert Validation ===" -ForegroundColor Cyan

# Subject
Write-Host "Subject:" -ForegroundColor Yellow
& $openssl x509 -in $certFile -noout -subject 2>$null

# Validity dates
Write-Host "Dates:" -ForegroundColor Yellow
& $openssl x509 -in $certFile -noout -dates 2>$null

# SAN (Subject Alternative Name)
Write-Host "SAN:" -ForegroundColor Yellow
& $openssl x509 -in $certFile -noout -ext subjectAltName 2>$null

# Issuer (should show your CA name)
Write-Host "Issuer:" -ForegroundColor Yellow
& $openssl x509 -in $certFile -noout -issuer 2>$null