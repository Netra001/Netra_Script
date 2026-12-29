# Run as Administrator on WEB SERVER (10.206.5.160)
# Copy CoreIssue_RootCA.crt from CA machine to Web Server first
# Do NOT copy CoreIssue_RootCA.key

$caCertPath = "C:\stunnel\certs\CoreIssue_RootCA.crt"   # public cert only

# Verify this is a .crt not a .key
if ($caCertPath -like "*.key") {
    Write-Host "ERROR: Do NOT import the private key" -ForegroundColor Red
    exit 1
}

# Import into Trusted Root store
$cert  = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2
$cert.Import($caCertPath)

$store = New-Object System.Security.Cryptography.X509Certificates.X509Store(
    "Root", "LocalMachine")
$store.Open("ReadWrite")
$store.Add($cert)
$store.Close()

Write-Host "CA root cert imported to Trusted Root" -ForegroundColor Green
Write-Host "  Subject    : $($cert.Subject)"
Write-Host "  Thumbprint : $($cert.Thumbprint)"
Write-Host "  Has key    : $($cert.HasPrivateKey)"
# HasPrivateKey MUST be False for CA root import