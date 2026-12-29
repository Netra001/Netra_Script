# Run on the CA machine
# Validates every .crt file in C:\CACert\servers\

$caDir    = "C:\CACert"
$openssl  = "C:\Program Files\OpenSSL-Win64\bin\openssl.exe"
$caRoot   = "$caDir\CoreIssue_RootCA.crt"
$certPath = "$caDir\servers"

# ── Pre-checks ────────────────────────────────────────────────
if (-not (Test-Path $caRoot)) {
    Write-Host "ERROR: CA root cert not found: $caRoot" -ForegroundColor Red
    exit 1
}
if (-not (Test-Path $certPath)) {
    Write-Host "ERROR: Servers folder not found: $certPath" -ForegroundColor Red
    exit 1
}

# ── Find all .crt files ───────────────────────────────────────
$certs = Get-ChildItem -Path $certPath -Filter "*.crt"

if ($certs.Count -eq 0) {
    Write-Host "No .crt files found in $certPath" -ForegroundColor Yellow
    exit 0
}

Write-Host "=================================================" -ForegroundColor Cyan
Write-Host "  CERTIFICATE VALIDATION REPORT" -ForegroundColor Cyan
Write-Host "  CA Root : $caRoot" -ForegroundColor Cyan
Write-Host "  Total   : $($certs.Count) certificates found" -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host ""

$pass    = 0
$fail    = 0
$expired = 0
$results = @()

foreach ($cert in $certs) {

    $row = [PSCustomObject]@{
        File    = $cert.Name
        Subject = ""
        SAN     = ""
        Expiry  = ""
        DaysLeft= 0
        CAVerify= ""
        Status  = ""
    }

    # ── Subject ───────────────────────────────────────────────
    $subj = & $openssl x509 -in $cert.FullName -noout -subject 2>$null
    $row.Subject = $subj -replace "subject=",""

    # ── SAN ───────────────────────────────────────────────────
    $san = & $openssl x509 -in $cert.FullName -noout -ext subjectAltName 2>$null |
        Where-Object { $_ -match "IP Address|DNS" }
    $row.SAN = ($san -join " ").Trim()

    # ── Expiry ────────────────────────────────────────────────
    $notAfterRaw = & $openssl x509 -in $cert.FullName -noout -enddate 2>$null
    $notAfterStr = ($notAfterRaw -replace "notAfter=","").Trim()
    $notAfterDate = [datetime]::ParseExact(
        $notAfterStr,
        "MMM  d HH:mm:ss yyyy 'GMT'",
        [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::AllowWhiteSpaces
    )
    $daysLeft     = ($notAfterDate - (Get-Date)).Days
    $row.Expiry   = $notAfterDate.ToString("yyyy-MM-dd")
    $row.DaysLeft = $daysLeft

    # ── CA Verify ─────────────────────────────────────────────
    $verify = & $openssl verify -CAfile $caRoot $cert.FullName 2>&1
    $row.CAVerify = if ($verify -match ": OK") { "OK" } else { "FAIL" }

    # ── Overall Status ────────────────────────────────────────
    if ($row.CAVerify -ne "OK") {
        $row.Status = "FAIL — not signed by CA"
        $fail++
    } elseif ($daysLeft -le 0) {
        $row.Status = "EXPIRED"
        $expired++
        $fail++
    } elseif ($daysLeft -le 90) {
        $row.Status = "EXPIRING SOON"
        $pass++
    } else {
        $row.Status = "PASS"
        $pass++
    }

    $results += $row
}

# ── Print per-cert results ────────────────────────────────────
foreach ($r in $results) {

    $color = switch ($r.Status) {
        "PASS"             { "Green"  }
        "EXPIRING SOON"    { "Yellow" }
        "EXPIRED"          { "Red"    }
        default            { "Red"    }
    }

    Write-Host "File     : $($r.File)" -ForegroundColor White
    Write-Host "Subject  : $($r.Subject)"
    Write-Host "SAN      : $($r.SAN)"
    Write-Host "Expires  : $($r.Expiry)  ($($r.DaysLeft) days left)"
    Write-Host "CA Check : $($r.CAVerify)"
    Write-Host "Status   : $($r.Status)" -ForegroundColor $color
    Write-Host "-------------------------------------------------"
}

# ── Summary ───────────────────────────────────────────────────
Write-Host ""
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host "  SUMMARY" -ForegroundColor Cyan
Write-Host "  Total checked : $($certs.Count)" -ForegroundColor White
Write-Host "  PASS          : $pass"    -ForegroundColor Green
Write-Host "  FAIL / EXPIRED: $fail"    -ForegroundColor $(if($fail -gt 0){"Red"}else{"Green"})
Write-Host "  Expired       : $expired" -ForegroundColor $(if($expired -gt 0){"Red"}else{"Green"})
Write-Host "=================================================" -ForegroundColor Cyan