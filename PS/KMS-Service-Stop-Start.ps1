######################################################################################################################

# KMS Service Start -Stop -Restart  | DEVELOPED BY:: Netra Chettri
# Version 1.0 | Initial Release | Date:: 28-Dec-2026

######################################################################################################################

Clear-Host
$ThisServer = (Hostname).ToLower()
if ($ThisServer -match 'e1') {
    $Region = "us-east-1"
    $ShortRegion = 'e1'
} elseif ($ThisServer -match 'w2') {
    $Region = "us-west-2"
    $ShortRegion = 'w2'
}

$AWSVarialbes = (aws ec2 describe-instances --query "Reservations[].Instances[].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name,Environment:Tags[?Key=='environment']|[0].Value,Stack:Tags[?Key=='stack']|[0].Value,Attribution:Tags[?Key=='attribution']|[0].Value}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='$ThisServer'" "Name=availability-zone,Values='*'" --region $Region | ConvertFrom-Json) | Select-Object -First 1

$EnvironmentName = $AWSVarialbes.Environment.ToLower()
$EnvironmentName

$Environmentattributon = $AWSVarialbes.Attribution.ToLower()
$Environmentattributon


$EnvironmentStack = ($AWSVarialbes.Stack.ToLower())[0]
$EnvironmentStack

$AvailabilityZonesDefaultServerType = "tnp"
$AvailabilityZone = $NULL
$AvailabilityZones = ((aws ec2 describe-instances --query "Reservations[].Instances[].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='*$AvailabilityZonesDefaultServerType$ShortRegion$EnvironmentName$EnvironmentStack*'" "Name=availability-zone,Values='*'" --region $Region | ConvertFrom-Json).AvailabilityZone) | Get-Unique

$AvailabilityZones

$AvailabilityZone = Read-Host "Type Availability Zones your choice $AvailabilityZones or * for all zones"

$AvailabilityZone

$ServerTypeList = @('kms')
$ServerType = $Null
$ServerList = @()

ForEach ($ServerType in $ServerTypeList) {
    Write-Host "serverType - $ServerType"

    $ServerList += ((aws ec2 describe-instances --query "Reservations[].Instances[].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='*$ServerType$ShortRegion$EnvironmentName$EnvironmentStack*'" "Name=availability-zone,Values='$AvailabilityZone'" --region $Region | ConvertFrom-Json) | Select-Object @{n = "Name"; e = { $_.Name } }, @{n = "AvailabilityZone"; e = { $_.AvailabilityZone } }, @{n = "serial"; e = { [double]($_.Name -split "$EnvironmentName$EnvironmentStack")[1] } } | Sort-Object -Property serial)
}

$ServerList | Out-Host

#Read-Host "Press enter to see the Server List"
if (-not $ServerList -or $ServerList.Count -eq 0) {
    Write-Host "No Server in the given criteria... Please try again"
    exit 1
}

$ServerList = @($ServerList.Name)
Read-Host "Please verify the server list and press enter to continue or Stop the script"

$option = New-PSSessionOption -ProxyAccessType NoProxyServer -OpenTimeout 20000

# Prompt for action
do {
    $Action = Read-Host @"
Select the action to perform:
1. Stop KMS Service
2. Start KMS Service
3. Restart KMS Service
Enter your choice (1/2/3)
"@

    switch ($Action) {
        "1" { $Operation = "Stop"; break }
        "2" { $Operation = "Start"; break }
        "3" { $Operation = "Restart"; break }
        default {
            Write-Host "Invalid selection. Please enter 1, 2, or 3." -ForegroundColor Red
        }
    }
} while (-not $Operation)


$Results = Invoke-Command -ComputerName $ServerList -SessionOption $option -ErrorAction Continue -ArgumentList $Operation -ScriptBlock {

    param($Operation)

    $ServiceName = "KMSService"   # CoreCard KMS Service ("D:\KMS\KMM\KMService.exe")
    $ProcessName = "KMService"    # Running process name from Task Manager (KMService.exe)

    try {
        $svc = Get-Service -Name $ServiceName -ErrorAction Stop

        switch ($Operation) {

            "Stop" {
                if ($svc.Status -ne 'Stopped') {
                    Stop-Service -Name $ServiceName -Force -ErrorAction Stop
                    $svc.Refresh()
                    try { $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30)) } catch {}
                }
                $procs = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
                if ($procs.Count -gt 0) {
                    $procs | Stop-Process -Force -ErrorAction SilentlyContinue
                    Start-Sleep -Seconds 1
                }
            }

            "Start" {
                if ($svc.Status -ne 'Running') {
                    Start-Service -Name $ServiceName -ErrorAction Stop
                    $svc.Refresh()
                    $svc.WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
                }
            }

            "Restart" {
                if ($svc.Status -ne 'Stopped') {
                    Stop-Service -Name $ServiceName -Force -ErrorAction Stop
                    $svc.Refresh()
                    try { $svc.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30)) } catch {}
                }
                $procs = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
                if ($procs.Count -gt 0) {
                    $procs | Stop-Process -Force -ErrorAction SilentlyContinue
                    Start-Sleep -Seconds 1
                }
                Start-Service -Name $ServiceName -ErrorAction Stop
                $svc.Refresh()
                $svc.WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
            }
        }

        Start-Sleep -Seconds 2

        $svc = Get-Service -Name $ServiceName -ErrorAction Stop
        $wmiProc = Get-CimInstance Win32_Process -Filter "Name='$ProcessName.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
        $procStatus = if ($wmiProc) { "Running (PID: $($wmiProc.ProcessId))" } else { "Not Running" }
        $procUser = ""
        if ($wmiProc) {
            try {
                $owner = Invoke-CimMethod -InputObject $wmiProc -MethodName GetOwner -ErrorAction SilentlyContinue
                if ($owner -and $owner.User) {
                    $procUser = if ($owner.Domain) { "$($owner.Domain)\$($owner.User)" } else { $owner.User }
                }
            } catch {}
        }

        [PSCustomObject]@{
            ServerName    = $env:COMPUTERNAME
            ServiceName   = $ServiceName
            DisplayName   = $svc.DisplayName
            Status        = $svc.Status
            ProcessName   = "$ProcessName.exe"
            ProcessStatus = $procStatus
            ProcessUser   = $procUser
        }
    }
    catch {
        [PSCustomObject]@{
            ServerName    = $env:COMPUTERNAME
            ServiceName   = $ServiceName
            DisplayName   = "CoreCard KMS"
            Status        = "FAILED - $($_.Exception.Message)"
            ProcessName   = "$ProcessName.exe"
            ProcessStatus = "Unknown"
            ProcessUser   = ""
        }
    }
}
# Create report folder
$ReportFolder = "C:\Temp"

if (!(Test-Path $ReportFolder)) {
    New-Item -Path $ReportFolder -ItemType Directory -Force | Out-Null
}

$DateTime = Get-Date -Format "yyyyMMdd_HHmmss"

$ReportFile = Join-Path $ReportFolder "KMS-Service-Status_$DateTime.html"

$HtmlHeader = @"
<html>
<head>
<title>KMS Service Status Report</title>
<style>
body {
    font-family: Arial;
    font-size: 10pt;
}
table {
    border-collapse: collapse;
    width: 80%;
}
th {
    background-color: #4472C4;
    color: white;
    border: 1px solid black;
    padding: 8px;
}
td {
    border: 1px solid black;
    padding: 8px;
}
tr:nth-child(even) {
    background-color: #F2F2F2;
}
</style>
</head>
<body>
<h2>KMS Service Status Report</h2>
<p>Generated: $(Get-Date)</p>
"@

$HtmlFooter = @"
</body>
</html>
"@

$Results |
    Sort-Object ServerName |
    ConvertTo-Html `
    -Property ServerName,ServiceName,DisplayName,Status,ProcessName,ProcessStatus,ProcessUser `
    -Head $HtmlHeader `
    -PostContent $HtmlFooter |
    Out-File $ReportFile

Write-Host ""
Write-Host "Report Generated: $ReportFile" -ForegroundColor Green

Invoke-Item $ReportFile