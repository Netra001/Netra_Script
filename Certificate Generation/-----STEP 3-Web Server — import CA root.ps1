# ── STEP 3: Web Server — import CA root ONCE ──
# This single import trusts ALL 40 server certs

$cert  = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2
$cert.Import("C:\CA\ca.crt")
$store = New-Object System.Security.Cryptography.X509Certificates.X509Store(
    "Root","LocalMachine")
$store.Open("ReadWrite")
$store.Add($cert)
$store.Close()

Write-Host "CA root imported — all 40 servers now trusted" -ForegroundColor Green