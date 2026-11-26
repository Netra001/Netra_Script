######################################################################################################################
# RMP  Package Verification  | DEVELOPED BY:: Mahendra Dwivedi
# Version 1.0 | Initial Release | Date:: 04-April-2025
# Version 4.5 | Updated for the CoreOps | Netra Chettri | Date:: 10 April 2026
# Version 4.7 | Updated the PODID and Environment Name to remove the manaul location update | Netra Chettri | Date:: 5 May 2026
# Version 4.8 | Updated Both Items CoreOpsAPIServer & CoreOpsWebServer Or Remove CoreOPS.zip Modify the Name QA Instead of OA| Rahul Bajpai | Date:: 27 July 2026 & 6 Aug 2026
# Version 4.9 | Add Intent file method if intent if not there final zip will not happen 
# Version 4.10 | Added Release Notes RD CreditCloudStatementing .txt file is present then final zip will not happen and Remove the CoreCredit folder from Webserver | Netra Chettri | Date:: 11 Aug 2026
# Version 5.0 | Dynamic Batch Location Logging (<BatDir>\Log\<PackageName>.txt) & Single Admin Console | Netra Chettri | Date:: 23 Nov 2026
# Version 5.1 | Step 13: WinSCP SFTP Upload (Host: sfx2.gs.com | User: cmf2pod2prod_extnl | Manual Password) | Netra Chettri | Date:: 24 Nov 2026
# Version 5.2 | Main Menu: 1- Package Verification, 2- Package Upload to SFTP | Netra Chettri | Date:: 25 Nov 2026
#========================================================================================================================================================================================================

param(
    [string]$BatDir = ""
)

    Clear-Host

    # ------------------ Administrator Privilege Enforcement ------------------
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Write-Warning "Administrator privileges required for SMB and package operations. Relaunching elevated..."
        if ($PSCommandPath) {
            $batArg = if ($BatDir) { "-BatDir `"$BatDir`"" } else { "" }
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $batArg" -Verb RunAs
        }
        exit
    }

#------------Clear All Variables First------
    Get-Variable | Where-Object {
        ($_.Options -band [System.Management.Automation.ScopedItemOptions]::Constant) -eq 0 -and
        $_.Name -notmatch '^PS|^BatDir$|^batLauncherDir$|^resolvedBatDir$|^logDir$|^logFile$|^timestamp$'
    } | ForEach-Object {
        Remove-Variable -Name $_.Name -Force -ErrorAction SilentlyContinue
    }

# ------------------ Logging Initialization ------------------
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"

    # Resolve the directory where the .bat file / launcher resides
    $resolvedBatDir = if ($BatDir -and (Test-Path -LiteralPath $BatDir)) {
        $BatDir.TrimEnd('\')
    } elseif ($env:BAT_LAUNCHER_DIR -and (Test-Path -LiteralPath $env:BAT_LAUNCHER_DIR)) {
        $env:BAT_LAUNCHER_DIR.TrimEnd('\')
    } elseif ($PSScriptRoot) {
        $PSScriptRoot
    } else {
        (Get-Location).Path
    }

    # Ensure Log directory exists in the batch file / launcher location
    $logDir = Join-Path $resolvedBatDir "Log"
    if (-not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    # Start with a session log inside the Log folder until the package name is confirmed
    $logFile = Join-Path $logDir "Session_$timestamp.txt"
    New-Item -ItemType File -Path $logFile -Force | Out-Null

    function Log-Step {
        param (
            [string]$message,
            [string]$level = ""
        )
        $logTime = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        if (-not $level) {
            if ($message -match '^(ERROR|Failed|Exception)') {
                $level = "ERROR"
            } elseif ($message -match '^(WARNING|Skipped|Folder not found|Not found|ZIP file not found|User skipped)') {
                $level = "WARN"
            } elseif ($message -match '^(Step \d+|Task \d+|Starting|Proceeding|User confirmed|Executing|POD selected|Environment selected|Package name entered|Package mode:)') {
                $level = "STEP"
            } else {
                $level = "INFO"
            }
        }
        $logEntry = "$logTime [$level] - $message"
        try {
            Add-Content -Path $logFile -Value $logEntry -ErrorAction SilentlyContinue
        } catch {
            Write-Warning "Failed to write to log file: $_"
        }
    }

    function Remove-FolderRobustly {
        param (
            [string]$folderPath
        )

        if (-not (Test-Path -LiteralPath $folderPath)) {
            Write-Host "Not found (already deleted or missing): $folderPath" -ForegroundColor Yellow
            Log-Step "Folder not found or already deleted: $folderPath"
            return
        }

        Write-Host "Deleting folder: $folderPath ..." -ForegroundColor Cyan
        Log-Step "Attempting to delete folder: $folderPath"

        # 1. Clear Read-Only, Hidden, and System attributes recursively so files can be deleted
        try {
            Get-ChildItem -LiteralPath $folderPath -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
                    $_.Attributes = $_.Attributes -bxor [System.IO.FileAttributes]::ReadOnly
                }
            }
        } catch {
            # Ignore attribute clearing errors
        }

        # 2. Try Windows native cmd.exe rd /s /q (bypasses PowerShell provider issues, handles long paths fast)
        $longPath = if ($folderPath.StartsWith("\\?\")) { $folderPath } else { "\\?\" + $folderPath }
        try {
            Start-Process -FilePath "cmd.exe" -ArgumentList "/c rd /s /q `"$longPath`"" -NoNewWindow -Wait
        } catch {
            # Fallback if cmd fails
        }

        # 3. If still exists, try PowerShell Remove-Item with -LiteralPath
        if (Test-Path -LiteralPath $folderPath) {
            try {
                Remove-Item -LiteralPath $longPath -Recurse -Force -ErrorAction Stop
            } catch {
                try {
                    Remove-Item -LiteralPath $folderPath -Recurse -Force -ErrorAction SilentlyContinue
                } catch {}
            }
        }

        # 4. If still exists, use robocopy mirror trick (purges stubborn/deep directories)
        if (Test-Path -LiteralPath $folderPath) {
            $emptyTemp = Join-Path $env:TEMP "EmptyDirForPurge_$([guid]::NewGuid().ToString('N'))"
            try {
                New-Item -ItemType Directory -Path $emptyTemp -Force | Out-Null
                $roboArgs = @("`"$emptyTemp`"", "`"$folderPath`"", "/MIR", "/R:1", "/W:1", "/NFL", "/NDL", "/NJH", "/NJS", "/nc", "/ns", "/np")
                Start-Process -FilePath "robocopy.exe" -ArgumentList $roboArgs -NoNewWindow -Wait
                cmd.exe /c rd /s /q "$folderPath" 2>$null
            } catch {}
            finally {
                if (Test-Path -LiteralPath $emptyTemp) {
                    Remove-Item -LiteralPath $emptyTemp -Force -ErrorAction SilentlyContinue
                }
            }
        }

        # 5. Wait briefly and verify actual deletion
        Start-Sleep -Milliseconds 500

        if (-not (Test-Path -LiteralPath $folderPath)) {
            Write-Host "Deleted: $folderPath" -ForegroundColor Green
            Log-Step "Deleted folder: $folderPath"
        } else {
            Write-Host "Failed to delete: $folderPath (folder or files inside may still be locked by another process)" -ForegroundColor Red
            Log-Step "Failed to delete: $folderPath - Folder still exists after all deletion attempts"
        }
    }

    # --------------------------------------------------------------------------
    # Function: Invoke-WinSCPUpload
    # Directly uploads the package to SFTP (sfx2.gs.com -> incoming1) by putting password.
    # --------------------------------------------------------------------------
    function Invoke-WinSCPUpload {
        param (
            [string]$packageFolder,
            [string]$packageBaseDir,
            [string]$packageName,
            [string]$explicitZipPath = ""
        )

        # 1. Locate the package ZIP file
        $zipToUpload = if ($explicitZipPath -and (Test-Path -LiteralPath $explicitZipPath) -and -not (Test-Path -LiteralPath $explicitZipPath -PathType Container)) {
            $explicitZipPath
        } else {
            $candidates = @(
                "$packageFolder.zip",
                (Join-Path $packageBaseDir "${packageName}_RMP.zip"),
                (Join-Path $packageBaseDir "$packageName.zip")
            )

            $candFound = $null
            foreach ($cand in $candidates) {
                if ($cand -and (Test-Path -LiteralPath $cand) -and -not (Test-Path -LiteralPath $cand -PathType Container)) {
                    $candFound = $cand
                    break
                }
            }

            if (-not $candFound) {
                $matched = Get-ChildItem -Path $packageBaseDir -Filter "$packageName*.zip" -File -ErrorAction SilentlyContinue |
                    Sort-Object LastWriteTime -Descending |
                    Select-Object -First 1
                if ($matched) {
                    $candFound = $matched.FullName
                }
            }
            $candFound
        }

        if (-not $zipToUpload -or -not (Test-Path -LiteralPath $zipToUpload)) {
            Write-Host ""
            Write-Host "==========================================================================" -ForegroundColor Yellow
            Write-Host "  Step 13: SFTP Upload SKIPPED (No ZIP file found for '$packageName')" -ForegroundColor Yellow
            Write-Host "==========================================================================" -ForegroundColor Yellow
            Log-Step "Step 13 SKIPPED: No package ZIP file found to upload."
            return
        }

        $zipFileName = Split-Path -Leaf $zipToUpload
        $zipFileSizeMB = [math]::Round(((Get-Item -LiteralPath $zipToUpload).Length / 1MB), 2)

        Write-Host ""
        Write-Host "==========================================================================" -ForegroundColor Cyan
        Write-Host "  Step 13: Direct SFTP Upload via WinSCP" -ForegroundColor Cyan
        Write-Host "  Host    : sfx2.gs.com" -ForegroundColor Cyan
        Write-Host "  User    : cmf2pod2prod_extnl" -ForegroundColor Cyan
        Write-Host "  Remote  : incoming1" -ForegroundColor Cyan
        Write-Host "  Package : $zipFileName ($zipFileSizeMB MB)" -ForegroundColor Cyan
        Write-Host "==========================================================================" -ForegroundColor Cyan
        Write-Host ""
        Log-Step "Step 13: SFTP upload step initiated for '$zipFileName'."

        # 2. Locate WinSCP executable
        $winscpPath = $null
        $searchPaths = @(
            "winscp.com",
            "winscp.exe",
            "${env:ProgramFiles(x86)}\WinSCP\WinSCP.com",
            "${env:ProgramFiles}\WinSCP\WinSCP.com",
            "${env:ProgramFiles(x86)}\WinSCP\WinSCP.exe",
            "${env:ProgramFiles}\WinSCP\WinSCP.exe",
            "${env:LOCALAPPDATA}\Programs\WinSCP\WinSCP.com",
            "${env:LOCALAPPDATA}\Programs\WinSCP\WinSCP.exe",
            "C:\WinSCP\WinSCP.com",
            "C:\WinSCP\WinSCP.exe",
            "D:\WinSCP\WinSCP.com",
            "D:\WinSCP\WinSCP.exe"
        )

        foreach ($sp in $searchPaths) {
            $cmd = Get-Command $sp -ErrorAction SilentlyContinue
            if ($cmd -and (Test-Path -LiteralPath $cmd.Source)) {
                $winscpPath = $cmd.Source
                break
            }
            if (Test-Path -LiteralPath $sp) {
                $winscpPath = $sp
                break
            }
        }

        if (-not $winscpPath) {
            Write-Host "WinSCP executable was not found automatically in standard locations." -ForegroundColor Yellow
            $userWinSCP = Read-Host "Enter full path to WinSCP.com or WinSCP.exe (or press Enter to skip upload)"
            if ($userWinSCP) {
                $cleanUserPath = $userWinSCP.Trim('"', ' ')
                if (Test-Path -LiteralPath $cleanUserPath) {
                    $winscpPath = $cleanUserPath
                }
            }
        }

        if (-not $winscpPath -or -not (Test-Path -LiteralPath $winscpPath)) {
            Write-Host "WinSCP executable not found. Skipping SFTP upload." -ForegroundColor Yellow
            Log-Step "Step 13 SKIPPED: WinSCP executable not found."
            return
        }

        # 3. Direct Password Entry and Upload Loop
        $sftpHost = "sfx2.gs.com"
        $sftpUser = "cmf2pod2prod_extnl"
        $sftpRemoteDir = "incoming1"

        while ($true) {
            $secPassword = Read-Host "Enter SFTP Password for $sftpUser (press Enter to skip upload)" -AsSecureString
            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPassword)
            $sftpPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

            if ([string]::IsNullOrWhiteSpace($sftpPassword)) {
                Write-Host "No password entered. SFTP upload skipped." -ForegroundColor Yellow
                Log-Step "Step 13: SFTP upload skipped (no password provided)."
                return
            }

            # URL-encode credentials for WinSCP session URL
            $encodedUser = [System.Uri]::EscapeDataString($sftpUser)
            $encodedPassword = [System.Uri]::EscapeDataString($sftpPassword)

            # Create temporary script file for WinSCP
            $tempScript = [System.IO.Path]::GetTempFileName()
            
            # Prepare WinSCP session log path inside Log folder
            $sftpLogPath = if ($logDir -and (Test-Path -LiteralPath $logDir)) {
                Join-Path $logDir "WinSCP_SFTP_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
            } else {
                [System.IO.Path]::GetTempFileName()
            }

            # Format script commands
            $scriptLines = @(
                "option batch abort",
                "option confirm off",
                "open sftp://${encodedUser}:${encodedPassword}@${sftpHost}:22/ -hostkey=*",
                "cd `"$sftpRemoteDir`"",
                "put -nopreservetime -resumesupport=off `"$zipToUpload`"",
                "exit"
            )
            [System.IO.File]::WriteAllLines($tempScript, $scriptLines, [System.Text.Encoding]::ASCII)

            Write-Host ""
            Write-Host "Connecting to $sftpHost:22 via SFTP..." -ForegroundColor Cyan
            Write-Host "Uploading '$zipFileName' to '$sftpRemoteDir'..." -ForegroundColor Cyan
            Log-Step "Connecting to $sftpHost via SFTP to upload '$zipFileName' to '$sftpRemoteDir'..."

            $uploadSuccess = $false
            try {
                $argList = "/console /script=`"$tempScript`" /log=`"$sftpLogPath`""
                $winscpProc = Start-Process -FilePath $winscpPath -ArgumentList $argList -NoNewWindow -Wait -PassThru
                $exitCode = $winscpProc.ExitCode

                if ($exitCode -eq 0) {
                    $uploadSuccess = $true
                    Write-Host ""
                    Write-Host "==========================================================================" -ForegroundColor Green
                    Write-Host "  SUCCESS: Package '$zipFileName' uploaded to SFTP successfully!" -ForegroundColor Green
                    Write-Host "  Server: $sftpHost | Remote Folder: $sftpRemoteDir" -ForegroundColor Green
                    Write-Host "==========================================================================" -ForegroundColor Green
                    Log-Step "SUCCESS: Package '$zipFileName' uploaded to sftp://${sftpHost}/${sftpRemoteDir} successfully."
                } else {
                    Write-Host ""
                    Write-Host "==========================================================================" -ForegroundColor Red
                    Write-Host "  ERROR: SFTP upload failed with WinSCP exit code: $exitCode" -ForegroundColor Red
                    Write-Host "==========================================================================" -ForegroundColor Red
                    
                    if (Test-Path -LiteralPath $sftpLogPath) {
                        $logErrors = Get-Content -LiteralPath $sftpLogPath -ErrorAction SilentlyContinue |
                            Where-Object { $_ -match '(Authentication failed|Host does not exist|Connection refused|Permission denied|Cannot open|Error|Fatal)' }
                        if ($logErrors) {
                            Write-Host "WinSCP Diagnostic Details:" -ForegroundColor Yellow
                            $logErrors | Select-Object -First 5 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
                        }
                    }
                    Log-Step "ERROR: SFTP upload failed with WinSCP exit code $exitCode."
                }
            } catch {
                Write-Host "Exception occurred during SFTP upload: $($_.Exception.Message)" -ForegroundColor Red
                Log-Step "EXCEPTION during SFTP upload: $($_.Exception.Message)"
            } finally {
                # Securely wipe and remove temporary script containing credentials
                if (Test-Path -LiteralPath $tempScript) {
                    try {
                        [System.IO.File]::WriteAllText($tempScript, "")
                        Remove-Item -LiteralPath $tempScript -Force -ErrorAction SilentlyContinue
                    } catch {
                        Remove-Item -LiteralPath $tempScript -Force -ErrorAction SilentlyContinue
                    }
                }
                # Zero out sensitive password references in memory
                $sftpPassword = $null
                $encodedPassword = $null
            }

            if ($uploadSuccess) {
                break
            }

            # Offer retry on failure
            Write-Host ""
            $retry = Read-Host "SFTP upload failed. Do you want to retry entering the password? (Y/N)"
            Log-Step "Step 13: User retry prompt: $retry"
            if ($retry -notmatch '^[Yy]$') {
                Write-Host "SFTP upload skipped." -ForegroundColor Yellow
                Log-Step "Step 13: SFTP upload ended without retry."
                break
            }
        }
    }

    $currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    Log-Step "=================================================================================="
    Log-Step "RMP Package Automation Script Started (Version 5.2)"
    Log-Step "User: $currentUser | Machine: $env:COMPUTERNAME | Start Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    Log-Step "Log file initialized at: $logFile"
    Log-Step "=================================================================================="

    # ------------------ Main Menu: Operation Mode Selection ------------------
    Write-Host ""
    Write-Host "==========================================================================" -ForegroundColor Cyan
    Write-Host "  RMP Operations Menu" -ForegroundColor Cyan
    Write-Host "==========================================================================" -ForegroundColor Cyan
    Write-Host "Select Operation Mode:" -ForegroundColor Cyan
    Write-Host "  1. Package Verification"
    Write-Host "  2. Package Upload"
    Write-Host ""

    while ($true) {
        $operationMode = Read-Host "Enter option number (1 or 2)"
        $operationMode = $operationMode.Trim()

        if ($operationMode -eq "1" -or $operationMode -eq "2") {
            break
        }
        Write-Host "Invalid option '$operationMode'. Please enter 1 or 2." -ForegroundColor Red
    }

    Log-Step "Operation Mode selected: $operationMode"

    if ($operationMode -eq "1") {
        Write-Host ""
        Write-Host "--------------------------------------------------------------------------" -ForegroundColor Cyan
        Write-Host "  Starting Mode 1: Package Verification" -ForegroundColor Cyan
        Write-Host "--------------------------------------------------------------------------" -ForegroundColor Cyan
        Write-Host ""
        Log-Step "Beginning Mode 1: Package Verification."

        Write-Host "Forcefully closing all SMB sessions and open files..." -ForegroundColor Red
        Log-Step "Forcefully closing all SMB sessions and open files..."

# --- Close all open files ---
    Get-SmbOpenFile | ForEach-Object {
        try {
            Close-SmbOpenFile -FileId $_.FileId -Force
            Write-Host "Closed file: $($_.Path)" -ForegroundColor Green
            Log-Step "Closed SMB open file: $($_.Path)"
        } catch {
            Write-Host "Error closing file $($_.Path): $_" -ForegroundColor Yellow
            Log-Step "Error closing SMB file $($_.Path): $_"
        }
    }

# --- Close all SMB sessions ---
    Get-SmbSession | ForEach-Object {
        try {
            Close-SmbSession -SessionId $_.SessionId -Force
            Write-Host "Closed session: $($_.ClientUserName) from $($_.ClientComputerName)" -ForegroundColor Green
            Log-Step "Closed SMB session: $($_.ClientUserName) from $($_.ClientComputerName)"
        } catch {
            Write-Host "Error closing session from $($_.ClientComputerName): $_" -ForegroundColor Yellow
            Log-Step "Error closing SMB session from $($_.ClientComputerName): $_"
        }
    }

    Write-Host "All SMB sessions and open files have been closed." -ForegroundColor Cyan
    Log-Step "All SMB sessions and open files have been closed."

    # ------------------ Step 0: Ask for Package Type ------------------

    $packageType = Read-Host "Enter the package type (Full or Patch)"
    $packageType = $packageType.Trim().ToLower()
    Log-Step "Step 0: Package type entered: '$packageType'"

    if ($packageType -ne 'full' -and $packageType -ne 'patch') {
        Write-Host "Invalid package type: '$packageType'. Allowed options are 'Full' or 'Patch'." -ForegroundColor Red
        Log-Step "ERROR: Invalid package type entered: '$packageType'. Script terminated."
        return
    }

    # ------------------ Step 1: Common Input ------------------
	
	# ------------------ POD Selection ------------------
	Write-Host "Select POD:" -ForegroundColor Cyan
	Write-Host "1. POD1"
	Write-Host "2. POD2"
	Write-Host "3. POD4"
	
	$podChoice = Read-Host "Enter option number"
	Log-Step "POD choice entered: '$podChoice'"
	
	switch ($podChoice) {
		"1" { $podName = "POD1" }
		"2" { $podName = "POD2" }
		"3" { $podName = "POD4" }
		default {
			Write-Host "Invalid POD selection!" -ForegroundColor Red
			Log-Step "ERROR: Invalid POD selection: '$podChoice'. Script terminated."
			return
		}
	}
	
	Log-Step "POD selected: $podName"
	# ----------------------------------------------------------------
	
	# Ask user to select environment
	Write-Host "Select Environment:" -ForegroundColor Cyan
	Write-Host "1. GSDEV"
	Write-Host "2. GSQA"
	Write-Host "3. GSUAT"
	Write-Host "4. PATQA"
	Write-Host "5. PATUAT"
	Write-Host "6. PERF"
	Write-Host "7. PROD"
	Write-Host "8. TRAIN"
	
	$envChoice = Read-Host "Enter option number"
	Log-Step "Environment choice entered: '$envChoice'"
	
	# Map selection to folder
	switch ($envChoice) {
		"1" { $envName = "GSDEV" }
		"2" { $envName = "GSQA" }
		"3" { $envName = "GSUAT" }
		"4" { $envName = "PATQA" }
		"5" { $envName = "PATUAT" }
		"6" { $envName = "PERF" }
		"7" { $envName = "PROD" }
		"8" { $envName = "TRAIN" }
		default {
			Write-Host "Invalid selection!" -ForegroundColor Red
			Log-Step "ERROR: Invalid environment selection: '$envChoice'. Script terminated."
			exit
		}
    }
	
	# Build dynamic package directory
	$packagedir = "D:\Packages\COOKIE\$podName\$envName\"
	
	# Validate package directory exists
	if (-not (Test-Path $packagedir)) {
		Write-Host "Package directory does not exist: $packagedir" -ForegroundColor Red
		Log-Step "ERROR: Package base directory not found: $packagedir"
		Read-Host "Press Enter to exit"
		return
	}

	# Show available package folders to assist user
	$availablePackages = Get-ChildItem -Path $packagedir -Directory -ErrorAction SilentlyContinue
	if ($availablePackages.Count -gt 0) {
		Write-Host "`nAvailable packages in '$packagedir':" -ForegroundColor Cyan
		$availablePackages | ForEach-Object { Write-Host "  - $($_.Name)" -ForegroundColor Yellow }
		Write-Host ""
	} else {
		Write-Host "No package folders found in: $packagedir" -ForegroundColor Yellow
		Log-Step "WARN: No package folders found in: $packagedir"
	}

	# Continue existing logic with validation loop
	while ($true) {
		$packagename = Read-Host "Step 1: Enter the RMP Package Name to zip"
		$packagename = $packagename.Trim()

		if ([string]::IsNullOrWhiteSpace($packagename)) {
			Write-Host "Package name cannot be empty. Please enter a valid package name." -ForegroundColor Red
			continue
		}

		Log-Step "Step 1: Package name entered: $packagename"
		$sourceFolder = Join-Path $packagedir $packagename

		if (Test-Path $sourceFolder) {
			Write-Host "Package folder confirmed: $sourceFolder" -ForegroundColor Green
			break
		} else {
			Write-Host "Package folder not found: $sourceFolder" -ForegroundColor Red
			Log-Step "WARN: Package folder not found: $sourceFolder"
			$retry = Read-Host "Do you want to re-enter the package name? (Y/N)"
			if ($retry -notmatch '^[Yy]$') {
				Write-Host "Script terminated by user." -ForegroundColor Red
				Log-Step "User aborted at Step 1: Package folder does not exist."
				Read-Host "Press Enter to exit"
				return
			}
		}
	}

	# ------------------ Switch Log File to Package Name (<BatDir>\Log\<PackageName>.txt) ------------------
	$cleanPkg = ($packagename -replace '[\\/:*?"<>|]', '_').Trim()
	$pkgLogFile = Join-Path $logDir "$cleanPkg.txt"
	if ($logFile -ne $pkgLogFile) {
		if (Test-Path -LiteralPath $logFile) {
			if (Test-Path -LiteralPath $pkgLogFile) {
				Add-Content -Path $pkgLogFile -Value "`r`n`r`n==================== RUN: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ====================`r`n" -ErrorAction SilentlyContinue
				Get-Content -LiteralPath $logFile -Raw | Add-Content -Path $pkgLogFile -NoNewline -ErrorAction SilentlyContinue
				Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
			} else {
				Move-Item -LiteralPath $logFile -Destination $pkgLogFile -Force -ErrorAction SilentlyContinue
			}
		}
		$logFile = $pkgLogFile
		Log-Step "Package name confirmed: '$packagename'. Log file active: $logFile"
	}

	$destinationZip = Join-Path $packagedir "${packagename}_RMP.zip"
	
	Log-Step "Environment selected: $envName"
	Log-Step "Package base directory: $packagedir"
	Log-Step "Source folder path: $sourceFolder"
	Log-Step "Destination ZIP path: $destinationZip"
	
	if ($packageType -eq 'full') {
		Write-Host "\FULL Package Selected. Executing all steps..." -ForegroundColor Cyan
		Log-Step "Package mode: FULL selected. Beginning execution."
	

    # ------------ Step 2: Always Delete FileSplitterUtility and IncomingOutgoingUtilities ---------------

$deleteConfirm = Read-Host "Step 2: Do you want to delete 'FileSplitterUtility' and 'IncomingOutgoingUtilities' folders? (Y/N)"
Log-Step "Step 2: User prompt - Delete 'FileSplitterUtility' and 'IncomingOutgoingUtilities': $deleteConfirm"

if ($deleteConfirm -match '^[Yy]$') {
    $foldersToDelete = @(
        Join-Path $sourceFolder "Consolidated_Package\FileSplitterUtility"
        Join-Path $sourceFolder "Consolidated_Package\IncomingOutgoingUtilities"
    )

    foreach ($folder in $foldersToDelete) {
        if (Test-Path $folder) {
            try {
                Remove-Item -Path $folder -Recurse -Force
                Write-Host "Deleted folder: $folder" -ForegroundColor Yellow
                Log-Step "Deleted folder: $folder"
            } catch {
                Write-Host "Failed to delete folder: $folder - $($_.Exception.Message)" -ForegroundColor Red
                Log-Step "Failed to delete folder: $folder - $($_.Exception.Message)"
            }
        } else {
            Write-Host "Folder not found: $folder" -ForegroundColor DarkYellow
            Log-Step "Folder not found: $folder"
        }
    }
} else {
    Write-Host "Skipping folder deletion..." -ForegroundColor Yellow
    Log-Step "Skipped folder deletion"
}

  # ------------------ Step 3: Confirm Zipping (With Root Folder) ------------------

function Compress-With7Zip {
    param (
        [string]$sourceFolder,
        [string]$destinationZip
    )

    $sevenZip = "C:\Program Files\7-Zip\7z.exe"

    if (-not (Test-Path $sevenZip)) {
        Write-Host "7-Zip not found at: $sevenZip" -ForegroundColor Red
        Log-Step "7-Zip not found at: $sevenZip"
        return
    }

    # Extract the parent folder and the folder name
    $parent = Split-Path $sourceFolder -Parent
    $folderName = Split-Path $sourceFolder -Leaf

    # ¦ Include the root folder (by zipping the folder name from its parent)
    $arguments = "a -tzip `"$destinationZip`" `"$folderName`" -r -mx=1 -mmt=on"

    try {
        Push-Location $parent
        Log-Step "Starting 7-Zip compression: $sourceFolder -> $destinationZip"

        $process = Start-Process -FilePath $sevenZip -ArgumentList $arguments -NoNewWindow -PassThru -Wait

        if ($process.ExitCode -eq 0) {
            Write-Host "`ZIP created (includes root folder): $destinationZip" -ForegroundColor Green
            Log-Step "ZIP created (includes root folder): $destinationZip"
        } else {
            Write-Host "`7-Zip failed with exit code $($process.ExitCode)" -ForegroundColor Red
            Log-Step "7-Zip failed with exit code $($process.ExitCode)"
        }
    } catch {
        Write-Host "`Exception during 7-Zip compression: $($_.Exception.Message)" -ForegroundColor Red
        Log-Step "Exception during 7-Zip compression: $($_.Exception.Message)"
    } finally {
        Pop-Location
    }
}

# Ask user if they want to zip the folder
$zipConfirm = Read-Host "`Step 2: Do you want to ZIP the package now? (Y/N)"
Log-Step "Step 2/3: User prompt - ZIP package now: $zipConfirm"

if ($zipConfirm -match '^[Yy]$') {
    if (Test-Path $sourceFolder) {
        if (Test-Path $destinationZip) {
            Remove-Item $destinationZip -Force
            Write-Host "Deleted existing ZIP: $destinationZip" -ForegroundColor Yellow
            Log-Step "Deleted existing ZIP: $destinationZip"
        }

        Compress-With7Zip -sourceFolder $sourceFolder -destinationZip $destinationZip

    } else {
        Write-Host "Source folder not found: $sourceFolder" -ForegroundColor Red
        Log-Step "Source folder not found: $sourceFolder"
    }
} else {
    Write-Host "Skipping ZIP step..." -ForegroundColor Yellow
    Log-Step "Skipped ZIP step"
}
  

# ------------------ Step 4: Check ZIP File Status ------------------

    $zipPath = $destinationZip
    Log-Step "Step 4: Checking ZIP file status for: $zipPath"

    if (Test-Path $zipPath) {
    $fileInfo = Get-Item $zipPath
    if ($fileInfo.Length -gt 0) {
        Write-Host "`ZIP file created successfully: $zipPath" -ForegroundColor Green
        Log-Step "ZIP file size: $($fileInfo.Length) bytes"
    } else {
        Write-Host "`ZIP file is empty: $zipPath" -ForegroundColor Yellow
        Log-Step "ZIP file is empty: $zipPath"
    }
    } else {
    Write-Host "`ZIP file not found: $zipPath" -ForegroundColor Yellow
    Log-Step "ZIP file not found after skipping/attempt: $zipPath"
    }

# ------------------ Step 5: Validate ZIP File ------------------

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Log-Step "Step 5: Validating ZIP file integrity: $zipPath"

    try {
    [System.IO.Compression.ZipFile]::OpenRead($zipPath).Dispose()
    Write-Host "`ZIP file is valid and can be opened." -ForegroundColor Green
    Log-Step "ZIP validation passed: $zipPath"
    } catch {
    Write-Host "`ZIP file is corrupted or unreadable." -ForegroundColor Red
    Log-Step "ZIP validation failed: $($_.Exception.Message)"
    }

# ------------------ Step 6: List ZIP Contents ------------------

    Log-Step "Step 6: Listing ZIP contents for: $zipPath"
    try {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    Write-Host "`Contents of the ZIP archive:" -ForegroundColor Cyan

    foreach ($entry in $zip.Entries) {
        Write-Host " - $($entry.FullName)"
    }

    Write-Host "`Total Entries: $($zip.Entries.Count)" -ForegroundColor Cyan
    Log-Step "ZIP entries listed: $($zip.Entries.Count)"
    $zip.Dispose()
    } catch {
    Write-Host "Failed to read ZIP contents: $($_.Exception.Message)" -ForegroundColor Red
    Log-Step "Error reading ZIP: $($_.Exception.Message)"
    }

    
    # ------------------ Step 3: Ensure subfolders inside DataBasePackage_KMS and DataBasePackage_PlatForm ------------------

    $confirmEnsureSubfolders = Read-Host "Step 3: Ensure subfolders inside DataBasePackage_KMS,DataBasePackage_PlatForm,DataBasePackage_CoreOps and PostgreSQL_CoreOps ? (Y/N)"
    Log-Step "Step 3: User prompt - Ensure subfolders inside KMS, PlatForm, CoreOps: $confirmEnsureSubfolders"

    if ($confirmEnsureSubfolders -match '^[Yy]$') {
    $subFoldersToCheck = @(
    "Consolidated_Package\DataBasePackage_KMS",
    "Consolidated_Package\DataBasePackage_PlatForm",
    "Consolidated_Package\DataBasePackage_CoreOps"
    "Consolidated_Package\PostgreSQL_CoreOps"
    )

    foreach ($relativePath in $subFoldersToCheck) {
    $fullPath = Join-Path $sourceFolder $relativePath
    if (Test-Path $fullPath) {
    $contents = Get-ChildItem -Path $fullPath -Force
    if ($contents.Count -eq 0) {
    Write-Host "`Folder '$relativePath' is empty." -ForegroundColor Yellow
    Log-Step "Folder empty: $relativePath"
    $confirmCreate = Read-Host "Do you want to create a '1' subfolder inside '$relativePath'? (Y/N)"
    Log-Step "User prompt - Create '1' subfolder in '$relativePath': $confirmCreate"

    if ($confirmCreate -match '^[Yy]$') {
    $nestedFolder = Join-Path $fullPath "1"
    if (!(Test-Path $nestedFolder)) {
    try {
        New-Item -Path $nestedFolder -ItemType Directory -ErrorAction Stop | Out-Null
        Write-Host "Created folder: $nestedFolder" -ForegroundColor Cyan
        Log-Step "Created subfolder: $nestedFolder inside empty $relativePath"
    } catch {
        Write-Host "Failed to create folder $nestedFolder - $($_.Exception.Message)" -ForegroundColor Red
        Log-Step "Failed to create subfolder: $nestedFolder - $($_.Exception.Message)"
    }
    } else {
    Write-Host "Subfolder already exists: $nestedFolder" -ForegroundColor Yellow
    Log-Step "Subfolder already exists: $nestedFolder"
    }
    } else {
    Write-Host "Skipped creating '1' folder inside: $relativePath" -ForegroundColor Yellow
    Log-Step "User skipped creating '1' in: $relativePath"
    }
    } else {
    Write-Host "$relativePath already contains files or folders. No need to create '1'." -ForegroundColor Green
    Log-Step "Skipped creation: $relativePath is not empty ($($contents.Count) items)"
    }
    } else {
    Write-Host "Folder does not exist: $relativePath" -ForegroundColor Red
    Log-Step "Skipped: $relativePath not found"
    }
    }
    } else {
    Write-Host "Skipped Step 3 - Ensuring subfolders in KMS/Platform folders." -ForegroundColor Yellow
    Log-Step "User skipped Step 3 - Ensuring subfolders in KMS/Platform folders"
    }

    # ------------------ Step 4: Confirm Deletion of Unwanted Items ------------------

    $proceedDelete = Read-Host "Step 4: Do you want to delete unwanted files/folders from the package? (Y/N)"
    Log-Step "Step 4: User prompt - Delete unwanted files/folders from package: $proceedDelete"
    if ($proceedDelete -notmatch '^[Yy]$') {
    Write-Host "Skipping deletion step..."
    Log-Step "Skipped deletion step"
    } else {
    $deletedItems = @()
    $deleteList = @(
        "\Consolidated_Package\Delta_Changes",
        "\Consolidated_Package\FileSplitterUtility",
        "\Consolidated_Package\IncomingOutgoingUtilities",
        "\Consolidated_Package\Scale_Startup",
        "\Consolidated_Package\WCFServer\CoreCardServices\connectionStrings_Master.config",
        "\Consolidated_Package\WCFServer\CoreCardServices\Web_Master.config",
        "\Consolidated_Package\WCFServer\CoreCardServices\Web_WithValue.config",
        "\Consolidated_Package\WCFServer\CoreCardServices\Log",
        "\Consolidated_Package\WCFServer\WCF\Log",
        "\Consolidated_Package\WCFServer\WCF\Web_Master.config",
        "\Consolidated_Package\WCFServer\WCF\Web_WithValue.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\appSettings_Master.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\appSettings_WithValue.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\connectionStrings_Master.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\connectionStrings_WithValue.config",
        "\Consolidated_Package\WebServer\DBBWEB\Web_Master.config",
        "\Consolidated_Package\WebServer\Services\Web_Master.config",
        "\Consolidated_Package\WebServer\Services\CoreCardServicesGateway\Web_delta.config",
        "\Consolidated_Package\WebServer\Services\CoreCardServicesGateway\Web_Master.config",
        "\Consolidated_Package\WebServer\Services\CoreCardServicesGateway\Web_WithValue.config",
        #"\Consolidated_Package\WebServer\CoreCredit\Web_Master.config",
        #"\Consolidated_Package\WebServer\CoreCredit\Web_WithValue.config",
        "\Consolidated_Package\WebServer\CoreCredit",
        "\Consolidated_Package\CoreCredit\Web_WithValue.config",
        "\Consolidated_Package\CoreCredit\Log",
        "\Consolidated_Package\WebServer\ScaleService",
        "\Consolidated_Package\BatchScripts\CoreAuth\Log",
        "\Consolidated_Package\BatchScripts\CoreAuth\CoreAuthSetup_Full.bat",
        "\Consolidated_Package\BatchScripts\CoreIssue\Log",
        "\Consolidated_Package\BatchScripts\CoreIssue\OrigionalFileBackup",
        "\Consolidated_Package\BatchScripts\CoreIssue\SetupCI_Full.bat",
        "\Consolidated_Package\BatchScripts\CoreIssue\SetupCIPy_Full.ini",
        "\Consolidated_Package\ReportDelivery\ReportDelivery\PDF_Kafka",
        "\Package\PlaceHolderFiles.zip",
        "\Package\PlaceHolderXlsFiles.zip",
        "\Package\ReleaseItem.zip",
        "\Package\KMS.zip",
        "\Package\CoreOpsAPIServer.zip",
		"\Package\CoreOpsWebServer.zip",
        "\Package\DataBasePackage_CoreOps.zip",
        "\Package\PostgreSQL_CoreOps.zip",
        "\Consolidated_Package_Delta_Merge.txt",
        "\Consolidated_Package\TraceFiles\CoreIssue\Log",
        "\Consolidated_Package\TraceFiles\CoreIssue\OrigionalFileBackup",
        "\Consolidated_Package\TraceFiles\CoreAuth\Log",
        "\Consolidated_Package\TraceFiles\CoreAuth\OrigionalFileBackup",
        "\Consolidated_Package\CoreCredit\Web_Master.config",
        "\Consolidated_Package\CoreCredit\Web_delta.config"
    )

    Write-Host "Deleting unwanted files/folders (confirmation required for each)..."
    Log-Step "Started deleting unwanted files"

    foreach ($relativePath in $deleteList) {
    $fullPath = Join-Path $sourceFolder $relativePath.TrimStart('\')
    if (Test-Path $fullPath) {
    $confirmDel = Read-Host "`Do you want to delete:$fullPath(Y/N)"
    Log-Step "User prompt - Delete ${fullPath} - Response: $confirmDel"
    if ($confirmDel -match '^[Yy]$') {
    try {
    if ((Get-Item $fullPath).PSIsContainer) {
    Remove-Item -Path $fullPath -Recurse -Force
    } else {
    Remove-Item -Path $fullPath -Force
    }
    Write-Host "Deleted: $fullPath"
    Log-Step "Deleted: $fullPath"
    $deletedItems += $fullPath
    } catch {
    Write-Host "Failed to delete: $fullPath - $_"
    Log-Step "Failed to delete: $fullPath - $_"
    }
    } else {
    Write-Host "Skipped: $fullPath"
    Log-Step "Skipped deletion: $fullPath"
    }
    } else {
    Write-Host "Not found: $fullPath"
    Log-Step "Not found: $fullPath"
    }
    }

    if ($deletedItems.Count -gt 0) {
        Log-Step "Total items deleted: $($deletedItems.Count)"
    } else {
        Log-Step "No items were deleted."
    }
    }

    

    # ------------------ Step 5: Zip each subfolder in Consolidated_Package ------------------

    $confirmZipEach = Read-Host "Step 5: Do you want to ZIP each folder inside 'Consolidated_Package' to 'Package'? (Y/N)"
    Log-Step "Step 5: User prompt - ZIP each folder inside 'Consolidated_Package' to 'Package': $confirmZipEach"
    if ($confirmZipEach -match '^[Yy]$') {
    $consolidatedPath = Join-Path $sourceFolder "Consolidated_Package"
    $packagePath      = Join-Path $sourceFolder "Package"

    if (!(Test-Path $packagePath)) {
    New-Item -ItemType Directory -Path $packagePath | Out-Null
    Log-Step "Created folder: $packagePath"
    }

    if (Test-Path $consolidatedPath) {
    $folderCount = (Get-ChildItem -Path $consolidatedPath -Directory).Count
    $originalFileCount = (Get-ChildItem -Path $consolidatedPath -Recurse -File).Count

    Write-Host "`Consolidated_Package contains $folderCount folders and $originalFileCount files." -ForegroundColor Cyan
    Log-Step "Consolidated_Package contains $folderCount folders and $originalFileCount files"

    $zippedFilesTotal = 0
    $zipCount = 0

    Get-ChildItem -Path $consolidatedPath -Directory | ForEach-Object {
    $folderName = $_.Name
    $folderPath = $_.FullName
    $zipFile    = Join-Path $packagePath "$folderName.zip"

    try {
    Log-Step "Compressing folder '$folderName' into '$zipFile'..."
    Compress-Archive -Path $folderPath -DestinationPath $zipFile -Force
    Write-Host "Zipped: $folderName => $zipFile" -ForegroundColor Green
    Log-Step "Zipped: $folderPath => $zipFile"
    $zipCount++

    # ----------------Count files in this folder---------------------------------------

    $folderFiles = (Get-ChildItem -Path $folderPath -Recurse -File).Count
    $zippedFilesTotal += $folderFiles

    #----------- ---Validate ZIP--------------------

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
    [System.IO.Compression.ZipFile]::OpenRead($zipFile).Dispose()
    Write-Host "ZIP is valid: $zipFile" -ForegroundColor Green
    Log-Step "ZIP validated: $zipFile"
    } catch {
    Write-Host "ZIP invalid: $zipFile - $($_.Exception.Message)" -ForegroundColor Red
    Log-Step "ZIP validation failed: $zipFile - $($_.Exception.Message)"
    }
    } catch {
                Write-Host "Failed to zip: $folderPath - $($_.Exception.Message)" -ForegroundColor Red
    Log-Step "ERROR: Failed to zip $folderPath - $($_.Exception.Message)"
    }
    }

    $totalZipFiles = (Get-ChildItem -Path $packagePath -Filter *.zip).Count
    $actualZippedFileCount = (Get-ChildItem -Path $packagePath -Recurse -File).Count

    Write-Host "`Package folder contains $totalZipFiles zip files and $actualZippedFileCount total files." -ForegroundColor Cyan
    Write-Host "Total original files zipped from Consolidated_Package: $zippedFilesTotal" -ForegroundColor Cyan

    Log-Step "Package zip count: $totalZipFiles, total zipped files: $zippedFilesTotal"
    Log-Step "All subfolders zipped from Consolidated_Package"
    } else {
    Write-Host "Consolidated_Package folder not found: $consolidatedPath" -ForegroundColor Red
    Log-Step "ERROR: Consolidated_Package folder not found: $consolidatedPath"
    }
    } else {
    Write-Host "Skipped Step 5 - Zipping each subfolder." -ForegroundColor Yellow
    Log-Step "User skipped Step 5"
    }

    # ------------------ Step 6: Validate Items in Package ------------------

    $confirmValidate = Read-Host "Step 6: Do you want to validate expected items in 'Package'? (Y/N)"
    Log-Step "Step 6: User prompt - Validate expected items in 'Package': $confirmValidate"
    if ($confirmValidate -match '^[Yy]$') {

    if ($packagedir -match 'JAZZ') {
    $expectedItemsFile = "D:\Packages\IMP\JAZZ_items.txt"
    }
    elseif ($packagedir -match 'COOKIE') {
    $expectedItemsFile = "D:\Packages\IMP\Cookie_items.txt"
    }
    else {
    Write-Host "Could not determine expected items file based on packagedir: $packagedir" -ForegroundColor Red
    Log-Step "Unable to determine expectedItemsFile. Unknown path: $packagedir"
    return
    }

    $package = Join-Path $sourceFolder "Package"

    if (!(Test-Path $expectedItemsFile)) {
    Write-Host "Expected items file not found: $expectedItemsFile" -ForegroundColor Red
    Log-Step "Expected items file not found: $expectedItemsFile"
    }
    elseif (!(Test-Path $package)) {
    Write-Host "Package folder not found: $package" -ForegroundColor Red
    Log-Step "Package folder not found: $package"
    }
    else {
    $expectedItems = Get-Content -Path $expectedItemsFile | Where-Object { $_ -ne '' }

    # ¦ Print all expected items and their count
    Write-Host "Expected items from file: $expectedItemsFile" -ForegroundColor Cyan
    $expectedItems | ForEach-Object { Write-Host "- $_" }
    Write-Host "`Total expected items: $($expectedItems.Count)" -ForegroundColor Green
    Log-Step "Expected items loaded from $expectedItemsFile. Count: $($expectedItems.Count)"

    $receivedFiles = Get-ChildItem -Path $package -File | Select-Object -ExpandProperty Name

    $missingItems = $expectedItems | Where-Object { $_ -notin $receivedFiles }
    $extraItems   = $receivedFiles | Where-Object { $_ -notin $expectedItems }

    if ($missingItems.Count -eq 0) {
    Write-Host "All expected items are present in the package." -ForegroundColor Green
    Log-Step "All expected items are present in 'Package'"
    } else {
    Write-Host "Missing items in the package:" -ForegroundColor Red
    $missingItems | ForEach-Object { Write-Host "- $_" -ForegroundColor Red }
    Write-Host "Total missing: $($missingItems.Count)" -ForegroundColor Red
    Log-Step "Missing items in 'Package': $($missingItems -join ', ')"
    }

    if ($extraItems.Count -gt 0) {
    Write-Host "Extra files found in the package:" -ForegroundColor Yellow
    $extraItems | ForEach-Object { Write-Host "+ $_" -ForegroundColor Yellow }
    Write-Host "Total extra: $($extraItems.Count)" -ForegroundColor Yellow
    Log-Step "Extra items found in 'Package': $($extraItems -join ', ')"
    } else {
    Log-Step "No extra files found in 'Package'"
    }
    }
    }
    else {
    Write-Host "Skipped item validation step."
    Log-Step "Skipped validation of expected items in 'Package'"
    }

    # ------------------ Step 7: Zip the Package Folder--------------------

    function Compress-With7Zip {
    param (
        [string]$sourceFolder,    # Full path to 'Package'
        [string]$destinationZip,  # Full path to 'Package.zip'
        [int]$compressionLevel = 1
    )

    $sevenZip = "C:\Program Files\7-Zip\7z.exe"
    if (-not (Test-Path $sevenZip)) {
        $sevenZip = "C:\Program Files (x86)\7-Zip\7z.exe"
    }

    if (-not (Test-Path $sevenZip)) {
        Write-Host "7-Zip not found on system." -ForegroundColor Red
        Log-Step "ERROR: 7-Zip not found."
        return
    }

    if (-not (Test-Path $sourceFolder)) {
        Write-Host "Source folder not found: $sourceFolder" -ForegroundColor Red
        Log-Step "ERROR: Source folder not found: $sourceFolder"
        return
    }

    $parentDir  = Split-Path -Path $sourceFolder -Parent
    $folderName = Split-Path -Path $sourceFolder -Leaf

    try {
        Push-Location $parentDir
        Write-Host "Zipping only '$folderName' into '$destinationZip'..." -ForegroundColor Cyan
        Log-Step "Starting 7-Zip compression for '$folderName' into '$destinationZip' (Level: $compressionLevel)"

        # ¦ Pass arguments as an array to avoid quoting problems
        $arguments = @(
            "a",                     # Add to archive
            "-tzip",                 # Format: ZIP
            $destinationZip,         # Destination archive
            $folderName,              # Folder to add
            "-mx=$compressionLevel", # Compression level
            "-mmt=on"                 # Multi-threading
        )

        $process = Start-Process -FilePath $sevenZip -ArgumentList $arguments -NoNewWindow -PassThru -Wait

        if ($process.ExitCode -eq 0) {
            Write-Host "ZIP created successfully: $destinationZip" -ForegroundColor Green
            Log-Step "ZIP created successfully: $destinationZip"
        } else {
            Write-Host "7-Zip failed with exit code $($process.ExitCode)" -ForegroundColor Red
            Log-Step "7-Zip failed with exit code $($process.ExitCode)"
        }
    } catch {
        Write-Host "Exception during compression: $($_.Exception.Message)" -ForegroundColor Red
        Log-Step "7-Zip compression error: $($_.Exception.Message)"
    } finally {
        Pop-Location
    }
}

# ------------------ Prompt and run Step 8 ------------------

    $confirmZipFinal = Read-Host "Step 8: Do you want to ZIP the final 'Package' folder into 'Package.zip'? (Y/N)"
    Log-Step "Step 8: User prompt - ZIP final 'Package' folder into 'Package.zip': $confirmZipFinal"

    if ($confirmZipFinal -match '^[Yy]$') {
    $packageFolder = Join-Path $sourceFolder "Package"
    $zipFile = Join-Path $sourceFolder "Package.zip"

    if (Test-Path $zipFile) {
        Remove-Item $zipFile -Force
        Write-Host "Deleted existing Package.zip..." -ForegroundColor Yellow
        Log-Step "Deleted existing Package.zip before creating new archive."
    }

    Compress-With7Zip -sourceFolder $packageFolder -destinationZip $zipFile -compressionLevel 1

    # Validate ZIP
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::OpenRead($zipFile).Dispose()
        Write-Host "ZIP file is valid and can be opened." -ForegroundColor Green
        Log-Step "ZIP validation passed for: $zipFile"
    } catch {
        Write-Host "ZIP file is corrupted or unreadable." -ForegroundColor Red
        Log-Step "ZIP validation failed: $($_.Exception.Message)"
    }
    } else {
    Write-Host "Skipped zipping the final Package folder." -ForegroundColor Yellow
    Log-Step "Skipped zipping final Package folder"
    }


    # ------------------ Step 9: Force Delete 'Consolidated_Package' and 'Package' folders ------------------

$confirmDeleteFolders = Read-Host "Step 9: Do you want to delete both 'Consolidated_Package' and 'Package' folders? (Y/N)"
Log-Step "Step 9: User prompt - Delete 'Consolidated_Package' and 'Package' folders: $confirmDeleteFolders"

if ($confirmDeleteFolders -match '^[Yy]$') {

    if (-not (Test-Path $sourceFolder)) {
        Write-Host "Source folder does not exist: $sourceFolder. Skipping deletion." -ForegroundColor Yellow
        Log-Step "Source folder missing: $sourceFolder. Skipped deletion."
    } else {
        $foldersToDelete = @("Consolidated_Package", "Package")

        foreach ($folder in $foldersToDelete) {
            $fullPath = Join-Path $sourceFolder $folder
            Remove-FolderRobustly -folderPath $fullPath
        }
    }

} else {
    Write-Host "Skipped folder deletion." -ForegroundColor Yellow
    Log-Step "Skipped deletion of folders"
}  
    
    # ------------------ Step 10: Checksum Generation ------------------

    $confirmChecksum = Read-Host "Step 10: Do you want to generate checksum of Package.zip? (Y/N)"
    Log-Step "Step 10: User prompt - Generate checksum of Package.zip: $confirmChecksum"

    if ($confirmChecksum -match '^[Yy]$') {
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"

    $zipFile = Join-Path $sourceFolder "Package.zip"
    $hashOutputFile = Join-Path $sourceFolder "CCpackage_hash_$timestamp.txt"

    Write-Host "Task 1 Started - Generating SHA256 hash of Package.zip (CoreCard Package)" -ForegroundColor Green
    Write-Host "Target path      : $sourceFolder"
    Write-Host "Output hash file : $hashOutputFile"
    Log-Step "Generating SHA256 hash of Package.zip: $zipFile"

    if (Test-Path $zipFile) {
    Write-Host "Package.zip found at: $zipFile" -ForegroundColor Cyan
    try {
    Write-Host "Computing SHA256 hash..."
    $hash = Get-FileHash -Path $zipFile -Algorithm SHA256
    $hash.Hash | Out-File -FilePath $hashOutputFile -Encoding utf8

    Write-Host "SHA256 hash saved to file: $hashOutputFile" -ForegroundColor Green
    Write-Host "Hash value: $($hash.Hash)" -ForegroundColor Yellow
    Log-Step "SHA256 Hash computed: $($hash.Hash)"
    Log-Step "Checksum generated and saved to $hashOutputFile"
    } catch {
    Write-Host "ERROR: Failed to compute hash. Exception: $_" -ForegroundColor Red
    Log-Step "Failed to generate hash: $_"
    }
    } else {
    Write-Host "ERROR: Package.zip not found in path: $sourceFolder" -ForegroundColor Red
    Log-Step "Package.zip not found in $sourceFolder"
    }
    } else {
    Write-Host "Skipped checksum generation." -ForegroundColor Yellow
    Log-Step "User skipped checksum generation."
    }

    # ------------------ Step 11: List All Files and Folders in Package Root ------------------

$intentFileAvailable = $false
$releaseNotesAvailable = $false

$confirmFinalCheck = Read-Host "Step 11: Do you want to List All Files and Folders in Package Root? (Y/N)"
Log-Step "Step 11: User prompt - List All Files and Folders in Package Root: $confirmFinalCheck"

if ($confirmFinalCheck -match '^[Yy]$') {

    Write-Host "Listing all files and folders in the package root folder: $sourceFolder" -ForegroundColor Cyan
    Log-Step "Listing all files and folders in $sourceFolder"

    if (Test-Path $sourceFolder) {

        $allItems = Get-ChildItem -Path $sourceFolder

        if ($allItems.Count -eq 0) {

            Write-Host "No files or folders found in $sourceFolder" -ForegroundColor Yellow
            Log-Step "No files or folders found in $sourceFolder"

        }
        else {

            foreach ($item in $allItems) {

                $type = if ($item.PSIsContainer) { "Folder" } else { "File" }

                Write-Host "$type`t$item.Name"
            }

            Write-Host "Total Items Found: $($allItems.Count)" -ForegroundColor Cyan
            Log-Step "Total items listed in $sourceFolder $($allItems.Count)"

            # ---------------------------------------------------------
            # Check for Intent Files ZIP in Package Root
            # ---------------------------------------------------------

            $intentFiles = Get-ChildItem -Path $sourceFolder -Filter "*_IntentFiles.zip" -File -ErrorAction SilentlyContinue

            if ($intentFiles.Count -gt 0) {

                $intentFileAvailable = $true

                Write-Host ""
                Write-Host "Intent File Found:" -ForegroundColor Green

                foreach ($intentFile in $intentFiles) {
                    Write-Host "  $($intentFile.Name)" -ForegroundColor Green
                    Log-Step "Intent file found: $($intentFile.FullName)"
                }

            }
            else {

                $intentFileAvailable = $false

                Write-Host ""
                Write-Host "Intent file is NOT available in the package root folder." -ForegroundColor Red
                Log-Step "Intent file *_IntentFiles.zip NOT found in package root: $sourceFolder"

                # ---------------------------------------------------------
                # Popup Message
                # ---------------------------------------------------------

                Add-Type -AssemblyName PresentationFramework

                [System.Windows.MessageBox]::Show(
                    "Intent file is not available in the package root folder.`n`nPlease keep/copy the *_IntentFiles.zip file into the package root folder.`n`nStep 12 will NOT be executed until the Intent File is available.",
                    "Intent File Not Found",
                    [System.Windows.MessageBoxButton]::OK,
                    [System.Windows.MessageBoxImage]::Warning
                ) | Out-Null
            }

            # ---------------------------------------------------------
            # Check for Release Notes TXT in Package Root
            # ---------------------------------------------------------

            $releaseNotesFiles = Get-ChildItem -Path $sourceFolder -Filter "Release Notes RD CreditCloudStatementing-*.txt" -File -ErrorAction SilentlyContinue

            if ($releaseNotesFiles.Count -gt 0) {

                $releaseNotesAvailable = $true

                Write-Host ""
                Write-Host "Release Notes File Found:" -ForegroundColor Green

                foreach ($releaseNotesFile in $releaseNotesFiles) {
                    Write-Host "  $($releaseNotesFile.Name)" -ForegroundColor Green
                    Log-Step "Release Notes file found: $($releaseNotesFile.FullName)"
                }

            }
            else {

                $releaseNotesAvailable = $false

                Write-Host ""
                Write-Host "Release Notes file is NOT available in the package root folder." -ForegroundColor Red
                Log-Step "Release Notes file Release Notes RD CreditCloudStatementing-*.txt NOT found in package root: $sourceFolder"

                # ---------------------------------------------------------
                # Popup Message
                # ---------------------------------------------------------

                Add-Type -AssemblyName PresentationFramework

                [System.Windows.MessageBox]::Show(
                    "Release Notes file is not available in the package root folder.`n`nPlease keep/copy the Release Notes RD CreditCloudStatementing-*.txt file into the package root folder.`n`nStep 12 will NOT be executed until the Release Notes file is available.",
                    "Release Notes File Not Found",
                    [System.Windows.MessageBoxButton]::OK,
                    [System.Windows.MessageBoxImage]::Warning
                ) | Out-Null
            }
        }

    }
    else {

        $intentFileAvailable = $false
        $releaseNotesAvailable = $false

        Write-Host "Source folder not found: $sourceFolder" -ForegroundColor Red
        Log-Step "Source folder not found while listing: $sourceFolder"

        Add-Type -AssemblyName PresentationFramework

        [System.Windows.MessageBox]::Show(
            "Package root folder was not found:`n`n$sourceFolder`n`nStep 12 will NOT be executed.",
            "Package Root Not Found",
            [System.Windows.MessageBoxButton]::OK,
            [System.Windows.MessageBoxImage]::Error
        ) | Out-Null
    }

}
else {

    $intentFileAvailable = $false
    $releaseNotesAvailable = $false

    Write-Host "Skipped listing of files and folders in package root folder." -ForegroundColor Yellow
    Log-Step "Skipped listing of items in $sourceFolder"

    Write-Host ""
    Write-Host "Step 12 will NOT be executed because Step 11 was skipped." -ForegroundColor Yellow
    Log-Step "Step 12 will NOT be executed because Step 11 was skipped."
}


# ------------------ Step 12: Zip the Main Package Folder (Faster using 7-Zip) ------------------

if ($intentFileAvailable -and $releaseNotesAvailable) {

    Write-Host ""
    Write-Host "Intent File and Release Notes are available. Proceeding with Step 12..."  -ForegroundColor Green
    Log-Step "Intent File and Release Notes verified. Proceeding with Step 12."

    # ---------------------------------------------------------
    # Function: Create Fast ZIP using 7-Zip
    # ---------------------------------------------------------

    function Create-FastZipWith7Zip {
        param (
            [string]$SourceFolder,
            [string]$ZipPath
        )

        $sevenZip = "C:\Program Files\7-Zip\7z.exe"

        if (-not (Test-Path $sevenZip)) {
            Write-Host "7-Zip not found at: $sevenZip" -ForegroundColor Red
            Log-Step "7-Zip not found at: $sevenZip"
            return $false
        }

        # Extract folder information
        $parent     = Split-Path $SourceFolder -Parent
        $folderName = Split-Path $SourceFolder -Leaf

        # Build 7-Zip arguments
        # Includes the root package folder
        $arguments = "a -tzip `"$ZipPath`" `"$folderName`" -r -mx=1 -mmt=on"

        try {

            Push-Location $parent

            Write-Host "Starting fast ZIP using 7-Zip..." -ForegroundColor Cyan
            Write-Host "Source : $SourceFolder" -ForegroundColor Cyan
            Write-Host "Output : $ZipPath" -ForegroundColor Cyan

            Log-Step "Starting 7-Zip compression."
            Log-Step "Source folder: $SourceFolder"
            Log-Step "ZIP path: $ZipPath"

            $process = Start-Process `
                -FilePath $sevenZip `
                -ArgumentList $arguments `
                -NoNewWindow `
                -PassThru `
                -Wait

            if ($process.ExitCode -eq 0) {

                if (Test-Path $ZipPath) {

                    Write-Host "ZIP created successfully: $ZipPath" -ForegroundColor Green
                    Log-Step "ZIP created successfully using 7-Zip: $ZipPath"

                    return $true

                }
                else {

                    Write-Host "7-Zip completed, but ZIP file was not found." -ForegroundColor Red
                    Log-Step "7-Zip completed but ZIP file was not found: $ZipPath"

                    return $false
                }

            }
            else {

                Write-Host "7-Zip failed with exit code $($process.ExitCode)" -ForegroundColor Red
                Log-Step "7-Zip failed with exit code $($process.ExitCode)"

                return $false
            }

        }
        catch {

            Write-Host "Exception during ZIP: $($_.Exception.Message)" -ForegroundColor Red
            Log-Step "Exception during 7-Zip: $($_.Exception.Message)"

            return $false
        }
        finally {

            Pop-Location
        }
    }


    # ---------------------------------------------------------
    # Prompt user to confirm ZIP creation
    # ---------------------------------------------------------

    $confirmManualZip = Read-Host "Step 12: Do you want to ZIP the full '$packagename' folder now? (Y/N)"
    Log-Step "Step 12: User prompt - ZIP full '$packagename' folder: $confirmManualZip"

    if ($confirmManualZip -match '^[Yy]$') {

        $manualSourceFolder = $sourceFolder
        $manualZipFile      = "$manualSourceFolder.zip"

        Log-Step "User confirmed to zip the full package folder: $manualSourceFolder"

        if (Test-Path $manualSourceFolder) {

            try {

                # -------------------------------------------------
                # Remove existing ZIP if present
                # -------------------------------------------------

                if (Test-Path $manualZipFile) {

                    Remove-Item $manualZipFile -Force

                    Write-Host "Deleted existing ZIP: $manualZipFile" -ForegroundColor Yellow
                    Log-Step "Deleted existing ZIP: $manualZipFile"
                }


                # -------------------------------------------------
                # Create ZIP using 7-Zip
                # -------------------------------------------------

                $zipCreated = Create-FastZipWith7Zip `
                    -SourceFolder $manualSourceFolder `
                    -ZipPath $manualZipFile


                # -------------------------------------------------
                # Validate ZIP only if creation succeeded
                # -------------------------------------------------

                if ($zipCreated -and (Test-Path $manualZipFile)) {

                    try {

                        Add-Type -AssemblyName System.IO.Compression.FileSystem

                        $zipArchive = [System.IO.Compression.ZipFile]::OpenRead($manualZipFile)

                        $zipArchive.Dispose()

                        Write-Host ""
                        Write-Host "ZIP file is valid and can be opened." -ForegroundColor Green
                        Write-Host "ZIP File: $manualZipFile" -ForegroundColor Green

                        Log-Step "ZIP validation passed for: $manualZipFile"

                    }
                    catch {

                        Write-Host ""
                        Write-Host "ZIP file is corrupted or unreadable." -ForegroundColor Red
                        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red

                        Log-Step "ZIP validation failed: $($_.Exception.Message)"
                    }

                }
                else {

                    Write-Host ""
                    Write-Host "ZIP creation failed. ZIP validation skipped." -ForegroundColor Red

                    Log-Step "ZIP creation failed. ZIP validation skipped."
                }

            }
            catch {

                Write-Host "Failed to zip package folder: $($_.Exception.Message)" -ForegroundColor Red
                Log-Step "ERROR: Failed to zip full folder - $($_.Exception.Message)"
            }

        }
        else {

            Write-Host "Source folder not found: $manualSourceFolder" -ForegroundColor Red
            Log-Step "ERROR: Source folder not found: $manualSourceFolder"
        }

    }
    else {

        Write-Host "Skipped zipping full package folder." -ForegroundColor Yellow
        Log-Step "User skipped zipping full package folder"
    }


    # ---------------------------------------------------------
    # Step 12 completed
    # ---------------------------------------------------------

    Log-Step "Step 12 completed."
    Write-Host ""
    Write-Host "Step 12 completed." -ForegroundColor Green

}
else {

    # ---------------------------------------------------------
    # Intent File Missing - Step 12 MUST NOT RUN
    # ---------------------------------------------------------

    Write-Host ""
    Write-Host "====================================================" -ForegroundColor Red
    Write-Host "Step 12 SKIPPED" -ForegroundColor Red
    Write-Host "====================================================" -ForegroundColor Red

    Write-Host ""
    if (-not $intentFileAvailable -and -not $releaseNotesAvailable) {
        Write-Host "Reason: *_IntentFiles.zip and Release Notes RD CreditCloudStatementing-*.txt are not available in the package root folder." -ForegroundColor Yellow
        Write-Host "Please keep/copy both files into the package root folder." -ForegroundColor Yellow
        Log-Step "Step 12 SKIPPED because both Intent File and Release Notes were not found in package root."
    }
    elseif (-not $intentFileAvailable) {
        Write-Host "Reason: *_IntentFiles.zip is not available in the package root folder." -ForegroundColor Yellow
        Write-Host "Please keep/copy the Intent File into the package root folder." -ForegroundColor Yellow
        Log-Step "Step 12 SKIPPED because *_IntentFiles.zip was not found in package root."
    }
    else {
        Write-Host "Reason: Release Notes RD CreditCloudStatementing-*.txt is not available in the package root folder." -ForegroundColor Yellow
        Write-Host "Please keep/copy the Release Notes file into the package root folder." -ForegroundColor Yellow
        Log-Step "Step 12 SKIPPED because Release Notes file was not found in package root."
    }
    Write-Host ""

}

    # ------------------ Step 13: SFTP Upload via WinSCP ------------------
    Invoke-WinSCPUpload -packageFolder $sourceFolder -packageBaseDir $packagedir -packageName $packagename
    
    ###==================FUll Done====================###
    Log-Step "FULL Package script completed successfully. Log saved to: $logFile"
    Write-Host ""
    Write-Host "FULL Package script completed successfully." -ForegroundColor Green
    Write-Host "Log saved to: $logFile" -ForegroundColor Cyan
    Write-Host ""
    
    } elseif ($packageType -eq 'patch') {
    Write-Host "\PATCH Package Selected. Executing all steps except Step 6 (validation)..." -ForegroundColor Cyan
    Log-Step "Package mode: PATCH selected. Beginning execution."

     # ------------ Always Delete FileSplitterUtility and IncomingOutgoingUtilities ---------------

$deleteConfirm = Read-Host "Step 1: Do you want to delete 'FileSplitterUtility' and 'IncomingOutgoingUtilities' folders? (Y/N)"
Log-Step "Step 1: User prompt - Delete 'FileSplitterUtility' and 'IncomingOutgoingUtilities': $deleteConfirm"

if ($deleteConfirm -match '^[Yy]$') {
    $foldersToDelete = @(
        Join-Path $sourceFolder "Consolidated_Package\FileSplitterUtility"
        Join-Path $sourceFolder "Consolidated_Package\IncomingOutgoingUtilities"
    )

    foreach ($folder in $foldersToDelete) {
        if (Test-Path $folder) {
            try {
                Remove-Item -Path $folder -Recurse -Force
                Write-Host "Deleted folder: $folder" -ForegroundColor Yellow
                Log-Step "Deleted folder: $folder"
            } catch {
                Write-Host "Failed to delete folder: $folder - $($_.Exception.Message)" -ForegroundColor Red
                Log-Step "Failed to delete folder: $folder - $($_.Exception.Message)"
            }
        } else {
            Write-Host "Folder not found: $folder" -ForegroundColor DarkYellow
            Log-Step "Folder not found: $folder"
        }
    }
} else {
    Write-Host "Skipping folder deletion..." -ForegroundColor Yellow
    Log-Step "Skipped folder deletion"
}

    # ------------------ Step 2: Confirm Zipping ------------------

$zipConfirm = Read-Host "Step 2: Do you want to ZIP the package now? (Y/N)"
Log-Step "Step 2: User prompt - ZIP package now: $zipConfirm"

if ($zipConfirm -match '^[Yy]$') {
    if (Test-Path $sourceFolder) {
        if (Test-Path $destinationZip) {
            Remove-Item $destinationZip -Force
            Write-Host "Deleted existing ZIP: $destinationZip" -ForegroundColor Yellow
            Log-Step "Deleted existing ZIP: $destinationZip"
        }

        try {
            # Create ZIP with 7-Zip including the root folder
            $7zipPath = "C:\Program Files\7-Zip\7z.exe"
            if (-not (Test-Path $7zipPath)) {
                throw "7-Zip not found at path: $7zipPath"
            }

            $parentDir = Split-Path $sourceFolder
            $rootFolderName = Split-Path $sourceFolder -Leaf

            $arguments = @("a", "-tzip", "`"$destinationZip`"", "`"$rootFolderName\*`"")

            Push-Location $parentDir
            Log-Step "Starting 7-Zip compression: $sourceFolder -> $destinationZip"
            $process = Start-Process -FilePath $7zipPath -ArgumentList $arguments -NoNewWindow -PassThru -Wait
            Pop-Location

            if ($process.ExitCode -eq 0) {
                Write-Host "Package folder zipped to: $destinationZip" -ForegroundColor Green
                Log-Step "Package folder zipped to: $destinationZip"
            } else {
                throw "7-Zip failed with exit code $($process.ExitCode)"
            }
        } catch {
            Write-Host "Failed to create ZIP archive: $($_.Exception.Message)" -ForegroundColor Red
            Log-Step "Failed to create ZIP: $($_.Exception.Message)"
        }
    } else {
        Write-Host "Source folder not found: $sourceFolder" -ForegroundColor Red
        Log-Step "Source folder not found: $sourceFolder"
    }
} else {
    Write-Host "Skipping ZIP step..." -ForegroundColor Yellow
    Log-Step "Skipped ZIP step"
}


    # ------------------ Step 3: Check ZIP File Status ------------------

    $zipPath = $destinationZip
    Log-Step "Step 3: Checking ZIP file status for: $zipPath"

    if (Test-Path $zipPath) {
    $fileInfo = Get-Item $zipPath
    if ($fileInfo.Length -gt 0) {
    Write-Host "ZIP file created successfully: $zipPath" -ForegroundColor Green
    Log-Step "ZIP file size: $($fileInfo.Length) bytes"
    } else {
    Write-Host "ZIP file is empty: $zipPath" -ForegroundColor Yellow
    Log-Step "ZIP file is empty: $zipPath"
    }
    } else {
    Write-Host "ZIP file not found: $zipPath" -ForegroundColor Yellow
    Log-Step "ZIP file not found after skipping/attempt: $zipPath"
    }

    # ------------------ Step 4: Validate ZIP File ------------------

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Log-Step "Step 4: Validating ZIP file integrity: $zipPath"

    try {
    [System.IO.Compression.ZipFile]::OpenRead($zipPath).Dispose()
    Write-Host "ZIP file is valid and can be opened." -ForegroundColor Green
    Log-Step "ZIP validation passed: $zipPath"
    } catch {
    Write-Host "ZIP file is corrupted or unreadable." -ForegroundColor Red
    Log-Step "ZIP validation failed: $($_.Exception.Message)"
    }

    # ------------------ Step 5: List ZIP Contents ------------------

    Log-Step "Step 5: Listing ZIP contents for: $zipPath"
    try {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    Write-Host "Contents of the ZIP archive:" -ForegroundColor Cyan

    foreach ($entry in $zip.Entries) {
    Write-Host " - $($entry.FullName)"
    }

    Write-Host "Total Entries: $($zip.Entries.Count)" -ForegroundColor Cyan
    Log-Step "ZIP entries listed: $($zip.Entries.Count)"
    $zip.Dispose()
    } catch {
    Write-Host "Failed to read ZIP contents: $($_.Exception.Message)" -ForegroundColor Red
    Log-Step "Error reading ZIP: $($_.Exception.Message)"
    }

    # ------------------ Step 3: Ensure subfolders inside DataBasePackage_KMS and DataBasePackage_PlatForm ------------------

    $confirmEnsureSubfolders = Read-Host "`Step 3: Ensure subfolders inside DataBasePackage_KMS and DataBasePackage_PlatForm? (Y/N)"
    Log-Step "Step 3: User prompt - Ensure subfolders inside KMS and PlatForm: $confirmEnsureSubfolders"

    if ($confirmEnsureSubfolders -match '^[Yy]$') {
    $subFoldersToCheck = @(
    "Consolidated_Package\DataBasePackage_KMS",
    "Consolidated_Package\DataBasePackage_PlatForm"
    )

    foreach ($relativePath in $subFoldersToCheck) {
    $fullPath = Join-Path $sourceFolder $relativePath

    if (Test-Path $fullPath) {
    $contents = Get-ChildItem -Path $fullPath -Force

    if ($contents.Count -eq 0) {
    Write-Host "Folder '$relativePath' is empty." -ForegroundColor Yellow
    Log-Step "Folder empty: $relativePath"
    $confirmCreate = Read-Host "Do you want to create a '1' subfolder inside '$relativePath'? (Y/N)"
    Log-Step "User prompt - Create '1' subfolder in '$relativePath': $confirmCreate"

    if ($confirmCreate -match '^[Yy]$') {
    $nestedFolder = Join-Path $fullPath "1"
    if (!(Test-Path $nestedFolder)) {
    try {
        New-Item -Path $nestedFolder -ItemType Directory -ErrorAction Stop | Out-Null
        Write-Host "Created folder: $nestedFolder" -ForegroundColor Cyan
        Log-Step "Created subfolder: $nestedFolder inside empty $relativePath"
    } catch {
        Write-Host "Failed to create folder $nestedFolder - $($_.Exception.Message)" -ForegroundColor Red
        Log-Step "Failed to create subfolder $nestedFolder - $($_.Exception.Message)"
    }
    } else {
    Write-Host "Subfolder already exists: $nestedFolder" -ForegroundColor Yellow
    Log-Step "Subfolder already exists: $nestedFolder"
    }
    } else {
    Write-Host "Skipped creating '1' folder inside: $relativePath" -ForegroundColor Yellow
    Log-Step "User skipped creating '1' in: $relativePath"
    }
    } else {
    Write-Host "$relativePath already contains files or folders. No need to create '1'." -ForegroundColor Green
    Log-Step "Skipped creation: $relativePath is not empty ($($contents.Count) items)"
    }
    } else {
    Write-Host "Folder does not exist: $relativePath" -ForegroundColor Red
    Log-Step "Skipped: $relativePath not found"
    }
    }
    } else {
    Write-Host "Skipped Step 3 - Ensuring subfolders in KMS/Platform folders." -ForegroundColor Yellow
    Log-Step "User skipped Step 3 - Ensuring subfolders in KMS/Platform folders"
    }

    # ------------------ Step 4: Confirm Deletion of Unwanted Items ------------------

$proceedDelete = Read-Host "Step 4: Do you want to delete unwanted files/folders from the package? (Y/N)"
Log-Step "Step 4: User prompt - Delete unwanted files/folders from package: $proceedDelete"
if ($proceedDelete -notmatch '^[Yy]$') {
    Write-Host "Skipping deletion step..."
    Log-Step "Skipped deletion step"
} else {
    $deletedItems = @()
    $deleteList = @(
        "\Consolidated_Package\FileSplitterUtility",
        "\Consolidated_Package\IncomingOutgoingUtilities",
        "\Consolidated_Package\Scale_Startup",
        "\Consolidated_Package\WCFServer\CoreCardServices\connectionStrings_Master.config",
        "\Consolidated_Package\WCFServer\CoreCardServices\Web_Master.config",
        "\Consolidated_Package\WCFServer\CoreCardServices\Web_WithValue.config",
        "\Consolidated_Package\WCFServer\CoreCardServices\Log",
        "\Consolidated_Package\WCFServer\CoreCardServices\Web_delta.config",
        "\Consolidated_Package\WCFServer\WCF\Log",
        "\Consolidated_Package\WCFServer\WCF\Web_Master.config",
        "\Consolidated_Package\WCFServer\WCF\Web_WithValue.config",
        "\Consolidated_Package\WCFServer\WCF\Web_delta.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\appSettings_Master.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\appSettings_WithValue.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\connectionStrings_Master.config",
        "\Consolidated_Package\WCFServer\WCF\configuration\connectionStrings_WithValue.config",
        "\Consolidated_Package\WebServer\DBBWEB\Web_Master.config",
        "\Consolidated_Package\WebServer\Services\Web_Master.config",
        "\Consolidated_Package\WebServer\Services\CoreCardServicesGateway\Web_Master.config",
        "\Consolidated_Package\WebServer\Services\CoreCardServicesGateway\Web_WithValue.config",
        "\Consolidated_Package\WebServer\Services\CoreCardServicesGateway\Web_delta.config",
        "\Consolidated_Package\WebServer\CoreCredit\Web_Master.config",
        "\Consolidated_Package\WebServer\CoreCredit\Web_WithValue.config",
        "\Consolidated_Package\CoreCredit\Web_WithValue.config",
        "\Consolidated_Package\CoreCredit\Log",
        "\Consolidated_Package\WebServer\ScaleService",
        "\Consolidated_Package\BatchScripts\CoreAuth\Log",
        "\Consolidated_Package\BatchScripts\CoreAuth\CoreAuthSetup_Full.bat",
        "\Consolidated_Package\BatchScripts\CoreIssue\Log",
        "\Consolidated_Package\BatchScripts\CoreIssue\OrigionalFileBackup",
        "\Consolidated_Package\BatchScripts\CoreIssue\SetupCI_Full.bat",
        "\Consolidated_Package\BatchScripts\CoreIssue\SetupCIPy_Full.ini",
        "\Consolidated_Package\ReportDelivery\ReportDelivery\PDF_Kafka",
        "\Package\PlaceHolderFiles.zip",
        "\Package\PlaceHolderXlsFiles.zip",
        "\Package\ReleaseItem.zip",
		"\Package\CoreOpsAPIServer.zip",
		"\Package\CoreOpsWebServer.zip",
        "\Consolidated_Package_Delta_Merge.txt",
        "\Consolidated_Package\TraceFiles\CoreIssue\Log",
        "\Consolidated_Package\TraceFiles\CoreIssue\OrigionalFileBackup",
        "\Consolidated_Package\TraceFiles\CoreAuth\Log",
        "\Consolidated_Package\TraceFiles\CoreAuth\OrigionalFileBackup",
        "Consolidated_Package\BatchScripts\CoreIssue\SetupCI_Delta.bat",
        "Consolidated_Package\BatchScripts\CoreIssue\SetupCIPy_Delta.ini",
        "Consolidated_Package\WebServer\Services\Web_Delta.config",
        "Consolidated_Package\Delta_Changes\BatchScripts\CoreIssue\SetupCI_Delta.bat",
        "Consolidated_Package\Delta_Changes\BatchScripts\CoreIssue\SetupCIPy_Delta.ini",
        "Consolidated_Package\Delta_Changes\WebServer\Services\Web_Delta.config"
    )

    Write-Host "Deleting unwanted files/folders (confirmation required)..."
    Log-Step "Started deleting unwanted files"

    foreach ($relativePath in $deleteList) {
        $fullPath = Join-Path $sourceFolder $relativePath.TrimStart('\')
        if (Test-Path $fullPath) {
            $item = Get-Item $fullPath
            $isFile = -not $item.PSIsContainer
            $isDelta = $fullPath -like '*_Delta*'

            if ($isFile -and $isDelta) {
                if ($item.Length -eq 0) {
                    $askDelta = Read-Host "_Delta file is 0 KB: $fullPathDo you want to delete it? (Y/N)"
                    Log-Step "User prompt - Delete 0 KB _Delta file ${fullPath} - Response: $askDelta"
                    if ($askDelta -notmatch '^[Yy]$') {
                        Write-Host "Skipped _Delta 0 KB file: $fullPath"
                        Log-Step "Skipped _Delta 0 KB file: $fullPath"
                        continue
                    }
                } else {
                    Write-Host "_Delta file has size > 0, not deleted: $fullPath"
                    Log-Step "Kept _Delta file with data: $fullPath"
                    continue
                }
            }

            $confirmDel = Read-Host "Do you want to delete:$fullPath(Y/N)"
            Log-Step "User prompt - Delete ${fullPath} - Response: $confirmDel"
            if ($confirmDel -match '^[Yy]$') {
                try {
                    if ($item.PSIsContainer) {
                        Remove-Item -Path $fullPath -Recurse -Force
                    } else {
                        Remove-Item -Path $fullPath -Force
                    }
                    Write-Host "Deleted: $fullPath"
                    Log-Step "Deleted: $fullPath"
                    $deletedItems += $fullPath
                } catch {
                    Write-Host "Failed to delete: $fullPath - $_"
                    Log-Step "Failed to delete: $fullPath - $_"
                }
            } else {
                Write-Host "Skipped: $fullPath"
                Log-Step "Skipped deletion: $fullPath"
            }
        } else {
            Write-Host "Not found: $fullPath"
            Log-Step "Not found: $fullPath"
        }
    }

    if ($deletedItems.Count -gt 0) {
        Log-Step "Total items deleted: $($deletedItems.Count)"
    } else {
        Log-Step "No items were deleted."
    }
}

# -------------- Check first-level subfolders of Consolidated_Package and delete if empty ----------------

Write-Host "Checking first-level subfolders of Consolidated_Package..." -ForegroundColor Cyan
$confirmCheckBlank = Read-Host "Step 5: Do you want to Check Blank Folders and Delete? (Y/N)"
Log-Step "Step 5: User prompt - Check Blank Folders and Delete: $confirmCheckBlank"

if ($confirmCheckBlank -match '^[Yy]$') {
    Log-Step "Checking first-level subfolders of Consolidated_Package"

    $consFolder = Join-Path $sourceFolder "Consolidated_Package"

    if (Test-Path $consFolder) {
        # Get only immediate subfolders (no recursion)
        $firstLevelFolders = Get-ChildItem -Path $consFolder -Directory

        if ($firstLevelFolders.Count -gt 0) {
            foreach ($folder in $firstLevelFolders) {
                $items = Get-ChildItem -Path $folder.FullName -Force
                if ($items.Count -eq 0) {
                    $confirmDel = Read-Host "Folder '$($folder.Name)' is empty. Do you want to delete it? (Y/N)"
                    Log-Step "User prompt - Delete empty folder '$($folder.Name)': $confirmDel"
                    if ($confirmDel -match '^[Yy]$') {
                        try {
                            Remove-Item -Path $folder.FullName -Force
                            Write-Host "Deleted empty folder: $($folder.FullName)" -ForegroundColor Green
                            Log-Step "Deleted empty folder: $($folder.FullName)"
                        } catch {
                            Write-Host "Failed to delete: $($folder.FullName) - $($_.Exception.Message)" -ForegroundColor Red
                            Log-Step "Failed to delete: $($folder.FullName) - $($_.Exception.Message)"
                        }
                    } else {
                        Write-Host "Skipped empty folder: $($folder.FullName)" -ForegroundColor Yellow
                        Log-Step "Skipped empty folder: $($folder.FullName)"
                    }
                }
            }
        } else {
            Write-Host "No subfolders found in Consolidated_Package." -ForegroundColor Green
            Log-Step "No subfolders in Consolidated_Package"
        }
    } else {
        Write-Host "Consolidated_Package not found at: $consFolder" -ForegroundColor Red
        Log-Step "Consolidated_Package folder not found"
    }
} else {
    Write-Host "Skipped checking blank folders in Consolidated_Package." -ForegroundColor Yellow
    Log-Step "User skipped Step 5 - Check Blank Folders and Delete"
}


    # ------------------ Step 6: Zip each subfolder in Consolidated_Package ------------------

    $confirmZipEach = Read-Host "Step 6: Do you want to ZIP each folder inside 'Consolidated_Package' to 'Package'? (Y/N)"
    Log-Step "Step 6: User prompt - ZIP each folder inside 'Consolidated_Package' to 'Package': $confirmZipEach"
    if ($confirmZipEach -match '^[Yy]$') {
    $consolidatedPath = Join-Path $sourceFolder "Consolidated_Package"
    $packagePath      = Join-Path $sourceFolder "Package"

    if (!(Test-Path $packagePath)) {
    New-Item -ItemType Directory -Path $packagePath | Out-Null
    Log-Step "Created folder: $packagePath"
    }

    if (Test-Path $consolidatedPath) {
    $folderCount = (Get-ChildItem -Path $consolidatedPath -Directory).Count
    $originalFileCount = (Get-ChildItem -Path $consolidatedPath -Recurse -File).Count

    Write-Host "Consolidated_Package contains $folderCount folders and $originalFileCount files." -ForegroundColor Cyan
    Log-Step "Consolidated_Package contains $folderCount folders and $originalFileCount files"

    $zippedFilesTotal = 0
    $zipCount = 0

    Get-ChildItem -Path $consolidatedPath -Directory | ForEach-Object {
    $folderName = $_.Name
    $folderPath = $_.FullName
    $zipFile    = Join-Path $packagePath "$folderName.zip"

    try {
    Log-Step "Compressing folder '$folderName' into '$zipFile'..."
    Compress-Archive -Path $folderPath -DestinationPath $zipFile -Force
    Write-Host "Zipped: $folderName => $zipFile" -ForegroundColor Green
    Log-Step "Zipped: $folderPath => $zipFile"
    $zipCount++

    # Count files in this folder
    $folderFiles = (Get-ChildItem -Path $folderPath -Recurse -File).Count
    $zippedFilesTotal += $folderFiles

    # Validate ZIP
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
    [System.IO.Compression.ZipFile]::OpenRead($zipFile).Dispose()
    Write-Host "ZIP is valid: $zipFile" -ForegroundColor Green
    Log-Step "ZIP validated: $zipFile"
    } catch {
    Write-Host "ZIP invalid: $zipFile - $($_.Exception.Message)" -ForegroundColor Red
    Log-Step "ZIP validation failed: $zipFile - $($_.Exception.Message)"
    }
    } catch {
    Write-Host "Failed to zip: $folderPath - $($_.Exception.Message)" -ForegroundColor Red
    Log-Step "ERROR: Failed to zip $folderPath - $($_.Exception.Message)"
    }
    }

    $totalZipFiles = (Get-ChildItem -Path $packagePath -Filter *.zip).Count
    $actualZippedFileCount = (Get-ChildItem -Path $packagePath -Recurse -File).Count

    Write-Host "Package folder contains $totalZipFiles zip files and $actualZippedFileCount total files." -ForegroundColor Cyan
    Write-Host "Total original files zipped from Consolidated_Package: $zippedFilesTotal" -ForegroundColor Cyan

    Log-Step "Package zip count: $totalZipFiles, total zipped files: $zippedFilesTotal"
    Log-Step "All subfolders zipped from Consolidated_Package"
    } else {
    Write-Host "Consolidated_Package folder not found: $consolidatedPath" -ForegroundColor Red
    Log-Step "ERROR: Consolidated_Package folder not found: $consolidatedPath"
    }
    } else {
    Write-Host "Skipped Step 6 - Zipping each subfolder." -ForegroundColor Yellow
    Log-Step "User skipped Step 6 - Zipping each subfolder"
    }

    # ¦ Always log and show Step 6 as skipped (even if Y was selected)
    Write-Host "Skipped Step 7 - Validate Items in Package." -ForegroundColor Yellow
    Log-Step "User skipped Step 7 - Validation of expected items (not applicable for PATCH mode)"
    
     # ------------------ Step 8: Zip the Package Folder--------------------

    function Compress-With7Zip {
    param (
        [string]$sourceFolder,    # Full path to 'Package'
        [string]$destinationZip,  # Full path to 'Package.zip'
        [int]$compressionLevel = 1
    )

    $sevenZip = "C:\Program Files\7-Zip\7z.exe"
    if (-not (Test-Path $sevenZip)) {
        $sevenZip = "C:\Program Files (x86)\7-Zip\7z.exe"
    }

    if (-not (Test-Path $sevenZip)) {
        Write-Host "7-Zip not found on system." -ForegroundColor Red
        Log-Step "ERROR: 7-Zip not found."
        return
    }

    if (-not (Test-Path $sourceFolder)) {
        Write-Host "Source folder not found: $sourceFolder" -ForegroundColor Red
        Log-Step "ERROR: Source folder not found: $sourceFolder"
        return
    }

    $parentDir  = Split-Path -Path $sourceFolder -Parent
    $folderName = Split-Path -Path $sourceFolder -Leaf

    try {
        Push-Location $parentDir
        Write-Host "Zipping only '$folderName' into '$destinationZip'..." -ForegroundColor Cyan
        Log-Step "Starting 7-Zip compression for '$folderName' into '$destinationZip' (Level: $compressionLevel)"

        # ¦ Pass arguments as an array to avoid quoting problems
        $arguments = @(
            "a",                     # Add to archive
            "-tzip",                 # Format: ZIP
            $destinationZip,         # Destination archive
            $folderName,              # Folder to add
            "-mx=$compressionLevel", # Compression level
            "-mmt=on"                 # Multi-threading
        )

        $process = Start-Process -FilePath $sevenZip -ArgumentList $arguments -NoNewWindow -PassThru -Wait

        if ($process.ExitCode -eq 0) {
            Write-Host "ZIP created successfully: $destinationZip" -ForegroundColor Green
            Log-Step "ZIP created successfully: $destinationZip"
        } else {
            Write-Host "7-Zip failed with exit code $($process.ExitCode)" -ForegroundColor Red
            Log-Step "7-Zip failed with exit code $($process.ExitCode)"
        }
    } catch {
        Write-Host "Exception during compression: $($_.Exception.Message)" -ForegroundColor Red
        Log-Step "7-Zip compression error: $($_.Exception.Message)"
    } finally {
        Pop-Location
    }
}

# ------------------ Prompt and run Step 8 ------------------
    $confirmZipFinal = Read-Host "Step 8: Do you want to ZIP the final 'Package' folder into 'Package.zip'? (Y/N)"
    Log-Step "Step 8: User prompt - ZIP final 'Package' folder into 'Package.zip': $confirmZipFinal"

    if ($confirmZipFinal -match '^[Yy]$') {
    $packageFolder = Join-Path $sourceFolder "Package"
    $zipFile = Join-Path $sourceFolder "Package.zip"

    if (Test-Path $zipFile) {
        Remove-Item $zipFile -Force
        Write-Host "Deleted existing Package.zip..." -ForegroundColor Yellow
        Log-Step "Deleted existing Package.zip before creating new archive."
    }

    Compress-With7Zip -sourceFolder $packageFolder -destinationZip $zipFile -compressionLevel 1

    # Validate ZIP
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::OpenRead($zipFile).Dispose()
        Write-Host "ZIP file is valid and can be opened." -ForegroundColor Green
        Log-Step "ZIP validation passed for: $zipFile"
    } catch {
        Write-Host "ZIP file is corrupted or unreadable." -ForegroundColor Red
        Log-Step "ZIP validation failed: $($_.Exception.Message)"
    }
    } else {
    Write-Host "Skipped zipping the final Package folder." -ForegroundColor Yellow
    Log-Step "Skipped zipping final Package folder"
    }


    # ------------------ Step 9: Force Delete 'Consolidated_Package' and 'Package' folders ------------------

$confirmDeleteFolders = Read-Host "Step 9: Do you want to delete both 'Consolidated_Package' and 'Package' folders? (Y/N)"
Log-Step "Step 9: User prompt - Delete 'Consolidated_Package' and 'Package' folders: $confirmDeleteFolders"

if ($confirmDeleteFolders -match '^[Yy]$') {

    if (-not (Test-Path $sourceFolder)) {
        Write-Host "Source folder does not exist: $sourceFolder. Skipping deletion." -ForegroundColor Yellow
        Log-Step "Source folder missing: $sourceFolder. Skipped deletion."
    } else {
        $foldersToDelete = @("Consolidated_Package", "Package")

        foreach ($folder in $foldersToDelete) {
            $fullPath = Join-Path $sourceFolder $folder
            Remove-FolderRobustly -folderPath $fullPath
        }
    }

} else {
    Write-Host "Skipped folder deletion." -ForegroundColor Yellow
    Log-Step "Skipped deletion of folders"
}

    # ------------------ Step 10: List All Files and Folders in Package Root ------------------

    $confirmFinalCheck = Read-Host "`Step 10: Do you want to List All Files and Folders in Package Root? (Y/N)"
    Log-Step "Step 10: User prompt - List All Files and Folders in Package Root: $confirmFinalCheck"

    if ($confirmFinalCheck -match '^[Yy]$') {
    Write-Host "Listing all files and folders in the package root folder: $sourceFolder" -ForegroundColor Cyan
    Log-Step "Listing all files and folders in $sourceFolder"

    if (Test-Path $sourceFolder) {
    $allItems = Get-ChildItem -Path $sourceFolder

    if ($allItems.Count -eq 0) {
    Write-Host "No files or folders found in $sourceFolder" -ForegroundColor Yellow
    Log-Step "No files or folders found in $sourceFolder"
    } else {
    foreach ($item in $allItems) {
    $type = if ($item.PSIsContainer) { "Folder" } else { "File" }
    Write-Host "$type`t$item.Name"
    }

    Write-Host "Total Items Found: $($allItems.Count)" -ForegroundColor Cyan
    Log-Step "Total items listed in $sourceFolder $($allItems.Count)"
    }
    } else {
    Write-Host "Source folder not found: $sourceFolder" -ForegroundColor Red
    Log-Step "Source folder not found while listing: $sourceFolder"
    }
    } else {
    Write-Host "Skipped listing of files and folders in package root folder."
    Log-Step "Skipped listing of items in $sourceFolder"
    }

    # ------------------ Step 11: Checksum Generation ------------------

    $confirmChecksum = Read-Host "Step 11: Do you want to generate checksum of Package.zip? (Y/N)"
    Log-Step "Step 11: User prompt - Generate checksum of Package.zip: $confirmChecksum"

    if ($confirmChecksum -match '^[Yy]$') {
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"

    # Define correct zip file path and output hash file path
    $zipFile = Join-Path $sourceFolder "Package.zip"
    $hashOutputFile = Join-Path $sourceFolder "CCpackage_hash_$timestamp.txt"

    Write-Host "Task 1 Started - Generating SHA256 hash of Package.zip (CoreCard Package)" -ForegroundColor Green
    Write-Host "Target path      : $sourceFolder"
    Write-Host "Output hash file : $hashOutputFile"
    Log-Step "Generating SHA256 hash of Package.zip: $zipFile"

    if (Test-Path $zipFile) {
    Write-Host "Package.zip found at: $zipFile" -ForegroundColor Cyan
    try {
    Write-Host "Computing SHA256 hash..."
    $hash = Get-FileHash -Path $zipFile -Algorithm SHA256
    $hash.Hash | Out-File -FilePath $hashOutputFile -Encoding utf8

    Write-Host "SHA256 hash saved to file: $hashOutputFile" -ForegroundColor Green
    Write-Host "Hash value: $($hash.Hash)" -ForegroundColor Yellow
    Log-Step "SHA256 Hash computed: $($hash.Hash)"
    Log-Step "Checksum generated and saved to $hashOutputFile"
    } catch {
    Write-Host "ERROR: Failed to compute hash. Exception: $_" -ForegroundColor Red
    Log-Step "Failed to generate hash: $_"
    }
    } else {
    Write-Host "ERROR: Package.zip not found in path: $sourceFolder" -ForegroundColor Red
    Log-Step "Package.zip not found in $sourceFolder"
    }
    } else {
    Write-Host "Skipped checksum generation." -ForegroundColor Yellow
    Log-Step "User skipped checksum generation."
    }

    # ------------------ Step 12: Zip the Main Package Folder (Faster using 7-Zip) ------------------

function Create-FastZipWith7Zip {
    param (
        [string]$SourceFolder,
        [string]$ZipPath
    )

    $sevenZip = "C:\Program Files\7-Zip\7z.exe"

    if (-not (Test-Path $sevenZip)) {
        Write-Host "7-Zip not found at: $sevenZip" -ForegroundColor Red
        Log-Step "7-Zip not found at: $sevenZip"
        return
    }

    # Extract folder info
    $parent = Split-Path $SourceFolder -Parent
    $folderName = Split-Path $SourceFolder -Leaf

    # Build 7-Zip arguments (includes root folder)
    $arguments = "a -tzip `"$ZipPath`" `"$folderName`" -r -mx=1 -mmt=on"

    try {
        Push-Location $parent

        Write-Host "Starting fast ZIP using 7-Zip..." -ForegroundColor Cyan
        Log-Step "Zipping folder with 7-Zip: $SourceFolder"

        $process = Start-Process -FilePath $sevenZip -ArgumentList $arguments -NoNewWindow -PassThru -Wait

        if ($process.ExitCode -eq 0) {
            Write-Host "ZIP created successfully: $ZipPath" -ForegroundColor Green
            Log-Step "ZIP created successfully using 7-Zip: $ZipPath"
        } else {
            Write-Host "7-Zip failed with exit code $($process.ExitCode)" -ForegroundColor Red
            Log-Step "7-Zip failed with exit code $($process.ExitCode)"
        }
    } catch {
        Write-Host "Exception during ZIP: $($_.Exception.Message)" -ForegroundColor Red
        Log-Step "Exception during 7-Zip: $($_.Exception.Message)"
    } finally {
        Pop-Location
    }
}

# Prompt user to confirm ZIP creation
$confirmManualZip = Read-Host "Step 12: Do you want to ZIP the full '$packagename' folder now? (Y/N)"
Log-Step "Step 12: User prompt - ZIP full '$packagename' folder: $confirmManualZip"

if ($confirmManualZip -match '^[Yy]$') {
    $manualSourceFolder = $sourceFolder              # e.g., E:\Packages\JAZZ\UAT2\CP7064_POD3...
    $manualZipFile      = "$manualSourceFolder.zip"  # Output ZIP: E:\Packages\...\CP7064_POD3.zip

    Log-Step "User confirmed to zip the full package folder: $manualSourceFolder"

    if (Test-Path $manualSourceFolder) {
        try {
            if (Test-Path $manualZipFile) {
                Remove-Item $manualZipFile -Force
                Write-Host "Deleted existing ZIP: $manualZipFile" -ForegroundColor Yellow
                Log-Step "Deleted existing ZIP: $manualZipFile"
            }

            # ¦ Use fast 7-Zip method
            Create-FastZipWith7Zip -SourceFolder $manualSourceFolder -ZipPath $manualZipFile
        } catch {
            Write-Host "Failed to zip package folder: $($_.Exception.Message)" -ForegroundColor Red
            Log-Step "ERROR: Failed to zip full folder - $($_.Exception.Message)"
        }
    } else {
        Write-Host "Source folder not found: $manualSourceFolder" -ForegroundColor Red
        Log-Step "ERROR: Source folder not found: $manualSourceFolder"
    }

    # ¦ Validate the ZIP
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::OpenRead($manualZipFile).Dispose()
        Write-Host "ZIP file is valid and can be opened." -ForegroundColor Green
        Log-Step "ZIP validation passed for $manualZipFile"
    } catch {
        Write-Host "ZIP file is corrupted or unreadable." -ForegroundColor Red
        Log-Step "ZIP validation failed: $($_.Exception.Message)"
    }
} else {
    Write-Host "Skipped zipping full package folder." -ForegroundColor Yellow
    Log-Step "User skipped zipping full package folder"
}

    # ------------------ Step 13: SFTP Upload via WinSCP ------------------
    Invoke-WinSCPUpload -packageFolder $sourceFolder -packageBaseDir $packagedir -packageName $packagename

    Log-Step "PATCH Package script completed successfully. Log saved to: $logFile"
    Write-Host ""
    Write-Host "PATCH Package script completed successfully." -ForegroundColor Green
    Write-Host "Log saved to: $logFile" -ForegroundColor Cyan
    Write-Host ""
} else {
    Write-Host "Invalid package type: '$packageType'. Allowed values are 'Full' or 'Patch'." -ForegroundColor Red
    Log-Step "ERROR: Invalid package type: '$packageType'. Script terminated."
}

    Log-Step "Mode 1: Package Verification completed."

} elseif ($operationMode -eq "2") {
    # ==========================================================================
    # Mode 2: Package Upload Directly to SFTP
    # ==========================================================================
    Write-Host ""
    Write-Host "--------------------------------------------------------------------------" -ForegroundColor Cyan
    Write-Host "  Starting Mode 2: Package Upload to SFTP" -ForegroundColor Cyan
    Write-Host "--------------------------------------------------------------------------" -ForegroundColor Cyan
    Write-Host ""
    Log-Step "Beginning Mode 2: Direct Package Upload to SFTP."

    # 1. POD Selection
    Write-Host "Select POD:" -ForegroundColor Cyan
    Write-Host "1. POD1"
    Write-Host "2. POD2"
    Write-Host "3. POD4"
    
    $podChoice = Read-Host "Enter option number"
    Log-Step "POD choice entered: '$podChoice'"
    
    switch ($podChoice) {
        "1" { $podName = "POD1" }
        "2" { $podName = "POD2" }
        "3" { $podName = "POD4" }
        default {
            Write-Host "Invalid POD selection!" -ForegroundColor Red
            Log-Step "ERROR: Invalid POD selection: '$podChoice'. Script terminated."
            return
        }
    }
    Log-Step "POD selected: $podName"

    # 2. Environment Selection
    Write-Host "Select Environment:" -ForegroundColor Cyan
    Write-Host "1. GSDEV"
    Write-Host "2. GSQA"
    Write-Host "3. GSUAT"
    Write-Host "4. PATQA"
    Write-Host "5. PATUAT"
    Write-Host "6. PERF"
    Write-Host "7. PROD"
    Write-Host "8. TRAIN"
    
    $envChoice = Read-Host "Enter option number"
    Log-Step "Environment choice entered: '$envChoice'"
    
    switch ($envChoice) {
        "1" { $envName = "GSDEV" }
        "2" { $envName = "GSQA" }
        "3" { $envName = "GSUAT" }
        "4" { $envName = "PATQA" }
        "5" { $envName = "PATUAT" }
        "6" { $envName = "PERF" }
        "7" { $envName = "PROD" }
        "8" { $envName = "TRAIN" }
        default {
            Write-Host "Invalid selection!" -ForegroundColor Red
            Log-Step "ERROR: Invalid environment selection: '$envChoice'. Script terminated."
            return
        }
    }

    $packagedir = "D:\Packages\COOKIE\$podName\$envName\"
    Log-Step "Package base directory: $packagedir"

    if (-not (Test-Path $packagedir)) {
        Write-Host "Package directory does not exist: $packagedir" -ForegroundColor Red
        Log-Step "ERROR: Package base directory not found: $packagedir"
        Read-Host "Press Enter to exit"
        return
    }

    # Show available ZIP packages and folders
    $availableZips = Get-ChildItem -Path $packagedir -Filter "*.zip" -File -ErrorAction SilentlyContinue
    $availableFolders = Get-ChildItem -Path $packagedir -Directory -ErrorAction SilentlyContinue

    if ($availableZips.Count -gt 0 -or $availableFolders.Count -gt 0) {
        Write-Host "`nAvailable packages in '$packagedir':" -ForegroundColor Cyan
        if ($availableZips.Count -gt 0) {
            Write-Host "  [ZIP Archives]:" -ForegroundColor DarkCyan
            $availableZips | ForEach-Object {
                $sizeMB = [math]::Round(($_.Length / 1MB), 2)
                Write-Host "    - $($_.Name) ($sizeMB MB)" -ForegroundColor Yellow
            }
        }
        if ($availableFolders.Count -gt 0) {
            Write-Host "  [Folders]:" -ForegroundColor DarkCyan
            $availableFolders | ForEach-Object {
                Write-Host "    - $($_.Name)" -ForegroundColor DarkGray
            }
        }
        Write-Host ""
    } else {
        Write-Host "No packages or ZIP files found in: $packagedir" -ForegroundColor Yellow
        Log-Step "WARN: No packages or ZIP files found in: $packagedir"
    }

    # 3. Enter Package Name
    while ($true) {
        $packagename = Read-Host "Enter the RMP Package Name (or full path to .zip file) to upload"
        $packagename = $packagename.Trim()

        if ([string]::IsNullOrWhiteSpace($packagename)) {
            Write-Host "Package name cannot be empty. Please enter a valid package name." -ForegroundColor Red
            continue
        }

        # Check if user entered an absolute file path directly
        if ((Test-Path -LiteralPath $packagename) -and -not (Test-Path -LiteralPath $packagename -PathType Container)) {
            $targetZip = $packagename
            $basePkgName = [System.IO.Path]::GetFileNameWithoutExtension($packagename)
            $folderCandidate = Join-Path $packagedir $basePkgName
            Write-Host "Target ZIP package confirmed: $targetZip" -ForegroundColor Green
            break
        }

        $basePkgName = if ($packagename.EndsWith(".zip", [System.StringComparison]::OrdinalIgnoreCase)) {
            $packagename.Substring(0, $packagename.Length - 4)
        } else {
            $packagename
        }

        $zipCandidates = @(
            (Join-Path $packagedir "$basePkgName.zip"),
            (Join-Path $packagedir "${basePkgName}_RMP.zip"),
            (Join-Path $packagedir "$packagename")
        )

        $targetZip = $null
        foreach ($zc in $zipCandidates) {
            if ($zc -and (Test-Path -LiteralPath $zc) -and -not (Test-Path -LiteralPath $zc -PathType Container)) {
                $targetZip = $zc
                break
            }
        }

        if (-not $targetZip) {
            $matchedZip = Get-ChildItem -Path $packagedir -Filter "$basePkgName*.zip" -File -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending |
                Select-Object -First 1
            if ($matchedZip) {
                $targetZip = $matchedZip.FullName
            }
        }

        $folderCandidate = Join-Path $packagedir $basePkgName

        if ($targetZip -and (Test-Path -LiteralPath $targetZip)) {
            Write-Host "Target ZIP package found: $targetZip" -ForegroundColor Green
            break
        } elseif (Test-Path -LiteralPath $folderCandidate) {
            Write-Host "Found package folder '$folderCandidate' but no ZIP archive." -ForegroundColor Yellow
            $zipChoice = Read-Host "Do you want to create the ZIP now before uploading? (Y/N)"
            if ($zipChoice -match '^[Yy]$') {
                $targetZip = "$folderCandidate.zip"
                Create-FastZipWith7Zip -SourceFolder $folderCandidate -ZipPath $targetZip
                if (Test-Path -LiteralPath $targetZip) {
                    Write-Host "ZIP created successfully: $targetZip" -ForegroundColor Green
                    break
                } else {
                    Write-Host "Failed to create ZIP archive." -ForegroundColor Red
                }
            } else {
                Write-Host "Upload skipped: Package must be zipped to upload." -ForegroundColor Yellow
                Read-Host "Press Enter to exit"
                return
            }
        } else {
            Write-Host "Package '$packagename' not found in '$packagedir'!" -ForegroundColor Red
            $retry = Read-Host "Do you want to re-enter the package name? (Y/N)"
            if ($retry -notmatch '^[Yy]$') {
                Write-Host "Upload aborted by user." -ForegroundColor Red
                Log-Step "User aborted at Package Name entry in Mode 2."
                Read-Host "Press Enter to exit"
                return
            }
        }
    }

    # 4. Switch log file to package name inside <BatDir>\Log\
    $cleanPkg = ($basePkgName -replace '[\\/:*?"<>|]', '_').Trim()
    $pkgLogFile = Join-Path $logDir "$cleanPkg.txt"
    if ($logFile -ne $pkgLogFile) {
        if (Test-Path -LiteralPath $logFile) {
            if (Test-Path -LiteralPath $pkgLogFile) {
                Add-Content -Path $pkgLogFile -Value "`r`n`r`n==================== UPLOAD RUN: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ====================`r`n" -ErrorAction SilentlyContinue
                Get-Content -LiteralPath $logFile -Raw | Add-Content -Path $pkgLogFile -NoNewline -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            } else {
                Move-Item -LiteralPath $logFile -Destination $pkgLogFile -Force -ErrorAction SilentlyContinue
            }
        }
        $logFile = $pkgLogFile
        Log-Step "Package confirmed: '$basePkgName'. Log file active: $logFile"
    }

    # 5. Direct SFTP Upload via WinSCP
    Invoke-WinSCPUpload -packageFolder $folderCandidate -packageBaseDir $packagedir -packageName $basePkgName -explicitZipPath $targetZip

    Log-Step "Package Upload operation completed. Log saved to: $logFile"
    Write-Host ""
    Write-Host "Package Upload operation completed." -ForegroundColor Green
    Write-Host "Log saved to: $logFile" -ForegroundColor Cyan
    Write-Host ""
}