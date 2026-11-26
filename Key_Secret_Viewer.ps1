<#
######################################################################################################################
# Key & Secret File Viewer - Graphical User Interface (GUI)
# DEVELOPED BY:: Netra Chettri
# Version 3.6 | User Name Column Display, Key Creation & Expiry Date Tracking, OpenPGP Packet Parser
# Developed by Netra Chettri
# Date:: 19-Nov-2026
######################################################################################################################

.SYNOPSIS
    Graphical User Interface (GUI) and CLI viewer for NON-PROD and PROD key and secret files.
    DEVELOPED BY:: Netra Chettri

.DESCRIPTION
    Scans the configured KEYS root (F:\DEVOPs\KEYS) and provides a Windows Forms GUI to:
      1. Select Environment (NON-PROD / PROD) and POD (POD1, POD2, POD4).
      2. Choose Category (Batch / FileSplitter) with optional Batch Server filtering (BAT1..BAT4).
      3. Select Utility Name from a clean dropdown populated directly from folder names.
      4. Filter by Key Type: Public Key, Private Key, Passphrase, or All Keys.
      5. Automatically detect and display OpenPGP / SSH Key IDs, Fingerprints, Algorithms, and User IDs.
      6. View complete secret values directly in a full-width monospace black editor with one-click clipboard copy.
      7. Copy Key ID, open containing folder in Windows Explorer, or export secret metadata to CSV.

    Pass -CLI parameter to run in interactive terminal mode instead of GUI.

.PARAMETER RootPath
    Path to the KEYS root directory. Default is 'F:\DEVOPs\KEYS'.

.PARAMETER CLI
    Switch parameter to run in console/CLI menu mode instead of GUI.
#>

[CmdletBinding()]
param(
    [string]$RootPath = 'F:\DEVOPs\KEYS',
    [switch]$CLI
)

$ErrorActionPreference = 'Stop'

# =====================================================================================================================
# SHARED CORE HELPERS
# =====================================================================================================================

$script:KeyInfoCache = @{}

function Get-KeyType {
    param([Parameter(Mandatory = $true)][System.IO.FileInfo]$File)

    $name = if ($File -and $File.Name) { [string]$File.Name.ToLower() } else { "" }

    # 1. Match by filename (check passphrase first because some filenames contain both 'private' and 'passphrase')
    if ($name -match 'passphrase') {
        return 'Passphrase'
    }
    if ($name -match 'private') {
        return 'Private Key'
    }
    if ($name -match 'public') {
        return 'Public Key'
    }

    # 2. Check content if filename is not explicit
    if ($File.Length -gt 0 -and $File.Length -lt 100KB) {
        try {
            $header = Get-Content -LiteralPath $File.FullName -TotalCount 5 -ErrorAction SilentlyContinue
            $headerStr = $header -join ' '
            if ($headerStr -match 'PRIVATE KEY') {
                return 'Private Key'
            }
            if ($headerStr -match 'PUBLIC KEY|ssh-rsa|ssh-ed25519') {
                return 'Public Key'
            }
        } catch {}
    }

    return 'Other'
}

function Get-KeyIdentifier {
    param([Parameter(Mandatory = $true)][System.IO.FileInfo]$File)

    if (-not $File -or -not (Test-Path -LiteralPath $File.FullName -PathType Leaf)) {
        return [PSCustomObject]@{ KeyId = "-"; ShortKeyId = ""; LongKeyId = ""; Fingerprint = ""; UserId = ""; Algorithm = ""; CreatedDate = "-"; ExpiryDate = "-"; Created = "-"; Expires = "-"; Details = "File not found" }
    }

    if ($File.Length -eq 0) {
        return [PSCustomObject]@{ KeyId = "-"; ShortKeyId = ""; LongKeyId = ""; Fingerprint = ""; UserId = ""; Algorithm = ""; CreatedDate = "-"; ExpiryDate = "-"; Created = "-"; Expires = "-"; Details = "File is 0 bytes" }
    }

    $nameLower = [string]$File.Name.ToLower()
    if ($nameLower -match 'passphrase') {
        return [PSCustomObject]@{ KeyId = "-"; ShortKeyId = ""; LongKeyId = ""; Fingerprint = ""; UserId = ""; Algorithm = ""; CreatedDate = "-"; ExpiryDate = "-"; Created = "-"; Expires = "-"; Details = "Passphrase Secret" }
    }

    # Fast in-memory cache check
    if (-not $script:KeyInfoCache) { $script:KeyInfoCache = @{} }
    $cacheKey = "$($File.FullName)|$($File.Length)|$($File.LastWriteTimeUtc.Ticks)"
    if ($script:KeyInfoCache.ContainsKey($cacheKey)) {
        return $script:KeyInfoCache[$cacheKey]
    }

    try {
        $rawText = [System.IO.File]::ReadAllText($File.FullName)
    }
    catch {
        $errRes = [PSCustomObject]@{ KeyId = "-"; ShortKeyId = ""; LongKeyId = ""; Fingerprint = ""; UserId = ""; Algorithm = ""; CreatedDate = "-"; ExpiryDate = "-"; Created = "-"; Expires = "-"; Details = $_.Exception.Message }
        return $errRes
    }

    if ([string]::IsNullOrWhiteSpace($rawText)) {
        $emptyRes = [PSCustomObject]@{ KeyId = "-"; ShortKeyId = ""; LongKeyId = ""; Fingerprint = ""; UserId = ""; Algorithm = ""; CreatedDate = "-"; ExpiryDate = "-"; Created = "-"; Expires = "-"; Details = "No text content" }
        $script:KeyInfoCache[$cacheKey] = $emptyRes
        return $emptyRes
    }

    # 1. OpenPGP Armored Key Blocks (Public, Private, or Secret Key)
    if ($rawText -match '-----BEGIN PGP (?:PUBLIC|PRIVATE|SECRET) KEY BLOCK-----') {
        try {
            $m = [regex]::Match($rawText, '(?s)-----BEGIN PGP.*?-----\r?\n(.*?)\r?\n(?:=([A-Za-z0-9+/]+))?\r?\n-----END PGP')
            if ($m.Success) {
                $rawB64 = $m.Groups[1].Value
                $lines = $rawB64 -split '\r?\n' | Where-Object { $_ -notmatch '^[A-Za-z]+:' -and $_.Trim() -ne '' }
                $b64 = $lines -join ''
                $bytes = [System.Convert]::FromBase64String($b64)

                # Parse packet header
                $b0 = [int]$bytes[0]
                $tag = 0
                $bodyOffset = 0
                if (($b0 -band 0x40) -eq 0) {
                    $tag = ($b0 -band 0x3F) -shr 2
                    $lType = $b0 -band 0x03
                    if ($lType -eq 0) { $bodyOffset = 2 }
                    elseif ($lType -eq 1) { $bodyOffset = 3 }
                    elseif ($lType -eq 2) { $bodyOffset = 5 }
                } else {
                    $tag = $b0 -band 0x3F
                    $l1 = [int]$bytes[1]
                    if ($l1 -lt 192) { $bodyOffset = 2 }
                    elseif ($l1 -lt 224) { $bodyOffset = 3 }
                    elseif ($l1 -eq 255) { $bodyOffset = 6 }
                }

                $version = [int]$bytes[$bodyOffset]
                if ($version -eq 4) {
                    $timeInt = ([int]$bytes[$bodyOffset + 1] -shl 24) -bor ([int]$bytes[$bodyOffset + 2] -shl 16) -bor ([int]$bytes[$bodyOffset + 3] -shl 8) -bor [int]$bytes[$bodyOffset + 4]
                    $createdDate = [DateTimeOffset]::FromUnixTimeSeconds($timeInt).DateTime.ToString("yyyy-MM-dd")
                    $algo = [int]$bytes[$bodyOffset + 5]
                    $algoName = switch ($algo) {
                        1 { "RSA" }
                        2 { "RSA-E" }
                        3 { "RSA-S" }
                        16 { "Elgamal" }
                        17 { "DSA" }
                        18 { "ECDH" }
                        19 { "ECDSA" }
                        22 { "EdDSA" }
                        default { "Algo-$algo" }
                    }

                    $curr = $bodyOffset + 6
                    $bitSize = 0

                    if ($algo -in 1, 2, 3) {
                        # RSA: 2 MPIs (n, e)
                        $nbits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                        $bitSize = $nbits
                        $nbytes = [Math]::Floor(($nbits + 7) / 8)
                        $curr += 2 + $nbytes
                        $ebits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                        $ebytes = [Math]::Floor(($ebits + 7) / 8)
                        $curr += 2 + $ebytes
                    }
                    elseif ($algo -eq 17) {
                        # DSA: 4 MPIs (p, q, g, y)
                        $pbits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                        $bitSize = $pbits
                        for ($k = 0; $k -lt 4; $k++) {
                            $bits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                            $curr += 2 + [Math]::Floor(($bits + 7) / 8)
                        }
                    }
                    elseif ($algo -eq 16) {
                        # Elgamal: 3 MPIs (p, g, y)
                        $pbits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                        $bitSize = $pbits
                        for ($k = 0; $k -lt 3; $k++) {
                            $bits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                            $curr += 2 + [Math]::Floor(($bits + 7) / 8)
                        }
                    }
                    elseif ($algo -in 18, 19, 22) {
                        $oidLen = [int]$bytes[$curr]
                        $curr += 1 + $oidLen
                        $pbits = ([int]$bytes[$curr] -shl 8) -bor [int]$bytes[$curr + 1]
                        $bitSize = $pbits
                        $curr += 2 + [Math]::Floor(($pbits + 7) / 8)
                    }

                    $pubLen = $curr - $bodyOffset
                    $hIn = New-Object byte[] (3 + $pubLen)
                    $hIn[0] = 0x99
                    $hIn[1] = [byte](([int]($pubLen -shr 8)) -band 0xFF)
                    $hIn[2] = [byte]($pubLen -band 0xFF)
                    [System.Buffer]::BlockCopy($bytes, $bodyOffset, $hIn, 3, $pubLen)

                    $sha1 = [System.Security.Cryptography.SHA1]::Create()
                    $fp = ($sha1.ComputeHash($hIn) | ForEach-Object { '{0:X2}' -f $_ }) -join ''
                    $keyId64 = $fp.Substring($fp.Length - 16)
                    # 8-character Key ID (exact format shown in Kleopatra, e.g. 87AFF305)
                    $shortId = $fp.Substring($fp.Length - 8)
                    $formattedFp = ($fp -split '(.{4})' | Where-Object { $_ }) -join ' '

                    # Scan remaining packets for User ID (Tag 13) and Signature Expiration Subpackets (Tag 2)
                    $ptr = 0
                    $userId = ""
                    $expiryDate = "Never"
                    while ($ptr -lt $bytes.Length) {
                        $pB0 = [int]$bytes[$ptr]
                        if (($pB0 -band 0x80) -eq 0) { break }
                        $pTag = 0
                        $pHead = 0
                        $pLen = 0
                        if (($pB0 -band 0x40) -eq 0) {
                            $pTag = ($pB0 -band 0x3F) -shr 2
                            $lt = $pB0 -band 0x03
                            if ($lt -eq 0) { $pLen = [int]$bytes[$ptr+1]; $pHead = 2 }
                            elseif ($lt -eq 1) { $pLen = ([int]$bytes[$ptr+1] -shl 8) -bor [int]$bytes[$ptr+2]; $pHead = 3 }
                            elseif ($lt -eq 2) { 
                                $pLen = ([int]$bytes[$ptr+1] -shl 24) -bor ([int]$bytes[$ptr+2] -shl 16) -bor ([int]$bytes[$ptr+3] -shl 8) -bor [int]$bytes[$ptr+4]
                                $pHead = 5 
                            } else { break }
                        } else {
                            $pTag = $pB0 -band 0x3F
                            $l1 = [int]$bytes[$ptr+1]
                            if ($l1 -lt 192) { $pLen = $l1; $pHead = 2 }
                            elseif ($l1 -lt 224) { $pLen = (($l1 - 192) -shl 8) + [int]$bytes[$ptr+2] + 192; $pHead = 3 }
                            elseif ($l1 -eq 255) {
                                $pLen = ([int]$bytes[$ptr+2] -shl 24) -bor ([int]$bytes[$ptr+3] -shl 16) -bor ([int]$bytes[$ptr+4] -shl 8) -bor [int]$bytes[$ptr+5]
                                $pHead = 6
                            } else { break }
                        }

                        if ($pTag -eq 13 -and [string]::IsNullOrEmpty($userId)) {
                            $uidBytes = New-Object byte[] $pLen
                            [System.Buffer]::BlockCopy($bytes, $ptr + $pHead, $uidBytes, 0, $pLen)
                            $userId = [System.Text.Encoding]::UTF8.GetString($uidBytes)
                        }
                        elseif ($pTag -eq 2) {
                            # Signature packet: inspect hashed subpackets for Subpacket Type 9 (Key Expiration Time)
                            $sigBody = $ptr + $pHead
                            $sigVer = [int]$bytes[$sigBody]
                            if ($sigVer -eq 4 -and ($sigBody + 6) -lt $bytes.Length) {
                                $hashedLen = ([int]$bytes[$sigBody + 4] -shl 8) -bor [int]$bytes[$sigBody + 5]
                                $sPtr = $sigBody + 6
                                $sEnd = [Math]::Min($sPtr + $hashedLen, $bytes.Length)
                                while ($sPtr -lt $sEnd) {
                                    $subLen = [int]$bytes[$sPtr]
                                    $subHead = 1
                                    if ($subLen -ge 192 -and $subLen -lt 255) {
                                        $subLen = (($subLen - 192) -shl 8) + [int]$bytes[$sPtr + 1] + 192
                                        $subHead = 2
                                    }
                                    elseif ($subLen -eq 255) {
                                        $subLen = ([int]$bytes[$sPtr + 1] -shl 24) -bor ([int]$bytes[$sPtr + 2] -shl 16) -bor ([int]$bytes[$sPtr + 3] -shl 8) -bor [int]$bytes[$sPtr + 4]
                                        $subHead = 5
                                    }
                                    if (($sPtr + $subHead) -ge $bytes.Length) { break }
                                    $subType = [int]$bytes[$sPtr + $subHead] -band 0x7F
                                    if ($subType -eq 9 -and $subLen -ge 5 -and ($sPtr + $subHead + 4) -lt $bytes.Length) {
                                        $vOffset = $sPtr + $subHead + 1
                                        $expSec = ([int64]$bytes[$vOffset] -shl 24) -bor ([int64]$bytes[$vOffset + 1] -shl 16) -bor ([int64]$bytes[$vOffset + 2] -shl 8) -bor [int64]$bytes[$vOffset + 3]
                                        if ($expSec -gt 0 -and $timeInt -gt 0) {
                                            $expiryDate = [DateTimeOffset]::FromUnixTimeSeconds($timeInt + $expSec).DateTime.ToString("yyyy-MM-dd")
                                        }
                                    }
                                    $sPtr += $subHead + $subLen
                                }
                            }
                        }
                        $ptr += $pHead + $pLen
                    }

                    $algStr = if ($bitSize -gt 0) { "$algoName $bitSize-bit" } else { $algoName }

                    $pgpResult = [PSCustomObject]@{
                        KeyId       = $shortId
                        ShortKeyId  = $shortId
                        LongKeyId   = $keyId64
                        Fingerprint = $formattedFp
                        UserId      = $userId
                        Algorithm   = $algStr
                        CreatedDate = $createdDate
                        ExpiryDate  = $expiryDate
                        Created     = $createdDate
                        Expires     = $expiryDate
                        Details     = "OpenPGP V4 $algStr | Created: $createdDate | Expires: $expiryDate"
                    }
                    $script:KeyInfoCache[$cacheKey] = $pgpResult
                    return $pgpResult
                }
            }
        }
        catch { }

        # GPG.exe fallback if pure parser did not succeed
        $gpgCmd = if (Get-Command gpg -ErrorAction SilentlyContinue) { "gpg" }
                  elseif (Test-Path 'C:\Program Files\GnuPG\bin\gpg.exe') { 'C:\Program Files\GnuPG\bin\gpg.exe' }
                  elseif (Test-Path 'C:\Program Files (x86)\GnuPG\bin\gpg.exe') { 'C:\Program Files (x86)\GnuPG\bin\gpg.exe' }
                  else { $null }

        if ($gpgCmd) {
            try {
                $gpgOut = & $gpgCmd --batch --no-tty --with-colons --show-keys $File.FullName 2>$null
                $colons = $gpgOut | Where-Object { $_ -match '^(?:pub|sec):' } | Select-Object -First 1
                if ($colons) {
                    $parts = $colons -split ':'
                    if ($parts.Count -gt 4 -and $parts[4]) {
                        $rawId = $parts[4]
                        $shortId = if ($rawId.Length -ge 8) { $rawId.Substring($rawId.Length - 8) } else { $rawId }
                        $createdSec = $parts[5]
                        $expireSec = $parts[6]
                        $createdDate = if ($createdSec -match '^\d+$') { [DateTimeOffset]::FromUnixTimeSeconds([int64]$createdSec).DateTime.ToString("yyyy-MM-dd") } else { "-" }
                        $expireDate = if ($expireSec -match '^\d+$') { [DateTimeOffset]::FromUnixTimeSeconds([int64]$expireSec).DateTime.ToString("yyyy-MM-dd") } elseif ($createdDate -ne "-") { "Never" } else { "-" }
                        $uidLine = $gpgOut | Where-Object { $_ -match '^uid:' } | Select-Object -First 1
                        $uName = if ($uidLine) { ($uidLine -split ':')[9] } else { "" }
                        $fprLine = $gpgOut | Where-Object { $_ -match '^fpr:' } | Select-Object -First 1
                        $rawFp = if ($fprLine) { ($fprLine -split ':')[9] } else { "" }
                        $formattedFp = if ($rawFp) { ($rawFp -split '(.{4})' | Where-Object { $_ }) -join ' ' } else { "" }
                        $bits = $parts[2]
                        $algoNum = $parts[3]
                        $algoName = switch ($algoNum) { 1 { "RSA" } 17 { "DSA" } 16 { "Elgamal" } 18 { "ECDH" } 19 { "ECDSA" } 22 { "EdDSA" } default { "OpenPGP" } }
                        $algStr = if ($bits) { "$algoName $bits-bit" } else { $algoName }

                        $gpgRes = [PSCustomObject]@{
                            KeyId       = $shortId
                            ShortKeyId  = $shortId
                            LongKeyId   = $rawId
                            Fingerprint = $formattedFp
                            UserId      = $uName
                            Algorithm   = $algStr
                            CreatedDate = $createdDate
                            ExpiryDate  = $expireDate
                            Created     = $createdDate
                            Expires     = $expireDate
                            Details     = "OpenPGP Key | Created: $createdDate | Expires: $expireDate"
                        }
                        $script:KeyInfoCache[$cacheKey] = $gpgRes
                        return $gpgRes
                    }
                }
            } catch { }
        }
    }

    # 2. X.509 Certificates (BEGIN CERTIFICATE)
    if ($rawText -match '-----BEGIN CERTIFICATE-----') {
        try {
            $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($File.FullName)
            $cDate = $cert.NotBefore.ToString("yyyy-MM-dd")
            $eDate = $cert.NotAfter.ToString("yyyy-MM-dd")
            $ser = [string]$cert.SerialNumber
            $shortSer = if ($ser.Length -ge 8) { $ser.Substring($ser.Length - 8).ToUpper() } else { $ser.ToUpper() }
            $certRes = [PSCustomObject]@{
                KeyId       = $shortSer
                ShortKeyId  = $shortSer
                LongKeyId   = $ser
                Fingerprint = $cert.Thumbprint
                UserId      = $cert.Subject
                Algorithm   = "X.509 $($cert.SignatureAlgorithm.FriendlyName)"
                CreatedDate = $cDate
                ExpiryDate  = $eDate
                Created     = $cDate
                Expires     = $eDate
                Details     = "X.509 Certificate | Valid: $cDate to $eDate"
            }
            $script:KeyInfoCache[$cacheKey] = $certRes
            return $certRes
        } catch { }
    }

    # 3. PuTTY PPK Private Keys
    if ($rawText -match 'PuTTY-User-Key-File') {
        $comment = ($rawText -split '\r?\n' | Where-Object { $_ -match '^Comment:\s*(.+)$' } | Select-Object -First 1) -replace '^Comment:\s*', ''
        $kType = ($rawText -split '\r?\n' | Where-Object { $_ -match '^PuTTY-User-Key-File-\d+:\s*(.+)$' } | Select-Object -First 1) -replace '^PuTTY-User-Key-File-\d+:\s*', ''
        $puttyRes = [PSCustomObject]@{
            KeyId       = "-"
            ShortKeyId  = ""
            LongKeyId   = ""
            Fingerprint = ""
            UserId      = $comment
            Algorithm   = "PuTTY $kType"
            CreatedDate = "-"
            ExpiryDate  = "-"
            Created     = "-"
            Expires     = "-"
            Details     = "PuTTY Key: $comment"
        }
        $script:KeyInfoCache[$cacheKey] = $puttyRes
        return $puttyRes
    }

    # 4. OpenSSH Public Key (e.g. ssh-rsa AAAAB3... user@host)
    if ($rawText -match '^(?:ssh-(?:rsa|ed25519|dss)|ecdsa-sha2-[a-z0-9]+)\s+([A-Za-z0-9+/=]+)(?:\s+(.+))?$') {
        $sshParts = ($rawText.Trim() -split '\s+', 3)
        $comment = if ($sshParts.Count -ge 3) { $sshParts[2] } else { "" }
        $b64 = $sshParts[1]
        $fpSha = ""
        try {
            $bytes = [Convert]::FromBase64String($b64)
            $sha256 = [System.Security.Cryptography.SHA256]::Create()
            $fpSha = "SHA256:" + [Convert]::ToBase64String($sha256.ComputeHash($bytes)).TrimEnd('=')
        } catch { }
        $sshRes = [PSCustomObject]@{
            KeyId       = "-"
            ShortKeyId  = ""
            LongKeyId   = ""
            Fingerprint = $fpSha
            UserId      = $comment
            Algorithm   = $sshParts[0]
            CreatedDate = "-"
            ExpiryDate  = "-"
            Created     = "-"
            Expires     = "-"
            Details     = "SSH Key $fpSha"
        }
        $script:KeyInfoCache[$cacheKey] = $sshRes
        return $sshRes
    }

    # 5. OpenSSL RSA PEM Private Key
    if ($rawText -match '-----BEGIN (?:RSA )?PRIVATE KEY-----') {
        $pemRes = [PSCustomObject]@{
            KeyId       = "-"
            ShortKeyId  = ""
            LongKeyId   = ""
            Fingerprint = ""
            UserId      = ""
            Algorithm   = "RSA PEM"
            CreatedDate = "-"
            ExpiryDate  = "-"
            Created     = "-"
            Expires     = "-"
            Details     = "OpenSSL PEM Private Key"
        }
        $script:KeyInfoCache[$cacheKey] = $pemRes
        return $pemRes
    }

    $fallbackRes = [PSCustomObject]@{
        KeyId       = "-"
        ShortKeyId  = ""
        LongKeyId   = ""
        Fingerprint = ""
        UserId      = ""
        Algorithm   = ""
        CreatedDate = "-"
        ExpiryDate  = "-"
        Created     = "-"
        Expires     = "-"
        Details     = "Unrecognized key format"
    }
    $script:KeyInfoCache[$cacheKey] = $fallbackRes
    return $fallbackRes
}

# =====================================================================================================================
# CLI INTERACTIVE MENU MODE (Triggered with -CLI switch)
# =====================================================================================================================

function Read-MenuChoice {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [Parameter(Mandatory = $true)][array]$Items,
        [switch]$AllowBack
    )

    while ($true) {
        Write-Host ''
        Write-Host $Prompt -ForegroundColor Cyan

        for ($i = 0; $i -lt $Items.Count; $i++) {
            Write-Host ("  {0}. {1}" -f ($i + 1), $Items[$i])
        }

        if ($AllowBack) {
            Write-Host '  0. Back'
        }

        $answer = Read-Host 'Enter your choice'

        if ($AllowBack -and $answer -eq '0') {
            return $null
        }

        $number = 0
        if ([int]::TryParse($answer, [ref]$number) -and
            $number -ge 1 -and $number -le $Items.Count) {
            return $Items[$number - 1]
        }

        Write-Host 'Invalid selection. Please try again.' -ForegroundColor Yellow
    }
}

function Show-SecretFilesCLI {
    param(
        [Parameter(Mandatory = $true)][string]$FolderPath,
        [Parameter(Mandatory = $true)][string]$Category,
        [string]$UtilityName,
        [string]$KeyTypeFilter = 'All'
    )

    $files = @(Get-ChildItem -LiteralPath $FolderPath -File -Recurse | Sort-Object FullName)

    if ($files.Count -eq 0) {
        Write-Host "No secret files found under: $FolderPath" -ForegroundColor Yellow
        return
    }

    $matchedItems = @()
    foreach ($file in $files) {
        $kType = Get-KeyType -File $file
        if ($KeyTypeFilter -eq 'All' -or $KeyTypeFilter -eq 'All Keys') {
            $matchedItems += [PSCustomObject]@{ File = $file; KeyType = $kType }
        }
        elseif ($KeyTypeFilter -eq 'Public Key' -and $kType -eq 'Public Key') {
            $matchedItems += [PSCustomObject]@{ File = $file; KeyType = $kType }
        }
        elseif ($KeyTypeFilter -eq 'Private Key' -and $kType -eq 'Private Key') {
            $matchedItems += [PSCustomObject]@{ File = $file; KeyType = $kType }
        }
        elseif ($KeyTypeFilter -eq 'Passphrase' -and $kType -eq 'Passphrase') {
            $matchedItems += [PSCustomObject]@{ File = $file; KeyType = $kType }
        }
    }

    $targetLabel = if ($UtilityName -and $UtilityName -notmatch 'All Utilities') { $UtilityName } else { Split-Path $FolderPath -Leaf }

    if ($matchedItems.Count -eq 0) {
        Write-Host ''
        Write-Host "No $KeyTypeFilter file(s) found for: $targetLabel" -ForegroundColor Yellow
        return
    }

    Write-Host ''
    Write-Host '================ SECRET DETAILS ================' -ForegroundColor Green

    foreach ($item in $matchedItems) {
        $file = $item.File
        $kType = $item.KeyType

        $uName = if ($UtilityName -and $UtilityName -notmatch 'All Utilities') {
            $UtilityName
        } else {
            $parent = $file.Directory.Name
            $grandParent = $file.Directory.Parent.Name
            if ($grandParent -match '^BAT\d+$') {
                "$parent [$grandParent]"
            } else {
                $parent
            }
        }

        $secretName = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
        $keyInfo = Get-KeyIdentifier -File $file

        Write-Host ''
        Write-Host "Utility Name : $uName" -ForegroundColor Cyan
        Write-Host "Key Type     : $kType" -ForegroundColor Yellow
        Write-Host "Secret Name  : $secretName" -ForegroundColor White
        if ($keyInfo.KeyId -and $keyInfo.KeyId -ne "-") {
            Write-Host "Key ID       : $($keyInfo.KeyId)" -ForegroundColor Magenta
        }
        if ($keyInfo.UserId) {
            Write-Host "User Name    : $($keyInfo.UserId)" -ForegroundColor Green
        }
        if ($keyInfo.CreatedDate -and $keyInfo.CreatedDate -ne "-") {
            Write-Host "Created Date : $($keyInfo.CreatedDate)" -ForegroundColor DarkGreen
        }
        if ($keyInfo.ExpiryDate -and $keyInfo.ExpiryDate -ne "-") {
            $expColor = if ($keyInfo.ExpiryDate -eq 'Never') { "DarkGreen" } else { "DarkYellow" }
            Write-Host "Expiry Date  : $($keyInfo.ExpiryDate)" -ForegroundColor $expColor
        }
        if ($keyInfo.Algorithm) {
            Write-Host "Algorithm    : $($keyInfo.Algorithm)" -ForegroundColor DarkCyan
        }
        if ($keyInfo.Fingerprint) {
            Write-Host "Fingerprint  : $($keyInfo.Fingerprint)" -ForegroundColor DarkGray
        }
        Write-Host "File Name    : $($file.Name)" -ForegroundColor DarkGray

        if ($file.Length -eq 0) {
            Write-Host 'Secret Value : [EMPTY FILE - no value present]' -ForegroundColor Yellow
            Write-Host '------------------------------------------------'
            continue
        }

        try {
            $value = Get-Content -LiteralPath $file.FullName -Raw
            if ([string]::IsNullOrWhiteSpace($value)) {
                Write-Host 'Secret Value : [FILE CONTAINS NO TEXT]' -ForegroundColor Yellow
            }
            else {
                Write-Host 'Secret Value :' -ForegroundColor White
                Write-Host ([string]$value).TrimEnd() -ForegroundColor Gray
            }
        }
        catch {
            Write-Host "Unable to read file: $($_.Exception.Message)" -ForegroundColor Red
        }

        Write-Host '------------------------------------------------'
    }
}

function Invoke-CLIMenu {
    param([string]$RootPath)

    if (-not (Test-Path -LiteralPath $RootPath -PathType Container)) {
        Write-Host "KEYS root folder was not found: $RootPath" -ForegroundColor Red
        Write-Host 'Update the RootPath parameter at the top of the script or run it with -RootPath.'
        Read-Host 'Press Enter to exit'
        return
    }

    Write-Host ''
    Write-Host '===========================================================' -ForegroundColor Cyan
    Write-Host '                 KEY / SECRET FILE VIEWER                  ' -ForegroundColor Green
    Write-Host '               Developed by: Netra Chettri                 ' -ForegroundColor Yellow
    Write-Host "  Root: $RootPath" -ForegroundColor DarkGray
    Write-Host '  Values will be displayed securely in this PowerShell window' -ForegroundColor DarkGray
    Write-Host '===========================================================' -ForegroundColor Cyan

    $environments = @('NON-PROD', 'PROD')

    while ($true) {
        $environment = Read-MenuChoice -Prompt 'SELECT ENVIRONMENT' -Items $environments
        $environmentPath = Join-Path $RootPath $environment

        if (-not (Test-Path -LiteralPath $environmentPath -PathType Container)) {
            Write-Host "Environment folder not found: $environmentPath" -ForegroundColor Yellow
            continue
        }

        $pods = @(Get-ChildItem -LiteralPath $environmentPath -Directory |
            Where-Object { $_.Name -match '^POD\d+$' } |
            Sort-Object Name)

        if ($pods.Count -eq 0) {
            Write-Host "No POD folders found under $environmentPath" -ForegroundColor Yellow
            continue
        }

        $podNames = @($pods | ForEach-Object { $_.Name })

        while ($true) {
            $pod = Read-MenuChoice -Prompt "SELECT POD ($environment)" -Items $podNames -AllowBack
            if ($null -eq $pod) { break }

            $podPath = Join-Path $environmentPath $pod
            $categories = @('Batch', 'FileSplitter')

            while ($true) {
                $category = Read-MenuChoice -Prompt "SELECT CATEGORY ($environment\$pod)" -Items $categories -AllowBack
                if ($null -eq $category) { break }

                $categoryPath = Join-Path $podPath $category

                if (-not (Test-Path -LiteralPath $categoryPath -PathType Container)) {
                    Write-Host "Folder not found: $categoryPath" -ForegroundColor Yellow
                    continue
                }

                if ($category -eq 'Batch') {
                    # Batch discovery
                    $batFolders = @(Get-ChildItem -LiteralPath $categoryPath -Directory | Where-Object { $_.Name -match '^BAT\d+$' } | Sort-Object Name)
                    $utilList = @()
                    foreach ($bat in $batFolders) {
                        $childUtils = @(Get-ChildItem -LiteralPath $bat.FullName -Directory | Sort-Object Name)
                        foreach ($u in $childUtils) {
                            $utilList += [PSCustomObject]@{
                                DisplayName = "$($u.Name)  [$($bat.Name)]"
                                UtilityName = $u.Name
                                FullPath    = $u.FullName
                            }
                        }
                    }

                    $menuItems = @($utilList | ForEach-Object { $_.DisplayName }) + @('[ALL UTILITIES]')
                    while ($true) {
                        $choice = Read-MenuChoice -Prompt "SELECT UTILITY ($environment\$pod\Batch)" -Items $menuItems -AllowBack
                        if ($null -eq $choice) { break }

                        $keyOptions = @('Public Key', 'Private Key', 'Passphrase', 'All (Public, Private & Passphrase)')
                        while ($true) {
                            $kChoice = Read-MenuChoice -Prompt "SELECT KEY TYPE ($environment\$pod\Batch -> $choice)" -Items $keyOptions -AllowBack
                            if ($null -eq $kChoice) { break }

                            $filter = switch ($kChoice) {
                                'Public Key'  { 'Public Key' }
                                'Private Key' { 'Private Key' }
                                'Passphrase'  { 'Passphrase' }
                                default       { 'All' }
                            }

                            if ($choice -eq '[ALL UTILITIES]') {
                                Show-SecretFilesCLI -FolderPath $categoryPath -Category 'Batch' -UtilityName 'All Utilities' -KeyTypeFilter $filter
                            }
                            else {
                                $matched = $utilList | Where-Object { $_.DisplayName -eq $choice } | Select-Object -First 1
                                Show-SecretFilesCLI -FolderPath $matched.FullPath -Category 'Batch' -UtilityName $matched.UtilityName -KeyTypeFilter $filter
                            }
                            Write-Host ''
                            Read-Host 'Press Enter to continue...' | Out-Null
                        }
                    }
                }
                else {
                    # FileSplitter discovery
                    $utilities = @(Get-ChildItem -LiteralPath $categoryPath -Directory | Sort-Object Name)
                    $utilityNames = @($utilities | ForEach-Object { $_.Name }) + @('[ALL UTILITIES]')

                    while ($true) {
                        $uChoice = Read-MenuChoice -Prompt "SELECT UTILITY ($environment\$pod\FileSplitter)" -Items $utilityNames -AllowBack
                        if ($null -eq $uChoice) { break }

                        $keyOptions = @('Public Key', 'Private Key', 'Passphrase', 'All (Public, Private & Passphrase)')
                        while ($true) {
                            $kChoice = Read-MenuChoice -Prompt "SELECT KEY TYPE ($environment\$pod\FileSplitter -> $uChoice)" -Items $keyOptions -AllowBack
                            if ($null -eq $kChoice) { break }

                            $filter = switch ($kChoice) {
                                'Public Key'  { 'Public Key' }
                                'Private Key' { 'Private Key' }
                                'Passphrase'  { 'Passphrase' }
                                default       { 'All' }
                            }

                            if ($uChoice -eq '[ALL UTILITIES]') {
                                Show-SecretFilesCLI -FolderPath $categoryPath -Category 'FileSplitter' -UtilityName 'All Utilities' -KeyTypeFilter $filter
                            }
                            else {
                                $uFolder = Join-Path $categoryPath $uChoice
                                Show-SecretFilesCLI -FolderPath $uFolder -Category 'FileSplitter' -UtilityName $uChoice -KeyTypeFilter $filter
                            }
                            Write-Host ''
                            Read-Host 'Press Enter to continue...' | Out-Null
                        }
                    }
                }
            }
        }
    }
}

# =====================================================================================================================
# FULL GRAPHICAL USER INTERFACE (WinForms GUI)
# =====================================================================================================================

function Invoke-GUI {
    param([string]$InitialRootPath)

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    try { [System.Windows.Forms.Application]::EnableVisualStyles() } catch { }

    # Script-scope state
    $script:RootPath = $InitialRootPath
    $script:UtilityFolderMap = @{}
    $script:CurrentSecrets = @()
    $script:SelectedSecretRawValue = ""
    $script:SelectedSecretType = ""

    # -----------------------------------------------------------------------------------------------------------------
    # Main Window
    # -----------------------------------------------------------------------------------------------------------------
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Key & Secret File Viewer - Developed by Netra Chettri"
    $form.Size = New-Object System.Drawing.Size(1260, 860)
    $form.MinimumSize = New-Object System.Drawing.Size(1100, 720)
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
    $form.BackColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
    $form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

    # -----------------------------------------------------------------------------------------------------------------
    # Top Header Banner
    # -----------------------------------------------------------------------------------------------------------------
    $pnlHeader = New-Object System.Windows.Forms.Panel
    $pnlHeader.Dock = [System.Windows.Forms.DockStyle]::Top
    $pnlHeader.Height = 72
    $pnlHeader.BackColor = [System.Drawing.Color]::FromArgb(43, 87, 154) # Steel Navy
    $form.Controls.Add($pnlHeader)

    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "Key & Secret File Viewer"
    $lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
    $lblTitle.ForeColor = [System.Drawing.Color]::White
    $lblTitle.AutoSize = $true
    $lblTitle.Location = New-Object System.Drawing.Point(18, 12)
    $pnlHeader.Controls.Add($lblTitle)

    $lblSubtitle = New-Object System.Windows.Forms.Label
    $lblSubtitle.Text = "Developed by Netra Chettri"
    $lblSubtitle.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $lblSubtitle.ForeColor = [System.Drawing.Color]::FromArgb(220, 235, 255)
    $lblSubtitle.AutoSize = $true
    $lblSubtitle.Location = New-Object System.Drawing.Point(20, 42)
    $pnlHeader.Controls.Add($lblSubtitle)

    # Right side: Root folder indicator and browse button
    $pnlRootBox = New-Object System.Windows.Forms.Panel
    $pnlRootBox.Dock = [System.Windows.Forms.DockStyle]::Right
    $pnlRootBox.Width = 470
    $pnlRootBox.BackColor = [System.Drawing.Color]::Transparent
    $pnlHeader.Controls.Add($pnlRootBox)

    $lblRootHdr = New-Object System.Windows.Forms.Label
    $lblRootHdr.Text = "KEYS Root Directory:"
    $lblRootHdr.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Regular)
    $lblRootHdr.ForeColor = [System.Drawing.Color]::FromArgb(220, 235, 255)
    $lblRootHdr.Location = New-Object System.Drawing.Point(10, 14)
    $lblRootHdr.AutoSize = $true
    $pnlRootBox.Controls.Add($lblRootHdr)

    $txtRootPath = New-Object System.Windows.Forms.TextBox
    $txtRootPath.Text = $script:RootPath
    $txtRootPath.ReadOnly = $true
    $txtRootPath.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $txtRootPath.Location = New-Object System.Drawing.Point(10, 36)
    $txtRootPath.Size = New-Object System.Drawing.Size(360, 23)
    $txtRootPath.BackColor = [System.Drawing.Color]::FromArgb(255, 255, 255)
    $pnlRootBox.Controls.Add($txtRootPath)

    $btnBrowseRoot = New-Object System.Windows.Forms.Button
    $btnBrowseRoot.Text = "Browse..."
    $btnBrowseRoot.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $btnBrowseRoot.Location = New-Object System.Drawing.Point(376, 35)
    $btnBrowseRoot.Size = New-Object System.Drawing.Size(80, 25)
    $btnBrowseRoot.BackColor = [System.Drawing.Color]::FromArgb(235, 240, 248)
    $btnBrowseRoot.FlatStyle = [System.Windows.Forms.FlatStyle]::System
    $pnlRootBox.Controls.Add($btnBrowseRoot)

    # -----------------------------------------------------------------------------------------------------------------
    # Status Bar
    # -----------------------------------------------------------------------------------------------------------------
    $statusStrip = New-Object System.Windows.Forms.StatusStrip
    $statusStrip.BackColor = [System.Drawing.Color]::FromArgb(230, 235, 245)
    $form.Controls.Add($statusStrip)

    $lblStatusText = New-Object System.Windows.Forms.ToolStripStatusLabel
    $lblStatusText.Text = "Ready"
    $lblStatusText.Spring = $true
    $lblStatusText.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $statusStrip.Items.Add($lblStatusText) | Out-Null

    $lblStatusCredit = New-Object System.Windows.Forms.ToolStripStatusLabel
    $lblStatusCredit.Text = "Developed by Netra Chettri"
    $lblStatusCredit.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblStatusCredit.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $statusStrip.Items.Add($lblStatusCredit) | Out-Null

    # -----------------------------------------------------------------------------------------------------------------
    # Main Content Area: Robust TableLayoutPanel (Guarantees Left Panel NEVER Overlaps Right Panel)
    # -----------------------------------------------------------------------------------------------------------------
    $tblMain = New-Object System.Windows.Forms.TableLayoutPanel
    $tblMain.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tblMain.ColumnCount = 2
    $tblMain.RowCount = 1
    $tblMain.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Absolute, 395))) | Out-Null
    $tblMain.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
    $tblMain.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100))) | Out-Null
    $tblMain.Padding = New-Object System.Windows.Forms.Padding(8)
    $form.Controls.Add($tblMain)
    $pnlHeader.SendToBack()

    # Left Column Container
    $pnlLeft = New-Object System.Windows.Forms.Panel
    $pnlLeft.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tblMain.Controls.Add($pnlLeft, 0, 0)

    # Right Column Container (Grid + Secret Viewer)
    $pnlRight = New-Object System.Windows.Forms.Panel
    $pnlRight.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tblMain.Controls.Add($pnlRight, 1, 0)

    # -----------------------------------------------------------------------------------------------------------------
    # LEFT PANEL - GROUP 1: SCOPE & CATEGORY
    # -----------------------------------------------------------------------------------------------------------------
    $grpScope = New-Object System.Windows.Forms.GroupBox
    $grpScope.Text = " 1. Scope && Category "
    $grpScope.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $grpScope.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $grpScope.Location = New-Object System.Drawing.Point(4, 4)
    $grpScope.Size = New-Object System.Drawing.Size(382, 145)
    $pnlLeft.Controls.Add($grpScope)

    # Row 1: Environment & POD
    $lblEnv = New-Object System.Windows.Forms.Label
    $lblEnv.Text = "Environment:"
    $lblEnv.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblEnv.ForeColor = [System.Drawing.Color]::Black
    $lblEnv.Location = New-Object System.Drawing.Point(12, 25)
    $lblEnv.Size = New-Object System.Drawing.Size(85, 20)
    $grpScope.Controls.Add($lblEnv)

    $cmbEnv = New-Object System.Windows.Forms.ComboBox
    $cmbEnv.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $cmbEnv.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $cmbEnv.Location = New-Object System.Drawing.Point(100, 22)
    $cmbEnv.Size = New-Object System.Drawing.Size(105, 24)
    $grpScope.Controls.Add($cmbEnv)

    $lblPod = New-Object System.Windows.Forms.Label
    $lblPod.Text = "POD:"
    $lblPod.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblPod.ForeColor = [System.Drawing.Color]::Black
    $lblPod.Location = New-Object System.Drawing.Point(218, 25)
    $lblPod.Size = New-Object System.Drawing.Size(40, 20)
    $grpScope.Controls.Add($lblPod)

    $cmbPod = New-Object System.Windows.Forms.ComboBox
    $cmbPod.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $cmbPod.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $cmbPod.Location = New-Object System.Drawing.Point(262, 22)
    $cmbPod.Size = New-Object System.Drawing.Size(108, 24)
    $grpScope.Controls.Add($cmbPod)

    # Row 2: Category Radio Buttons
    $lblCat = New-Object System.Windows.Forms.Label
    $lblCat.Text = "Category:"
    $lblCat.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblCat.ForeColor = [System.Drawing.Color]::Black
    $lblCat.Location = New-Object System.Drawing.Point(12, 62)
    $lblCat.Size = New-Object System.Drawing.Size(85, 20)
    $grpScope.Controls.Add($lblCat)

    $rbBatch = New-Object System.Windows.Forms.RadioButton
    $rbBatch.Text = "Batch"
    $rbBatch.Checked = $true
    $rbBatch.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $rbBatch.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $rbBatch.Location = New-Object System.Drawing.Point(100, 59)
    $rbBatch.Size = New-Object System.Drawing.Size(85, 24)
    $grpScope.Controls.Add($rbBatch)

    $rbFileSplitter = New-Object System.Windows.Forms.RadioButton
    $rbFileSplitter.Text = "FileSplitter"
    $rbFileSplitter.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $rbFileSplitter.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $rbFileSplitter.Location = New-Object System.Drawing.Point(195, 59)
    $rbFileSplitter.Size = New-Object System.Drawing.Size(120, 24)
    $grpScope.Controls.Add($rbFileSplitter)

    # Row 3: Batch Server Filter
    $lblServer = New-Object System.Windows.Forms.Label
    $lblServer.Text = "Batch Server:"
    $lblServer.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblServer.ForeColor = [System.Drawing.Color]::Black
    $lblServer.Location = New-Object System.Drawing.Point(12, 103)
    $lblServer.Size = New-Object System.Drawing.Size(85, 20)
    $grpScope.Controls.Add($lblServer)

    $cmbServer = New-Object System.Windows.Forms.ComboBox
    $cmbServer.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $cmbServer.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $cmbServer.Location = New-Object System.Drawing.Point(100, 100)
    $cmbServer.Size = New-Object System.Drawing.Size(270, 24)
    $grpScope.Controls.Add($cmbServer)

    # -----------------------------------------------------------------------------------------------------------------
    # LEFT PANEL - GROUP 2: SELECT UTILITY (DROPDOWN)
    # -----------------------------------------------------------------------------------------------------------------
    $grpUtility = New-Object System.Windows.Forms.GroupBox
    $grpUtility.Text = " 2. Select Utility "
    $grpUtility.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $grpUtility.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $grpUtility.Location = New-Object System.Drawing.Point(4, 155)
    $grpUtility.Size = New-Object System.Drawing.Size(382, 105)
    $pnlLeft.Controls.Add($grpUtility)

    $lblSelectUtil = New-Object System.Windows.Forms.Label
    $lblSelectUtil.Text = "Utility Name (from folder):"
    $lblSelectUtil.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblSelectUtil.ForeColor = [System.Drawing.Color]::Black
    $lblSelectUtil.Location = New-Object System.Drawing.Point(12, 24)
    $lblSelectUtil.Size = New-Object System.Drawing.Size(250, 20)
    $grpUtility.Controls.Add($lblSelectUtil)

    # Dropdown for utility names (pure folder names)
    $cmbUtility = New-Object System.Windows.Forms.ComboBox
    $cmbUtility.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $cmbUtility.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $cmbUtility.Location = New-Object System.Drawing.Point(12, 46)
    $cmbUtility.Size = New-Object System.Drawing.Size(358, 26)
    $grpUtility.Controls.Add($cmbUtility)

    $lblUtilCount = New-Object System.Windows.Forms.Label
    $lblUtilCount.Text = "Utilities available: 0"
    $lblUtilCount.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $lblUtilCount.ForeColor = [System.Drawing.Color]::DarkGray
    $lblUtilCount.Location = New-Object System.Drawing.Point(12, 77)
    $lblUtilCount.Size = New-Object System.Drawing.Size(358, 18)
    $grpUtility.Controls.Add($lblUtilCount)

    # -----------------------------------------------------------------------------------------------------------------
    # LEFT PANEL - GROUP 3: KEY TYPE FILTER
    # -----------------------------------------------------------------------------------------------------------------
    $grpKeyType = New-Object System.Windows.Forms.GroupBox
    $grpKeyType.Text = " 3. Key Type Filter "
    $grpKeyType.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $grpKeyType.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $grpKeyType.Location = New-Object System.Drawing.Point(4, 267)
    $grpKeyType.Size = New-Object System.Drawing.Size(382, 105)
    $pnlLeft.Controls.Add($grpKeyType)

    $rbKeyAll = New-Object System.Windows.Forms.RadioButton
    $rbKeyAll.Text = "All Keys"
    $rbKeyAll.Checked = $true
    $rbKeyAll.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $rbKeyAll.Location = New-Object System.Drawing.Point(14, 26)
    $rbKeyAll.Size = New-Object System.Drawing.Size(95, 24)
    $grpKeyType.Controls.Add($rbKeyAll)

    $rbKeyPublic = New-Object System.Windows.Forms.RadioButton
    $rbKeyPublic.Text = "Public Key"
    $rbKeyPublic.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $rbKeyPublic.Location = New-Object System.Drawing.Point(120, 26)
    $rbKeyPublic.Size = New-Object System.Drawing.Size(105, 24)
    $grpKeyType.Controls.Add($rbKeyPublic)

    $rbKeyPrivate = New-Object System.Windows.Forms.RadioButton
    $rbKeyPrivate.Text = "Private Key"
    $rbKeyPrivate.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $rbKeyPrivate.Location = New-Object System.Drawing.Point(240, 26)
    $rbKeyPrivate.Size = New-Object System.Drawing.Size(125, 24)
    $grpKeyType.Controls.Add($rbKeyPrivate)

    $rbKeyPassphrase = New-Object System.Windows.Forms.RadioButton
    $rbKeyPassphrase.Text = "Passphrase"
    $rbKeyPassphrase.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $rbKeyPassphrase.Location = New-Object System.Drawing.Point(14, 60)
    $rbKeyPassphrase.Size = New-Object System.Drawing.Size(130, 24)
    $grpKeyType.Controls.Add($rbKeyPassphrase)

    # -----------------------------------------------------------------------------------------------------------------
    # LEFT PANEL - GROUP 4: SELECTION SUMMARY
    # -----------------------------------------------------------------------------------------------------------------
    $grpSummary = New-Object System.Windows.Forms.GroupBox
    $grpSummary.Text = " Selection Summary "
    $grpSummary.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $grpSummary.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $grpSummary.Location = New-Object System.Drawing.Point(4, 380)
    $grpSummary.Size = New-Object System.Drawing.Size(382, 175)
    $pnlLeft.Controls.Add($grpSummary)

    $lblSummaryEnvPod = New-Object System.Windows.Forms.Label
    $lblSummaryEnvPod.Text = "Scope: -"
    $lblSummaryEnvPod.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblSummaryEnvPod.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $lblSummaryEnvPod.Location = New-Object System.Drawing.Point(14, 25)
    $lblSummaryEnvPod.Size = New-Object System.Drawing.Size(356, 20)
    $grpSummary.Controls.Add($lblSummaryEnvPod)

    $lblSummaryUtil = New-Object System.Windows.Forms.Label
    $lblSummaryUtil.Text = "Active Utility: -"
    $lblSummaryUtil.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $lblSummaryUtil.ForeColor = [System.Drawing.Color]::Black
    $lblSummaryUtil.Location = New-Object System.Drawing.Point(14, 50)
    $lblSummaryUtil.Size = New-Object System.Drawing.Size(356, 36)
    $grpSummary.Controls.Add($lblSummaryUtil)

    $lblSummaryKeyCount = New-Object System.Windows.Forms.Label
    $lblSummaryKeyCount.Text = "Matching Keys: 0"
    $lblSummaryKeyCount.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lblSummaryKeyCount.ForeColor = [System.Drawing.Color]::FromArgb(39, 174, 96)
    $lblSummaryKeyCount.Location = New-Object System.Drawing.Point(14, 92)
    $lblSummaryKeyCount.Size = New-Object System.Drawing.Size(356, 20)
    $grpSummary.Controls.Add($lblSummaryKeyCount)

    $btnOpenUtilFolder = New-Object System.Windows.Forms.Button
    $btnOpenUtilFolder.Text = "Open Utility Folder"
    $btnOpenUtilFolder.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $btnOpenUtilFolder.Location = New-Object System.Drawing.Point(14, 124)
    $btnOpenUtilFolder.Size = New-Object System.Drawing.Size(160, 30)
    $btnOpenUtilFolder.BackColor = [System.Drawing.Color]::FromArgb(235, 240, 248)
    $btnOpenUtilFolder.FlatStyle = [System.Windows.Forms.FlatStyle]::System
    $grpSummary.Controls.Add($btnOpenUtilFolder)

    # -----------------------------------------------------------------------------------------------------------------
    # RIGHT PANEL: 2-ROW TABLELAYOUT (Top: Secrets Table, Bottom: Complete Black Viewer)
    # -----------------------------------------------------------------------------------------------------------------
    $tblRight = New-Object System.Windows.Forms.TableLayoutPanel
    $tblRight.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tblRight.ColumnCount = 1
    $tblRight.RowCount = 2
    $tblRight.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 50))) | Out-Null
    $tblRight.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 50))) | Out-Null
    $pnlRight.Controls.Add($tblRight)

    # RIGHT PANEL - TOP: SECRET FILES GRID GROUP
    $grpSecrets = New-Object System.Windows.Forms.GroupBox
    $grpSecrets.Text = " Discovered Key && Secret Files "
    $grpSecrets.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $grpSecrets.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $grpSecrets.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tblRight.Controls.Add($grpSecrets, 0, 0)

    # Grid Toolbar
    $pnlGridToolbar = New-Object System.Windows.Forms.Panel
    $pnlGridToolbar.Dock = [System.Windows.Forms.DockStyle]::Top
    $pnlGridToolbar.Height = 36
    $pnlGridToolbar.Padding = New-Object System.Windows.Forms.Padding(8, 4, 8, 4)
    $grpSecrets.Controls.Add($pnlGridToolbar)

    $lblGridSearch = New-Object System.Windows.Forms.Label
    $lblGridSearch.Text = "Search Secrets:"
    $lblGridSearch.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $lblGridSearch.ForeColor = [System.Drawing.Color]::Black
    $lblGridSearch.Dock = [System.Windows.Forms.DockStyle]::Left
    $lblGridSearch.Width = 100
    $lblGridSearch.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pnlGridToolbar.Controls.Add($lblGridSearch)

    $txtSearchSecrets = New-Object System.Windows.Forms.TextBox
    $txtSearchSecrets.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $txtSearchSecrets.Width = 230
    $txtSearchSecrets.Dock = [System.Windows.Forms.DockStyle]::Left
    $pnlGridToolbar.Controls.Add($txtSearchSecrets)

    $btnExportCsv = New-Object System.Windows.Forms.Button
    $btnExportCsv.Text = "Export Key List (CSV)"
    $btnExportCsv.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $btnExportCsv.Dock = [System.Windows.Forms.DockStyle]::Right
    $btnExportCsv.Width = 150
    $btnExportCsv.BackColor = [System.Drawing.Color]::FromArgb(240, 244, 250)
    $btnExportCsv.FlatStyle = [System.Windows.Forms.FlatStyle]::System
    $pnlGridToolbar.Controls.Add($btnExportCsv)

    $lblGridCount = New-Object System.Windows.Forms.Label
    $lblGridCount.Text = "Keys Found: 0"
    $lblGridCount.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $lblGridCount.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $lblGridCount.Dock = [System.Windows.Forms.DockStyle]::Right
    $lblGridCount.Width = 140
    $lblGridCount.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
    $pnlGridToolbar.Controls.Add($lblGridCount)

    # DataGridView for secrets (ALL COLUMNS VISIBLE, ZERO CUT OFF)
    $dgvSecrets = New-Object System.Windows.Forms.DataGridView
    $dgvSecrets.Dock = [System.Windows.Forms.DockStyle]::Fill
    $dgvSecrets.BackgroundColor = [System.Drawing.Color]::White
    $dgvSecrets.BorderStyle = [System.Windows.Forms.BorderStyle]::Fixed3D
    $dgvSecrets.RowHeadersVisible = $false
    $dgvSecrets.AllowUserToAddRows = $false
    $dgvSecrets.AllowUserToDeleteRows = $false
    $dgvSecrets.AllowUserToResizeRows = $false
    $dgvSecrets.ReadOnly = $true
    $dgvSecrets.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $dgvSecrets.MultiSelect = $false
    $dgvSecrets.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $dgvSecrets.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(248, 250, 253)
    $dgvSecrets.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $dgvSecrets.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $dgvSecrets.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(235, 240, 248)
    $dgvSecrets.ColumnHeadersDefaultCellStyle.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $dgvSecrets.ColumnHeadersDefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(235, 240, 248)
    $dgvSecrets.ColumnHeadersDefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $dgvSecrets.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $dgvSecrets.ColumnHeadersHeight = 30
    $dgvSecrets.EnableHeadersVisualStyles = $false

    $dgvSecrets.ScrollBars = [System.Windows.Forms.ScrollBars]::Both

    # Columns: Cleanly budgeted across the table so all columns are visible
    $colType = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colType.Name = "KeyType"; $colType.HeaderText = "Key Type"; $colType.Width = 90
    $dgvSecrets.Columns.Add($colType) | Out-Null

    $colKeyId = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colKeyId.Name = "KeyId"; $colKeyId.HeaderText = "Key ID"; $colKeyId.Width = 95
    $colKeyId.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
    $dgvSecrets.Columns.Add($colKeyId) | Out-Null

    $colUser = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colUser.Name = "UserName"; $colUser.HeaderText = "User Name"; $colUser.Width = 230
    $colUser.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
    $dgvSecrets.Columns.Add($colUser) | Out-Null

    $colCreated = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colCreated.Name = "CreatedDate"; $colCreated.HeaderText = "Created Date"; $colCreated.Width = 95
    $colCreated.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
    $dgvSecrets.Columns.Add($colCreated) | Out-Null

    $colExpiry = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colExpiry.Name = "ExpiryDate"; $colExpiry.HeaderText = "Expiry Date"; $colExpiry.Width = 95
    $colExpiry.DefaultCellStyle.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
    $dgvSecrets.Columns.Add($colExpiry) | Out-Null

    $colUtil = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colUtil.Name = "Utility"; $colUtil.HeaderText = "Utility Name"; $colUtil.Width = 140
    $dgvSecrets.Columns.Add($colUtil) | Out-Null

    $colSecret = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colSecret.Name = "SecretName"; $colSecret.HeaderText = "Secret Name"; $colSecret.Width = 170
    $colSecret.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $dgvSecrets.Columns.Add($colSecret) | Out-Null

    $colServer = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colServer.Name = "Server"; $colServer.HeaderText = "Server"; $colServer.Width = 55
    $dgvSecrets.Columns.Add($colServer) | Out-Null

    $colFile = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colFile.Name = "FileName"; $colFile.HeaderText = "File Name"; $colFile.Width = 210
    $dgvSecrets.Columns.Add($colFile) | Out-Null

    $colSize = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    $colSize.Name = "Size"; $colSize.HeaderText = "Size"; $colSize.Width = 60
    $dgvSecrets.Columns.Add($colSize) | Out-Null

    # Guarantee all column headers share identical background & never turn highlight-blue on selection
    foreach ($col in $dgvSecrets.Columns) {
        $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
        $col.HeaderCell.Style.BackColor = [System.Drawing.Color]::FromArgb(235, 240, 248)
        $col.HeaderCell.Style.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
        $col.HeaderCell.Style.SelectionBackColor = [System.Drawing.Color]::FromArgb(235, 240, 248)
        $col.HeaderCell.Style.SelectionForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    }

    # Context Menu for right-clicking secrets in DataGridView
    $ctxSecrets = New-Object System.Windows.Forms.ContextMenuStrip
    $itemCopyKeyId = $ctxSecrets.Items.Add("Copy Key ID")
    $itemCopyUserName = $ctxSecrets.Items.Add("Copy User Name")
    $itemCopySecret = $ctxSecrets.Items.Add("Copy Secret Value")
    $ctxSecrets.Items.Add("-") | Out-Null
    $itemCopyFilePath = $ctxSecrets.Items.Add("Copy File Path")
    $itemOpenFolder = $ctxSecrets.Items.Add("Open Containing Folder")
    $dgvSecrets.ContextMenuStrip = $ctxSecrets

    $grpSecrets.Controls.Add($dgvSecrets)
    $pnlGridToolbar.SendToBack()

    # -----------------------------------------------------------------------------------------------------------------
    # RIGHT PANEL - BOTTOM: COMPLETE SECRET VALUE PREVIEW (BLACK SCREEN)
    # -----------------------------------------------------------------------------------------------------------------
    $grpPreview = New-Object System.Windows.Forms.GroupBox
    $grpPreview.Text = " Secret Value Preview && File Content "
    $grpPreview.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $grpPreview.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
    $grpPreview.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tblRight.Controls.Add($grpPreview, 0, 1)

    # Preview Toolbar
    $pnlPreviewToolbar = New-Object System.Windows.Forms.Panel
    $pnlPreviewToolbar.Dock = [System.Windows.Forms.DockStyle]::Top
    $pnlPreviewToolbar.Height = 36
    $pnlPreviewToolbar.Padding = New-Object System.Windows.Forms.Padding(8, 4, 8, 4)
    $grpPreview.Controls.Add($pnlPreviewToolbar)

    $btnCopySecret = New-Object System.Windows.Forms.Button
    $btnCopySecret.Text = "Copy Secret Value"
    $btnCopySecret.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
    $btnCopySecret.Dock = [System.Windows.Forms.DockStyle]::Right
    $btnCopySecret.Width = 150
    $btnCopySecret.BackColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $btnCopySecret.ForeColor = [System.Drawing.Color]::White
    $btnCopySecret.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnCopySecret.FlatAppearance.BorderSize = 0
    $pnlPreviewToolbar.Controls.Add($btnCopySecret)

    $btnCopyKeyId = New-Object System.Windows.Forms.Button
    $btnCopyKeyId.Text = "Copy Key ID"
    $btnCopyKeyId.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
    $btnCopyKeyId.Dock = [System.Windows.Forms.DockStyle]::Right
    $btnCopyKeyId.Width = 115
    $btnCopyKeyId.BackColor = [System.Drawing.Color]::FromArgb(90, 45, 130)
    $btnCopyKeyId.ForeColor = [System.Drawing.Color]::White
    $btnCopyKeyId.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnCopyKeyId.FlatAppearance.BorderSize = 0
    $pnlPreviewToolbar.Controls.Add($btnCopyKeyId)

    $btnOpenFolder = New-Object System.Windows.Forms.Button
    $btnOpenFolder.Text = "Open Folder"
    $btnOpenFolder.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
    $btnOpenFolder.Dock = [System.Windows.Forms.DockStyle]::Right
    $btnOpenFolder.Width = 100
    $btnOpenFolder.BackColor = [System.Drawing.Color]::FromArgb(240, 244, 250)
    $btnOpenFolder.FlatStyle = [System.Windows.Forms.FlatStyle]::System
    $pnlPreviewToolbar.Controls.Add($btnOpenFolder)

    # Note: Unchecked by default so user always sees the complete value directly in the black screen!
    $chkMaskSecret = New-Object System.Windows.Forms.CheckBox
    $chkMaskSecret.Text = "Mask Sensitive Content"
    $chkMaskSecret.Checked = $false
    $chkMaskSecret.Font = New-Object System.Drawing.Font("Segoe UI", 8.75)
    $chkMaskSecret.ForeColor = [System.Drawing.Color]::FromArgb(180, 80, 20)
    $chkMaskSecret.Dock = [System.Windows.Forms.DockStyle]::Right
    $chkMaskSecret.Width = 175
    $pnlPreviewToolbar.Controls.Add($chkMaskSecret)

    $lblPreviewInfo = New-Object System.Windows.Forms.Label
    $lblPreviewInfo.Text = "Select a secret file above to inspect its value"
    $lblPreviewInfo.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $lblPreviewInfo.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
    $lblPreviewInfo.Dock = [System.Windows.Forms.DockStyle]::Fill
    $lblPreviewInfo.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pnlPreviewToolbar.Controls.Add($lblPreviewInfo)

    # Sub-bar for file path
    $pnlFilePath = New-Object System.Windows.Forms.Panel
    $pnlFilePath.Dock = [System.Windows.Forms.DockStyle]::Top
    $pnlFilePath.Height = 22
    $pnlFilePath.Padding = New-Object System.Windows.Forms.Padding(8, 0, 8, 2)
    $grpPreview.Controls.Add($pnlFilePath)

    $lblFilePath = New-Object System.Windows.Forms.Label
    $lblFilePath.Text = ""
    $lblFilePath.Font = New-Object System.Drawing.Font("Segoe UI", 8)
    $lblFilePath.ForeColor = [System.Drawing.Color]::Gray
    $lblFilePath.Dock = [System.Windows.Forms.DockStyle]::Fill
    $lblFilePath.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $pnlFilePath.Controls.Add($lblFilePath)

    # Complete Secret Value Viewer (Black Screen)
    $txtSecretPreview = New-Object System.Windows.Forms.TextBox
    $txtSecretPreview.Dock = [System.Windows.Forms.DockStyle]::Fill
    $txtSecretPreview.Multiline = $true
    $txtSecretPreview.ReadOnly = $true
    $txtSecretPreview.ScrollBars = [System.Windows.Forms.ScrollBars]::Both
    $txtSecretPreview.WordWrap = $false
    $txtSecretPreview.Font = New-Object System.Drawing.Font("Consolas", 10)
    $txtSecretPreview.BackColor = [System.Drawing.Color]::FromArgb(20, 20, 20)
    $txtSecretPreview.ForeColor = [System.Drawing.Color]::FromArgb(235, 235, 235)
    $grpPreview.Controls.Add($txtSecretPreview)
    $pnlFilePath.SendToBack()
    $pnlPreviewToolbar.SendToBack()

    # -----------------------------------------------------------------------------------------------------------------
    # GUI DATA LOGIC & EVENT HANDLERS
    # -----------------------------------------------------------------------------------------------------------------

    $UpdateSecretPreview = {
        try {
            if ([string]::IsNullOrWhiteSpace([string]$script:SelectedSecretRawValue)) {
                $txtSecretPreview.Text = "[NO SECRET FILE SELECTED]"
                $txtSecretPreview.ForeColor = [System.Drawing.Color]::DarkGray
                return
            }

            $txtSecretPreview.ForeColor = [System.Drawing.Color]::FromArgb(235, 235, 235)

            # Show complete unmasked value by default, mask only if user explicitly checks the box
            if ($chkMaskSecret.Checked -and ($script:SelectedSecretType -eq 'Passphrase' -or $script:SelectedSecretType -eq 'Private Key')) {
                $rawVal = [string]$script:SelectedSecretRawValue
                $charCount = if ($rawVal) { $rawVal.Trim().Length } else { 0 }
                $maskDots = "*" * [Math]::Min(40, [Math]::Max(12, $charCount))
                $txtSecretPreview.Text = "[MASKED SENSITIVE VALUE - Length: $charCount characters]`r`n" +
                                         "$maskDots`r`n`r`n" +
                                         "Note: Sensitive content is masked for privacy.`r`n" +
                                         "- Click 'Copy Secret Value' to copy the true value to clipboard.`r`n" +
                                         "- Or uncheck 'Mask Sensitive Content' above to reveal plain text."
            }
            else {
                $txtSecretPreview.Text = [string]$script:SelectedSecretRawValue
            }
            $txtSecretPreview.SelectionStart = 0
            $txtSecretPreview.SelectionLength = 0
            $txtSecretPreview.ScrollToCaret()
        }
        catch { }
    }

    $RefreshSecretsGrid = {
        try {
            $dgvSecrets.Rows.Clear()
            $script:SelectedSecretRawValue = ""
            $script:SelectedSecretType = ""
            $lblFilePath.Text = ""
            $lblPreviewInfo.Text = "Select a secret file above to inspect its value"
            $btnCopySecret.Text = "Copy Secret Value"
            $btnCopySecret.BackColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
            &$UpdateSecretPreview

            $env = [string]$cmbEnv.SelectedItem
            $pod = [string]$cmbPod.SelectedItem
            $catName = if ($rbBatch.Checked) { 'Batch' } else { 'FileSplitter' }
            $catPath = Join-Path (Join-Path (Join-Path $script:RootPath $env) $pod) $catName

            $selectedUtil = [string]$cmbUtility.SelectedItem
            if (-not $selectedUtil) {
                $lblGridCount.Text = "Keys Found: 0"
                $lblSummaryKeyCount.Text = "Matching Keys: 0"
                return
            }

            # Update Summary Labels
            $lblSummaryEnvPod.Text = "Scope: $env -> $pod -> $catName"
            $lblSummaryUtil.Text = "Active Utility: $selectedUtil"

            # Determine target search folder from mapping
            $targetFolder = $catPath
            if ($selectedUtil -ne "* (All Utilities)" -and (-not ($selectedUtil -like "* (All Utilities*"))) {
                if ($script:UtilityFolderMap -and [string]$selectedUtil -and $script:UtilityFolderMap.ContainsKey([string]$selectedUtil)) {
                    $targetFolder = $script:UtilityFolderMap[[string]$selectedUtil]
                }
            }

            if (-not (Test-Path -LiteralPath $targetFolder -PathType Container)) {
                $lblGridCount.Text = "Folder not found"
                $lblSummaryKeyCount.Text = "Matching Keys: 0"
                return
            }

            # Query all files
            $allFiles = @(Get-ChildItem -LiteralPath $targetFolder -File -Recurse -ErrorAction SilentlyContinue | Sort-Object FullName)

            # Determine active key type filter
            $activeKeyFilter = 'All'
            if ($rbKeyPublic.Checked) { $activeKeyFilter = 'Public Key' }
            elseif ($rbKeyPrivate.Checked) { $activeKeyFilter = 'Private Key' }
            elseif ($rbKeyPassphrase.Checked) { $activeKeyFilter = 'Passphrase' }

            # Filter by secret search box
            $searchSecText = if ($txtSearchSecrets.Text) { $txtSearchSecrets.Text.Trim().ToLower() } else { "" }

            $script:CurrentSecrets = @()
            foreach ($file in $allFiles) {
                if (-not $file) { continue }
                $kType = Get-KeyType -File $file

                # Apply key type filter
                if ($activeKeyFilter -ne 'All' -and $kType -ne $activeKeyFilter) {
                    continue
                }

                # Utility Name determination directly from directory name
                $parent = if ($file.Directory) { [string]$file.Directory.Name } else { "" }
                $grandParent = if ($file.Directory -and $file.Directory.Parent) { [string]$file.Directory.Parent.Name } else { "" }
                $serverTag = if ($grandParent -match '^BAT\d+$') { $grandParent } elseif ($rbBatch.Checked) { "BAT" } else { "FS" }

                $secName = [string][System.IO.Path]::GetFileNameWithoutExtension($file.Name)
                $keyInfo = Get-KeyIdentifier -File $file

                # Apply search text filter (Matches on Secret Name, File Name, Utility, Key ID, Created Date, Expiry Date, or User ID)
                if ($searchSecText) {
                    $match = ($secName.ToLower() -like "*$searchSecText*") -or
                             ([string]$file.Name.ToLower() -like "*$searchSecText*") -or
                             ($parent.ToLower() -like "*$searchSecText*") -or
                             ($keyInfo.KeyId.ToLower() -like "*$searchSecText*") -or
                             ($keyInfo.CreatedDate.ToLower() -like "*$searchSecText*") -or
                             ($keyInfo.ExpiryDate.ToLower() -like "*$searchSecText*") -or
                             ($keyInfo.UserId.ToLower() -like "*$searchSecText*")
                    if (-not $match) { continue }
                }

                $sizeStr = if ($file.Length -lt 1KB) { "$($file.Length) B" } else { "{0:N1} KB" -f ($file.Length / 1KB) }

                $uDisp = if ($keyInfo.UserId -and $keyInfo.UserId.Trim() -ne "") { $keyInfo.UserId.Trim() } else { "-" }

                $secretObj = [PSCustomObject]@{
                    KeyType     = $kType
                    KeyId       = $keyInfo.KeyId
                    UserName    = $uDisp
                    UserId      = $keyInfo.UserId
                    CreatedDate = $keyInfo.CreatedDate
                    ExpiryDate  = $keyInfo.ExpiryDate
                    ShortKeyId  = $keyInfo.ShortKeyId
                    Fingerprint = $keyInfo.Fingerprint
                    Algorithm   = $keyInfo.Algorithm
                    Utility     = $parent
                    SecretName  = $secName
                    Server      = $serverTag
                    FileName    = $file.Name
                    Size        = $sizeStr
                    FileInfo    = $file
                }
                $script:CurrentSecrets += $secretObj

                $rowIdx = $dgvSecrets.Rows.Add(
                    $kType,
                    $keyInfo.KeyId,
                    $uDisp,
                    $keyInfo.CreatedDate,
                    $keyInfo.ExpiryDate,
                    $parent,
                    $secName,
                    $serverTag,
                    $file.Name,
                    $sizeStr
                )

                # Store the secret object in Row Tag
                $dgvSecrets.Rows[$rowIdx].Tag = $secretObj

                # Key ID Cell Styling (Bold monospace for 8-char Key IDs, gray dash for Passphrases)
                if ($keyInfo.KeyId -and $keyInfo.KeyId -ne "-") {
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.Font = New-Object System.Drawing.Font("Consolas", 9.5, [System.Drawing.FontStyle]::Bold)
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.ForeColor = [System.Drawing.Color]::FromArgb(43, 87, 154) # Classic Dark Blue
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }
                else {
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.ForeColor = [System.Drawing.Color]::Gray
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyId"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }

                # User Name Cell Styling (Clean dark slate for valid UID, gray for dash)
                if ($uDisp -ne "-") {
                    $dgvSecrets.Rows[$rowIdx].Cells["UserName"].Style.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
                    $dgvSecrets.Rows[$rowIdx].Cells["UserName"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["UserName"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }
                else {
                    $dgvSecrets.Rows[$rowIdx].Cells["UserName"].Style.ForeColor = [System.Drawing.Color]::Gray
                    $dgvSecrets.Rows[$rowIdx].Cells["UserName"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["UserName"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }

                # Created Date Cell Styling
                if ($keyInfo.CreatedDate -and $keyInfo.CreatedDate -ne "-") {
                    $dgvSecrets.Rows[$rowIdx].Cells["CreatedDate"].Style.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
                    $dgvSecrets.Rows[$rowIdx].Cells["CreatedDate"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["CreatedDate"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }
                else {
                    $dgvSecrets.Rows[$rowIdx].Cells["CreatedDate"].Style.ForeColor = [System.Drawing.Color]::Gray
                    $dgvSecrets.Rows[$rowIdx].Cells["CreatedDate"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["CreatedDate"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }

                # Expiry Date Cell Styling (Highlight expired keys in red, dark green for Never, dark slate for active dates)
                if ($keyInfo.ExpiryDate -and $keyInfo.ExpiryDate -ne "-") {
                    $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                    $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    if ($keyInfo.ExpiryDate -eq 'Never') {
                        $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.ForeColor = [System.Drawing.Color]::FromArgb(46, 125, 50) # Forest Green
                    }
                    else {
                        $expDt = [DateTime]::MinValue
                        if ([DateTime]::TryParse($keyInfo.ExpiryDate, [ref]$expDt) -and $expDt -lt [DateTime]::Today) {
                            $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.ForeColor = [System.Drawing.Color]::FromArgb(192, 57, 43) # Crimson Red (Expired)
                            $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.Font = New-Object System.Drawing.Font("Segoe UI", 8.75, [System.Drawing.FontStyle]::Bold)
                        }
                        else {
                            $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.ForeColor = [System.Drawing.Color]::FromArgb(35, 60, 95)
                        }
                    }
                }
                else {
                    $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.ForeColor = [System.Drawing.Color]::Gray
                    $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.SelectionForeColor = [System.Drawing.Color]::White
                    $dgvSecrets.Rows[$rowIdx].Cells["ExpiryDate"].Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
                }

                # Row color accents based on key type
                if ($kType -eq 'Passphrase') {
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyType"].Style.ForeColor = [System.Drawing.Color]::FromArgb(0, 102, 204)
                }
                elseif ($kType -eq 'Private Key') {
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyType"].Style.ForeColor = [System.Drawing.Color]::FromArgb(192, 57, 43)
                }
                elseif ($kType -eq 'Public Key') {
                    $dgvSecrets.Rows[$rowIdx].Cells["KeyType"].Style.ForeColor = [System.Drawing.Color]::FromArgb(39, 174, 96)
                }
            }

            $lblGridCount.Text = "Keys Found: $($script:CurrentSecrets.Count)"
            $lblSummaryKeyCount.Text = "Matching Keys: $($script:CurrentSecrets.Count)"
            $lblStatusText.Text = "Showing $($script:CurrentSecrets.Count) key file(s) for $selectedUtil ($env\$pod\$catName)"

            # Reset selection to first row & anchor to first column on left
            if ($dgvSecrets.Rows.Count -gt 0) {
                try {
                    $dgvSecrets.ClearSelection()
                    $dgvSecrets.Rows[0].Selected = $true
                    if ($dgvSecrets.Columns.Contains("KeyType")) {
                        $dgvSecrets.CurrentCell = $dgvSecrets.Rows[0].Cells["KeyType"]
                    }
                    $dgvSecrets.FirstDisplayedScrollingColumnIndex = 0
                } catch { }

                # Explicitly load row 0's complete content into the black viewer!
                try {
                    $firstObj = $dgvSecrets.Rows[0].Tag
                    if ($firstObj -and $firstObj.FileInfo) {
                        $f = $firstObj.FileInfo
                        $script:SelectedSecretType = [string]$firstObj.KeyType
                        $kIdDisp = if ($firstObj.KeyId -and $firstObj.KeyId -ne "-") { "  |  Key ID: $($firstObj.KeyId)" } else { "" }
                        $uDisp = if ($firstObj.UserName -and $firstObj.UserName -ne "-") { "  |  User: $($firstObj.UserName)" } else { "" }
                        $cDateDisp = if ($firstObj.CreatedDate -and $firstObj.CreatedDate -ne "-") { "  |  Created: $($firstObj.CreatedDate)" } else { "" }
                        $eDateDisp = if ($firstObj.ExpiryDate -and $firstObj.ExpiryDate -ne "-") { "  |  Expires: $($firstObj.ExpiryDate)" } else { "" }
                        $lblPreviewInfo.Text = "$([string]$firstObj.KeyType) : $([string]$firstObj.SecretName)$kIdDisp$uDisp$cDateDisp$eDateDisp"
                        $fpDisp = if ($firstObj.Fingerprint) { "   |   Fingerprint: $($firstObj.Fingerprint)" } else { "" }
                        $uIdDisp = if ($firstObj.UserId) { "   |   User ID: $($firstObj.UserId)" } else { "" }
                        $lblFilePath.Text = "File: $([string]$f.FullName)$fpDisp$uIdDisp"
                        if ($f.Length -eq 0) {
                            $script:SelectedSecretRawValue = "[EMPTY FILE - 0 bytes / no content present]"
                        } else {
                            $script:SelectedSecretRawValue = Get-Content -LiteralPath $f.FullName -Raw -ErrorAction SilentlyContinue
                            if ([string]::IsNullOrWhiteSpace($script:SelectedSecretRawValue)) {
                                $script:SelectedSecretRawValue = "[FILE CONTAINS NO TEXT]"
                            }
                        }
                        &$UpdateSecretPreview
                    }
                } catch { }
            }
        }
        catch { }
    }

    $RefreshUtilitiesDropdown = {
        try {
            $env = [string]$cmbEnv.SelectedItem
            $pod = [string]$cmbPod.SelectedItem
            if (-not $env -or -not $pod) { return }

            $catName = if ($rbBatch.Checked) { 'Batch' } else { 'FileSplitter' }
            $catPath = Join-Path (Join-Path (Join-Path $script:RootPath $env) $pod) $catName

            $cmbUtility.Items.Clear()
            $script:UtilityFolderMap = @{}

            if (-not (Test-Path -LiteralPath $catPath -PathType Container)) {
                $lblUtilCount.Text = "Folder not found: $catName"
                $dgvSecrets.Rows.Clear()
                return
            }

            if ($rbBatch.Checked) {
                # Batch discovery across BAT1..BAT4
                $batFolders = @(Get-ChildItem -LiteralPath $catPath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^BAT\d+$' } | Sort-Object Name)

                # Selected server filter
                $serverFilter = [string]$cmbServer.SelectedItem
                if ($serverFilter -and $serverFilter -ne "* (All Servers)") {
                    $batFolders = @($batFolders | Where-Object { $_.Name -eq $serverFilter })
                }

                # 1. Add All Utilities item
                $allLabel = if ($serverFilter -and $serverFilter -ne "* (All Servers)") { "* (All Utilities on $serverFilter)" } else { "* (All Utilities)" }
                $cmbUtility.Items.Add($allLabel) | Out-Null
                $script:UtilityFolderMap[$allLabel] = $catPath

                # 2. Add each folder name directly
                $utilList = @()
                foreach ($bat in $batFolders) {
                    $childUtils = @(Get-ChildItem -LiteralPath $bat.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
                    foreach ($u in $childUtils) {
                        $uName = $u.Name
                        $utilList += $uName
                        $script:UtilityFolderMap[$uName] = $u.FullName
                    }
                }

                # Sort utility names alphabetically
                $sortedUtils = @($utilList | Sort-Object -Unique)
                foreach ($uName in $sortedUtils) {
                    $cmbUtility.Items.Add($uName) | Out-Null
                }

                $lblUtilCount.Text = "$($sortedUtils.Count) utilities discovered in Batch"
            }
            else {
                # FileSplitter discovery directly from folder names
                $allLabel = "* (All Utilities)"
                $cmbUtility.Items.Add($allLabel) | Out-Null
                $script:UtilityFolderMap[$allLabel] = $catPath

                $directUtils = @(Get-ChildItem -LiteralPath $catPath -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
                foreach ($u in $directUtils) {
                    $uName = $u.Name
                    $cmbUtility.Items.Add($uName) | Out-Null
                    $script:UtilityFolderMap[$uName] = $u.FullName
                }

                $lblUtilCount.Text = "$($directUtils.Count) utilities discovered in FileSplitter"
            }

            # Auto-select the first item
            if ($cmbUtility.Items.Count -gt 0) {
                $cmbUtility.SelectedIndex = 0
            }
            else {
                &$RefreshSecretsGrid
            }
        }
        catch { }
    }

    $RefreshBatchServerDropdown = {
        try {
            $cmbServer.Items.Clear()
            if ($rbBatch.Checked) {
                $cmbServer.Enabled = $true
                $cmbServer.Items.Add("* (All Servers)") | Out-Null

                $env = [string]$cmbEnv.SelectedItem
                $pod = [string]$cmbPod.SelectedItem
                if ($env -and $pod) {
                    $batchPath = Join-Path (Join-Path (Join-Path $script:RootPath $env) $pod) 'Batch'
                    if (Test-Path -LiteralPath $batchPath -PathType Container) {
                        $batFolders = @(Get-ChildItem -LiteralPath $batchPath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^BAT\d+$' } | Sort-Object Name)
                        foreach ($bf in $batFolders) {
                            $cmbServer.Items.Add($bf.Name) | Out-Null
                        }
                    }
                }
                $cmbServer.SelectedIndex = 0
            }
            else {
                $cmbServer.Enabled = $false
                $cmbServer.Items.Add("N/A (FileSplitter)") | Out-Null
                $cmbServer.SelectedIndex = 0
            }
        }
        catch { }
    }

    $RefreshPods = {
        try {
            $cmbPod.Items.Clear()
            $selectedEnv = [string]$cmbEnv.SelectedItem
            if (-not $selectedEnv) { return }

            $envPath = Join-Path $script:RootPath $selectedEnv
            if (Test-Path -LiteralPath $envPath -PathType Container) {
                $pods = @(Get-ChildItem -LiteralPath $envPath -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^POD\d+$' } | Sort-Object Name)
                foreach ($p in $pods) {
                    $cmbPod.Items.Add($p.Name) | Out-Null
                }
            }

            if ($cmbPod.Items.Count -gt 0) {
                $cmbPod.SelectedIndex = 0
            }
        }
        catch { }
    }

    $RefreshEnvironments = {
        try {
            $cmbEnv.Items.Clear()
            if (Test-Path -LiteralPath $script:RootPath -PathType Container) {
                $envs = @(Get-ChildItem -LiteralPath $script:RootPath -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
                foreach ($e in $envs) {
                    $cmbEnv.Items.Add($e.Name) | Out-Null
                }
            }

            if ($cmbEnv.Items.Count -gt 0) {
                # Prefer NON-PROD if present, else first
                $npIdx = $cmbEnv.FindStringExact("NON-PROD")
                if ($npIdx -ge 0) { $cmbEnv.SelectedIndex = $npIdx } else { $cmbEnv.SelectedIndex = 0 }
            }
        }
        catch { }
    }

    # -----------------------------------------------------------------------------------------------------------------
    # CONTROL EVENT HOOKUPS
    # -----------------------------------------------------------------------------------------------------------------

    $cmbEnv.Add_SelectedIndexChanged({
        try { &$RefreshPods } catch { }
    })

    $cmbPod.Add_SelectedIndexChanged({
        try {
            &$RefreshBatchServerDropdown
            &$RefreshUtilitiesDropdown
        } catch { }
    })

    $rbBatch.Add_CheckedChanged({
        try {
            if ($rbBatch.Checked) {
                &$RefreshBatchServerDropdown
                &$RefreshUtilitiesDropdown
            }
        } catch { }
    })

    $rbFileSplitter.Add_CheckedChanged({
        try {
            if ($rbFileSplitter.Checked) {
                &$RefreshBatchServerDropdown
                &$RefreshUtilitiesDropdown
            }
        } catch { }
    })

    $cmbServer.Add_SelectedIndexChanged({
        try { &$RefreshUtilitiesDropdown } catch { }
    })

    # Dropdown utility selection event
    $cmbUtility.Add_SelectedIndexChanged({
        try { &$RefreshSecretsGrid } catch { }
    })

    # Key type radio button events
    $rbKeyAll.Add_CheckedChanged({ try { if ($rbKeyAll.Checked) { &$RefreshSecretsGrid } } catch { } })
    $rbKeyPublic.Add_CheckedChanged({ try { if ($rbKeyPublic.Checked) { &$RefreshSecretsGrid } } catch { } })
    $rbKeyPrivate.Add_CheckedChanged({ try { if ($rbKeyPrivate.Checked) { &$RefreshSecretsGrid } } catch { } })
    $rbKeyPassphrase.Add_CheckedChanged({ try { if ($rbKeyPassphrase.Checked) { &$RefreshSecretsGrid } } catch { } })

    # Secrets search box
    $txtSearchSecrets.Add_TextChanged({
        try { &$RefreshSecretsGrid } catch { }
    })

    # DataGridView row selection event (Loads COMPLETE secret into the black viewer)
    $dgvSecrets.Add_SelectionChanged({
        try {
            $btnCopySecret.Text = "Copy Secret Value"
            $btnCopySecret.BackColor = [System.Drawing.Color]::FromArgb(43, 87, 154)
            $btnCopyKeyId.Text = "Copy Key ID"
            $btnCopyKeyId.BackColor = [System.Drawing.Color]::FromArgb(90, 45, 130)

            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag) {
                    $secObj = $row.Tag
                    if ($secObj -and $secObj.FileInfo) {
                        $file = $secObj.FileInfo
                        $script:SelectedSecretType = [string]$secObj.KeyType
                        $kIdDisp = if ($secObj.KeyId -and $secObj.KeyId -ne "-") { "  |  Key ID: $($secObj.KeyId)" } else { "" }
                        $uDisp = if ($secObj.UserName -and $secObj.UserName -ne "-") { "  |  User: $($secObj.UserName)" } else { "" }
                        $cDateDisp = if ($secObj.CreatedDate -and $secObj.CreatedDate -ne "-") { "  |  Created: $($secObj.CreatedDate)" } else { "" }
                        $eDateDisp = if ($secObj.ExpiryDate -and $secObj.ExpiryDate -ne "-") { "  |  Expires: $($secObj.ExpiryDate)" } else { "" }
                        $lblPreviewInfo.Text = "$([string]$secObj.KeyType) : $([string]$secObj.SecretName)$kIdDisp$uDisp$cDateDisp$eDateDisp"
                        $fpDisp = if ($secObj.Fingerprint) { "   |   Fingerprint: $($secObj.Fingerprint)" } else { "" }
                        $uIdDisp = if ($secObj.UserId) { "   |   User ID: $($secObj.UserId)" } else { "" }
                        $lblFilePath.Text = "File: $([string]$file.FullName)$fpDisp$uIdDisp"

                        if ($file.Length -eq 0) {
                            $script:SelectedSecretRawValue = "[EMPTY FILE - 0 bytes / no content present]"
                        }
                        else {
                            try {
                                $script:SelectedSecretRawValue = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction Stop
                                if ([string]::IsNullOrWhiteSpace($script:SelectedSecretRawValue)) {
                                    $script:SelectedSecretRawValue = "[FILE CONTAINS NO TEXT]"
                                }
                            }
                            catch {
                                $script:SelectedSecretRawValue = "Unable to read file: $($_.Exception.Message)"
                            }
                        }
                        &$UpdateSecretPreview
                    }
                }
            }
        } catch { }
    })

    # Mask toggle
    $chkMaskSecret.Add_CheckedChanged({
        try { &$UpdateSecretPreview } catch { }
    })

    # Copy Key ID button (Instant visual feedback without background timers)
    $btnCopyKeyId.Add_Click({
        try {
            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag) {
                    $secObj = $row.Tag
                    $kId = [string]$secObj.KeyId
                    if ($kId -and $kId -ne "-") {
                        try {
                            [System.Windows.Forms.Clipboard]::SetText($kId)
                        } catch {
                            Set-Clipboard -Value $kId -ErrorAction SilentlyContinue
                        }

                        # Immediate feedback on button and status strip
                        $btnCopyKeyId.Text = "[KEY ID COPIED!]"
                        $btnCopyKeyId.BackColor = [System.Drawing.Color]::FromArgb(46, 125, 50) # Forest Green
                        $lblStatusText.Text = "Key ID '$kId' copied to clipboard successfully!"
                    }
                    else {
                        [System.Windows.Forms.MessageBox]::Show(
                            "The selected item does not have a Key ID to copy.",
                            "Copy Key ID",
                            [System.Windows.Forms.MessageBoxButtons]::OK,
                            [System.Windows.Forms.MessageBoxIcon]::Information
                        )
                    }
                }
            }
        } catch { }
    })

    # Copy to clipboard button (Instant visual feedback without background timers)
    $btnCopySecret.Add_Click({
        try {
            if (-not [string]::IsNullOrEmpty($script:SelectedSecretRawValue) -and
                $script:SelectedSecretRawValue -notmatch "^\[EMPTY FILE") {
                $valToCopy = ([string]$script:SelectedSecretRawValue).TrimEnd()
                try {
                    [System.Windows.Forms.Clipboard]::SetText($valToCopy)
                } catch {
                    Set-Clipboard -Value $valToCopy -ErrorAction SilentlyContinue
                }

                # Immediate feedback on button and status strip
                $btnCopySecret.Text = "[COPIED!]"
                $btnCopySecret.BackColor = [System.Drawing.Color]::FromArgb(46, 125, 50) # Forest Green
                $lblStatusText.Text = "Secret copied to clipboard successfully! ($($valToCopy.Length) characters)"
            }
            else {
                [System.Windows.Forms.MessageBox]::Show(
                    "No secret content available to copy.",
                    "Notice",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information
                )
            }
        } catch { }
    })

    # Context Menu Handlers for DataGridView
    $itemCopyKeyId.Add_Click({
        try {
            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag) {
                    $secObj = $row.Tag
                    $kId = [string]$secObj.KeyId
                    if ($kId -and $kId -ne "-") {
                        try { [System.Windows.Forms.Clipboard]::SetText($kId) } catch { Set-Clipboard -Value $kId -ErrorAction SilentlyContinue }
                        $btnCopyKeyId.Text = "[KEY ID COPIED!]"
                        $btnCopyKeyId.BackColor = [System.Drawing.Color]::FromArgb(46, 125, 50)
                        $lblStatusText.Text = "Key ID '$kId' copied to clipboard!"
                    }
                }
            }
        } catch { }
    })

    $itemCopyUserName.Add_Click({
        try {
            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag) {
                    $secObj = $row.Tag
                    $uName = [string]$secObj.UserName
                    if ($uName -and $uName -ne "-") {
                        try { [System.Windows.Forms.Clipboard]::SetText($uName) } catch { Set-Clipboard -Value $uName -ErrorAction SilentlyContinue }
                        $lblStatusText.Text = "User Name '$uName' copied to clipboard!"
                    }
                }
            }
        } catch { }
    })

    $itemCopySecret.Add_Click({
        try {
            if (-not [string]::IsNullOrEmpty($script:SelectedSecretRawValue) -and
                $script:SelectedSecretRawValue -notmatch "^\[EMPTY FILE") {
                $valToCopy = ([string]$script:SelectedSecretRawValue).TrimEnd()
                try { [System.Windows.Forms.Clipboard]::SetText($valToCopy) } catch { Set-Clipboard -Value $valToCopy -ErrorAction SilentlyContinue }
                $btnCopySecret.Text = "[COPIED!]"
                $btnCopySecret.BackColor = [System.Drawing.Color]::FromArgb(46, 125, 50)
                $lblStatusText.Text = "Secret copied to clipboard successfully! ($($valToCopy.Length) characters)"
            }
        } catch { }
    })

    $itemCopyFilePath.Add_Click({
        try {
            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag -and $row.Tag.FileInfo) {
                    $p = [string]$row.Tag.FileInfo.FullName
                    try { [System.Windows.Forms.Clipboard]::SetText($p) } catch { Set-Clipboard -Value $p -ErrorAction SilentlyContinue }
                    $lblStatusText.Text = "File path copied to clipboard: $p"
                }
            }
        } catch { }
    })

    $itemOpenFolder.Add_Click({
        try {
            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag) {
                    $secObj = $row.Tag
                    if ($secObj -and $secObj.FileInfo -and (Test-Path -LiteralPath $secObj.FileInfo.FullName)) {
                        Start-Process explorer.exe -ArgumentList "/select,`"$($secObj.FileInfo.FullName)`""
                    }
                }
            }
        } catch { }
    })

    # Open containing folder button
    $btnOpenFolder.Add_Click({
        try {
            if ($dgvSecrets.SelectedRows.Count -gt 0) {
                $row = $dgvSecrets.SelectedRows[0]
                if ($row -and $row.Tag) {
                    $secObj = $row.Tag
                    if ($secObj -and $secObj.FileInfo -and (Test-Path -LiteralPath $secObj.FileInfo.FullName)) {
                        Start-Process explorer.exe -ArgumentList "/select,`"$($secObj.FileInfo.FullName)`""
                    }
                }
            }
        } catch { }
    })

    # Open utility folder button from left summary panel
    $btnOpenUtilFolder.Add_Click({
        try {
            $selectedUtil = [string]$cmbUtility.SelectedItem
            if ($selectedUtil -and $script:UtilityFolderMap -and $script:UtilityFolderMap.ContainsKey($selectedUtil)) {
                $folder = $script:UtilityFolderMap[$selectedUtil]
                if ($folder -and (Test-Path -LiteralPath $folder -PathType Container)) {
                    Start-Process explorer.exe -ArgumentList "`"$folder`""
                }
            }
        } catch { }
    })

    # Export CSV button
    $btnExportCsv.Add_Click({
        try {
            if ($script:CurrentSecrets.Count -eq 0) {
                [System.Windows.Forms.MessageBox]::Show(
                    "No secret records to export.",
                    "Export CSV",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information
                )
                return
            }

            $sfd = New-Object System.Windows.Forms.SaveFileDialog
            $sfd.Filter = "CSV Files (*.csv)|*.csv|All Files (*.*)|*.*"
            $sfd.FileName = "Secrets_Export_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
            $sfd.Title = "Export Key List to CSV"

            if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                try {
                    $exportData = @($script:CurrentSecrets | Select-Object KeyType, KeyId, UserName, CreatedDate, ExpiryDate, Algorithm, Fingerprint, Utility, SecretName, Server, FileName, Size, @{n="FullPath"; e={$_.FileInfo.FullName}})
                    $exportData | Export-Csv -Path $sfd.FileName -NoTypeInformation -Encoding UTF8
                    [System.Windows.Forms.MessageBox]::Show(
                        "Export completed successfully!`r`nSaved to: $($sfd.FileName)",
                        "Export Success",
                        [System.Windows.Forms.MessageBoxButtons]::OK,
                        [System.Windows.Forms.MessageBoxIcon]::Information
                    )
                }
                catch {
                    [System.Windows.Forms.MessageBox]::Show(
                        "Failed to export CSV:`r`n$($_.Exception.Message)",
                        "Export Error",
                        [System.Windows.Forms.MessageBoxButtons]::OK,
                        [System.Windows.Forms.MessageBoxIcon]::Error
                    )
                }
            }
        } catch { }
    })

    # Browse root folder button
    $btnBrowseRoot.Add_Click({
        try {
            $fbd = New-Object System.Windows.Forms.FolderBrowserDialog
            $fbd.Description = "Select KEYS Root Folder"
            $fbd.SelectedPath = $script:RootPath

            if ($fbd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                if ($script:KeyInfoCache) { $script:KeyInfoCache.Clear() }
                $script:RootPath = $fbd.SelectedPath
                $txtRootPath.Text = $script:RootPath
                &$RefreshEnvironments
            }
        } catch { }
    })

    # -----------------------------------------------------------------------------------------------------------------
    # Initial Load
    # -----------------------------------------------------------------------------------------------------------------
    &$RefreshEnvironments

    # Display form
    [void]$form.ShowDialog()
    $form.Dispose()
}

# =====================================================================================================================
# SCRIPT EXECUTION ROUTING
# =====================================================================================================================

if ($CLI) {
    Invoke-CLIMenu -RootPath $RootPath
}
else {
    Invoke-GUI -InitialRootPath $RootPath
}
