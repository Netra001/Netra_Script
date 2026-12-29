######################################################################################################################
# APIHUB Servers Validation  | DEVELOPED BY:: Mahendra Dwivedi
# Version 1.3 | Date:: 12-Aug-2025
# Latest Updated by : Netra Chettri | Region Update
# Version 1.5 | Stack logic Update | Netra Chettri | Date:: 8-June-2026
# Version 1.6 | PODRedirectService Site Access Update | Mahendra Dwivedi| Date:: 12-June-2026
# Version 1.7 | POD1 DNS Resolver Add in this Script |Gowtham Javvadi| Date:: 23-Aug-2026
# Version 1.8 | EC2-Based Server Discovery and Output Logic Enhancement | DEVELOPED BY:: Netra Chettri | Date:: 30-Sep-2026
######################################################################################################################

Clear-Host

$scriptSw = [System.Diagnostics.Stopwatch]::StartNew()

# ======================================================================
# AWS SERVER DISCOVERY (Reference: SetupFile-Validation1.2.ps1)
# ======================================================================

$Module = "APIHUB"
$ServerTypes = @('aph', 'api', 'apihub', 'chub')
$ThisServer = (Hostname).ToLower()
$ImdsInstanceId = $null
$RegionDetectedFromImds = $false

if ($ThisServer -match 'e1') {
    $Region = "us-east-1"
    $ShortRegion = 'e1'
} elseif ($ThisServer -match 'w2') {
    $Region = "us-west-2"
    $ShortRegion = 'w2'
} else {
    # Fallback for EC2AMAZ-* or non-standard hostnames: try EC2 IMDS, then AWS CLI region, then default us-east-1
    try {
        $imdsToken = Invoke-RestMethod `
            -Method PUT `
            -Uri "http://169.254.169.254/latest/api/token" `
            -Headers @{ "X-aws-ec2-metadata-token-ttl-seconds" = "60" } `
            -TimeoutSec 1 -ErrorAction Stop
        $imdsIdentity = Invoke-RestMethod `
            -Uri "http://169.254.169.254/latest/dynamic/instance-identity/document" `
            -Headers @{ "X-aws-ec2-metadata-token" = $imdsToken } `
            -TimeoutSec 1 -ErrorAction Stop
        if ($imdsIdentity.region) {
            $Region = $imdsIdentity.region
            $ImdsInstanceId = $imdsIdentity.instanceId
            $RegionDetectedFromImds = $true
        }
    } catch { }

    if (-not $Region) {
        try {
            $imdsIdentity = Invoke-RestMethod `
                -Uri "http://169.254.169.254/latest/dynamic/instance-identity/document" `
                -TimeoutSec 1 -ErrorAction Stop
            if ($imdsIdentity.region) {
                $Region = $imdsIdentity.region
                $ImdsInstanceId = $imdsIdentity.instanceId
                $RegionDetectedFromImds = $true
            }
        } catch { }
    }

    if (-not $Region) {
        $cliRegion = (aws configure get region 2>$null)
        if ($cliRegion -and ($cliRegion.Trim() -match '^[a-z]{2}-[a-z]+-\d+$')) {
            $Region = $cliRegion.Trim()
            Write-Host "Warning: Could not determine region from hostname '$ThisServer'; using AWS CLI region '$Region'." -ForegroundColor Yellow
        } else {
            $Region = "us-east-1"
            Write-Host "Warning: Could not determine region from hostname '$ThisServer'; defaulting to '$Region'." -ForegroundColor Yellow
        }
    } else {
        Write-Host "Info: Hostname '$ThisServer' lacks e1/w2; detected region '$Region' from EC2 metadata." -ForegroundColor Cyan
    }

    $ShortRegion = if ($Region -eq "us-west-2") { 'w2' } elseif ($Region -eq "us-east-1") { 'e1' } else { '' }
}

$ec2SelfQuery = "Reservations[].Instances[].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name,Environment:Tags[?Key=='environment']|[0].Value,Stack:Tags[?Key=='stack']|[0].Value,Attribution:Tags[?Key=='attribution']|[0].Value,Pod:Tags[?Key=='pod']|[0].Value,Tags:Tags}"

$AWSVarialbes = $null
if ($ImdsInstanceId) {
    $AWSVarialbes = (aws ec2 describe-instances `
        --instance-ids $ImdsInstanceId `
        --query $ec2SelfQuery `
        --region $Region | ConvertFrom-Json) | Select-Object -First 1
}

if (-not $AWSVarialbes) {
    $AWSVarialbes = (aws ec2 describe-instances `
        --query $ec2SelfQuery `
        --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values=$ThisServer" "Name=availability-zone,Values=*" `
        --region $Region | ConvertFrom-Json) | Select-Object -First 1
}

if (-not $AWSVarialbes) {
    $localIPs = @([System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
        Where-Object { $_.AddressFamily -eq 'InterNetwork' -and $_.IPAddressToString -notlike '127.*' } |
        ForEach-Object { $_.IPAddressToString })
    if ($localIPs.Count -gt 0) {
        $ipFilter = $localIPs -join ","
        $AWSVarialbes = (aws ec2 describe-instances `
            --query $ec2SelfQuery `
            --filters "Name=instance-state-name,Values=running" "Name=private-ip-address,Values=$ipFilter" `
            --region $Region | ConvertFrom-Json) | Select-Object -First 1
        if (-not $AWSVarialbes -and -not $RegionDetectedFromImds) {
            $altRegion = if ($Region -eq "us-east-1") { "us-west-2" } else { "us-east-1" }
            $altResult = (aws ec2 describe-instances `
                --query $ec2SelfQuery `
                --filters "Name=instance-state-name,Values=running" "Name=private-ip-address,Values=$ipFilter" `
                --region $altRegion | ConvertFrom-Json) | Select-Object -First 1
            if ($altResult) {
                $AWSVarialbes = $altResult
                $Region = $altRegion
                $ShortRegion = if ($Region -eq "us-west-2") { 'w2' } else { 'e1' }
                Write-Host "Info: Matched local IP in fallback region '$Region'." -ForegroundColor Cyan
            }
        }
    }
}

if (-not $AWSVarialbes) {
    Write-Host "ERROR: Could not fetch EC2 instance details for '$ThisServer' in region '$Region'." -ForegroundColor Red
    exit 1
}

$rawEnv = if ($AWSVarialbes.Environment) { $AWSVarialbes.Environment } else { ($AWSVarialbes.Tags | Where-Object { $_.Key -ieq 'environment' } | Select-Object -First 1).Value }
$EnvironmentName = if ($rawEnv) { $rawEnv.ToLower() } else { "" }
$EnvironmentName

$rawAttr = if ($AWSVarialbes.Attribution) { $AWSVarialbes.Attribution } else { ($AWSVarialbes.Tags | Where-Object { $_.Key -ieq 'attribution' } | Select-Object -First 1).Value }
$Environmentattributon = if ($rawAttr) { $rawAttr.ToLower() } else { "" }
$Environmentattributon

$rawStack = if ($AWSVarialbes.Stack) { $AWSVarialbes.Stack } else { ($AWSVarialbes.Tags | Where-Object { $_.Key -ieq 'stack' } | Select-Object -First 1).Value }
$EnvironmentStack = if ($rawStack) { ($rawStack.ToLower())[0] } else { "" }
$EnvironmentStack

$ResolvedPodTag = if ($AWSVarialbes.Pod) { $AWSVarialbes.Pod } else { ($AWSVarialbes.Tags | Where-Object { $_.Key -ieq 'pod' } | Select-Object -First 1).Value }
if ([string]::IsNullOrWhiteSpace($ResolvedPodTag)) {
    if ($Environmentattributon -eq "jazz") {
        $Environmentpod = $Environmentattributon
    } else {
        $S3bucketslist = (aws s3 ls) -join "`n"
        if ($S3bucketslist -match "corecard-(pod\d+|jazz)-$EnvironmentName-$Region-config-files") { $Environmentpod = $matches[1] }
        elseif ($S3bucketslist -match "corecard-pod1-$EnvironmentName-$Region-config-files") { $Environmentpod = "pod1" }
        elseif ($S3bucketslist -match "corecard-pod2-$EnvironmentName-$Region-config-files") { $Environmentpod = "pod2" }
        elseif ($S3bucketslist -match "corecard-pod3-$EnvironmentName-$Region-config-files") { $Environmentpod = "pod3" }
        elseif ($S3bucketslist -match "corecard-pod4-$EnvironmentName-$Region-config-files") { $Environmentpod = "pod4" }
        elseif ($S3bucketslist -match "corecard-pod5-$EnvironmentName-$Region-config-files") { $Environmentpod = "pod5" }
        elseif (($S3bucketslist -match "corecard-jazz-$EnvironmentName-$Region-config-files") -and ($Environmentattributon -eq "jazz")) { $Environmentpod = "jazz" }
    }
} else {
    $Environmentpod = $ResolvedPodTag.ToLower()
}
if ([string]::IsNullOrWhiteSpace($Environmentpod)) { $Environmentpod = "unknown" }
$Environmentpod

$EnvironmentNameRaw = $rawEnv
$StackFull = $rawStack

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Discovering APIHUB Servers from EC2" -ForegroundColor Cyan
Write-Host "Environment : $EnvironmentNameRaw" -ForegroundColor Cyan
Write-Host "Stack       : $StackFull" -ForegroundColor Cyan
Write-Host "Region      : $Region" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# Fetch APIHUB servers from EC2 using SetupFile-Validation1.2 naming filter (flatten Reservations[].Instances[])
$ec2ListQuery = "Reservations[].Instances[].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,PrivateDnsName:PrivateDnsName,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name,InstanceId:InstanceId,SecurityGroups:SecurityGroups[*].GroupId}"
$NameFilterValues = ($ServerTypes | ForEach-Object { "*$_$ShortRegion$EnvironmentName$EnvironmentStack*" }) -join ","
$DiscoveredRaw = aws ec2 describe-instances `
    --query $ec2ListQuery `
    --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values=$NameFilterValues" "Name=availability-zone,Values=*" `
    --region $Region | ConvertFrom-Json

$DiscoveredInstances = @($DiscoveredRaw | ForEach-Object { $_ } | Where-Object { $_ -and $_.Name })

# Fallback to tag:Type=apihub if Name pattern returned no instances
if (-not $DiscoveredInstances -or $DiscoveredInstances.Count -eq 0) {
    $fallbackFilterArgs = @(
        "Name=instance-state-name,Values=running",
        "Name=tag:Type,Values=apihub,APIHUB,ApiHub",
        "Name=availability-zone,Values=*"
    )
    if ($EnvironmentNameRaw) { $fallbackFilterArgs += "Name=tag:environment,Values=$EnvironmentNameRaw" }
    if ($StackFull) { $fallbackFilterArgs += "Name=tag:stack,Values=$StackFull" }

    $DiscoveredRaw = aws ec2 describe-instances `
        --query $ec2ListQuery `
        --filters $fallbackFilterArgs `
        --region $Region | ConvertFrom-Json
    $DiscoveredInstances = @($DiscoveredRaw | ForEach-Object { $_ } | Where-Object { $_ -and $_.Name })
}

$ServerObjects = @(
    $DiscoveredInstances |
    Select-Object `
        @{n = "Name"; e = { "$($_.Name)".Trim() } },
        @{n = "IpAddress"; e = { if ($_.IpAddress) { "$($_.IpAddress)".Trim() } else { "" } } },
        @{n = "PrivateDnsName"; e = { if ($_.PrivateDnsName) { "$($_.PrivateDnsName)".Trim() } else { "" } } },
        @{n = "InstanceId"; e = { if ($_.InstanceId) { "$($_.InstanceId)".Trim() } else { "" } } },
        @{n = "SecurityGroups"; e = { $_.SecurityGroups } },
        @{n = "serial"; e = {
            $Name = "$($_.Name)".Trim()
            if ($EnvironmentName -and ($Name -match [regex]::Escape("$EnvironmentName$EnvironmentStack"))) {
                $Remaining = ($Name -split [regex]::Escape("$EnvironmentName$EnvironmentStack"))[1]
                $Number = $Remaining -replace "[^0-9]", ""
                if ($Number) { [double]$Number } else { [double]::MaxValue }
            }
            elseif ($Name -match '(\d+)$') {
                [double]$matches[1]
            }
            else {
                [double]::MaxValue
            }
        } } |
    Sort-Object -Property serial
)

$ServerList = @($ServerObjects.Name)

Write-Host ""
Write-Host "Discovered APIHUB Servers:" -ForegroundColor Green
$ServerObjects | ForEach-Object {
    Write-Host "  $($_.Name) (IP: $($_.IpAddress))" -ForegroundColor Green
}

if (-not $ServerObjects -or $ServerObjects.Count -eq 0) {
    Write-Host ""
    Write-Host "No APIHUB servers found for the given criteria. Exiting..." -ForegroundColor Red
    exit 1
}

$MasterHost = $ServerList | Select-Object -First 1
$pingOk = $false
try {
    $ping = New-Object System.Net.NetworkInformation.Ping
    $pingOk = ($ping.Send($MasterHost, 1000).Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
    $ping.Dispose()
} catch {}
if ($pingOk) {
    Write-Host "Master Host - $MasterHost" -ForegroundColor Cyan
} else {
    $MasterHost = $ServerList | Select-Object -Last 1
    Write-Host "Master Host - $MasterHost" -ForegroundColor Cyan
}
Write-Host ("[Timer] EC2 Discovery completed in {0:N1}s" -f $scriptSw.Elapsed.TotalSeconds) -ForegroundColor DarkGray

# ======================================================================
# WINRM SESSION OPTIONS
# ======================================================================

$option = New-PSSessionOption `
    -ProxyAccessType NoProxyServer `
    -OpenTimeout 5000 `
    -OperationTimeout 45000

$timestamp = Get-Date -Format "yyyy-MM-dd_HHmmss"

$htmlFile = "C:\Temp\APIHUBServersValidation$timestamp.html"

# Create C:\Temp if it does not exist

if (-not (Test-Path "C:\Temp")) {

    New-Item `
        -Path "C:\Temp" `
        -ItemType Directory `
        -Force | Out-Null
}

$LocalHostName = (Hostname).ToLower()
$LocalEnvComp  = ($env:COMPUTERNAME).ToLower()
$LocalIPs = @(
    try {
        [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
            Where-Object { $_.AddressFamily -eq 'InterNetwork' } |
            ForEach-Object { $_.IPAddressToString }
    }
    catch { @() }
)

# ======================================================================
# VALIDATION SCRIPTBLOCK (Executed in parallel across servers)
# ======================================================================

$ValidationScriptBlock = {
    param(
        [string]$PassedEnvName,
        [string]$PassedStack
    )

    $srvSw = [System.Diagnostics.Stopwatch]::StartNew()
    $stepTimes = New-Object System.Collections.Generic.List[string]
    $results = @()

    # Read appsettings.json ONCE and reuse across all checks
    $jsonFile = 'D:\ApiHub\PODRedirectService\appsettings.json'
    $appSettingsExists = Test-Path $jsonFile
    $appSettingsRaw = $null
    $appSettingsClean = $null
    $appSettingsJson = $null

    if ($appSettingsExists) {
        try {
            $appSettingsRaw = Get-Content -Path $jsonFile -Raw -Encoding UTF8 -ErrorAction Stop
            $appSettingsClean = $appSettingsRaw -replace '(?s)/\*.*?\*/', ''
            $appSettingsJson = $appSettingsClean | ConvertFrom-Json -ErrorAction Stop
        }
        catch {}
    }

    # Import WebAdministration ONCE
    Import-Module WebAdministration -ErrorAction SilentlyContinue
    $stepTimes.Add(("Init+WebAdmin={0:N1}s" -f $srvSw.Elapsed.TotalSeconds))

    # Preserve system HTTP proxy for AWS/external URLs; increase connection limit for parallel HTTP checks
    [System.Net.ServicePointManager]::DefaultConnectionLimit = 32
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    if (-not ("TrustAllCertsPolicy" -as [type])) {
        Add-Type @"
using System.Net;
using System.Security.Cryptography.X509Certificates;

public class TrustAllCertsPolicy : ICertificatePolicy
{
    public bool CheckValidationResult(
        ServicePoint srvPoint,
        X509Certificate certificate,
        WebRequest request,
        int certificateProblem
    )
    {
        return true;
    }
}
"@
    }
    [System.Net.ServicePointManager]::CertificatePolicy = New-Object TrustAllCertsPolicy

    $httpWorkerScript = {
        param([string]$Uri, [int]$TimeoutMs, [bool]$BypassProxy)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $req = [System.Net.HttpWebRequest]::Create($Uri)
        $req.Method = "GET"
        $req.Timeout = $TimeoutMs
        $req.ReadWriteTimeout = $TimeoutMs
        if ($BypassProxy) { $req.Proxy = $null }
        $resp = $null
        try {
            $resp = [System.Net.HttpWebResponse]$req.GetResponse()
            return [PSCustomObject]@{ Success = $true; StatusCode = [int]$resp.StatusCode; Error = $null; TimedOut = $false }
        }
        catch [System.Net.WebException] {
            $webEx = $_.Exception
            if ($webEx.Response) {
                $errResp = [System.Net.HttpWebResponse]$webEx.Response
                $code = [int]$errResp.StatusCode
                $errResp.Close()
                return [PSCustomObject]@{ Success = $false; StatusCode = $code; Error = $webEx.Message; TimedOut = $false }
            }
            return [PSCustomObject]@{ Success = $false; StatusCode = $null; Error = $webEx.Message; TimedOut = ($webEx.Status -eq [System.Net.WebExceptionStatus]::Timeout) }
        }
        finally {
            if ($resp) { $resp.Close() }
        }
    }

    # Resolve APIHUB URL and PODRedirectService URL up front so all HTTP checks run concurrently in background
    $EnvironmentName = if ($PassedEnvName) { $PassedEnvName.ToUpper().Trim() } else { $null }
    $Stack = if ($PassedStack) { $PassedStack.ToLower().Trim() } else { "" }

    if (-not $EnvironmentName) {
        try {
            $token = Invoke-RestMethod `
                -Method PUT `
                -Uri "http://169.254.169.254/latest/api/token" `
                -Headers @{ "X-aws-ec2-metadata-token-ttl-seconds" = "21600" } `
                -TimeoutSec 1

            $identity = Invoke-RestMethod `
                -Uri "http://169.254.169.254/latest/dynamic/instance-identity/document" `
                -Headers @{ "X-aws-ec2-metadata-token" = $token } `
                -TimeoutSec 1

            $AWSVariables = aws ec2 describe-instances --instance-ids $identity.instanceId --region $identity.region | ConvertFrom-Json
            $Tags = $AWSVariables.Reservations[0].Instances[0].Tags
            $rawEnvTag = ($Tags | Where-Object { $_.Key -ieq 'Environment' } | Select-Object -First 1).Value
            $rawStkTag = ($Tags | Where-Object { $_.Key -ieq 'Stack' } | Select-Object -First 1).Value
            $EnvironmentName = if ($rawEnvTag) { $rawEnvTag.ToUpper().Trim() } else { "QA" }
            $Stack = if ($rawStkTag) { $rawStkTag.ToLower().Trim() } else { "" }
        }
        catch {
            $EnvironmentName = $null
        }
    }

    $APIHUBURL = $null
    if ($EnvironmentName) {
        if ($Stack -eq "blue") {
            $APIHUBURL = switch ($EnvironmentName) {
                "PATUAT" { "https://apihub.patuat-blue-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "PATQA"  { "https://apihub.patqa-blue-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "PERF"   { "https://apihub.perf-blue-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "QA"     { "https://apihub.qa-blue-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "DEV"    { "https://apihub.dev-blue-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "UAT"    { "https://apihub.uat-blue-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "PROD"   { "https://apihub.cc-ss.infra.marcus.com/index.html" }
                default  { $null }
            }
        }
        elseif ($Stack -eq "green") {
            $APIHUBURL = switch ($EnvironmentName) {
                "PATUAT" { "https://apihub.patuat-green-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "PATQA"  { "https://apihub.patqa-green-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "PERF"   { "https://apihub.perf-green-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "QA"     { "https://apihub.qa-green-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "DEV"    { "https://apihub.dev-green-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "UAT"    { "https://apihub.uat-green-us-east-1.cc-ss.infra.marcus.com/index.html" }
                "PROD"   { "https://apihub.cc-ss.infra.marcus.com/index.html" }
                default  { $null }
            }
        }
        else {
            $APIHUBURL = switch ($EnvironmentName) {
                "PATUAT" { "https://apihub.patuat.cc-ss.infra.marcus.com/index.html" }
                "PATQA"  { "https://apihub.patqa.cc-ss.infra.marcus.com/index.html" }
                "PERF"   { "https://apihub.perf.cc-ss.infra.marcus.com/index.html" }
                "QA"     { "https://apihub.qa.cc-ss.infra.marcus.com/index.html" }
                "DEV"    { "https://apihub.dev.cc-ss.infra.marcus.com/index.html" }
                "UAT"    { "https://apihub.uat.cc-ss.infra.marcus.com/index.html" }
                "PROD"   { "https://apihub.cc-ss.infra.marcus.com/index.html" }
                default  { $null }
            }
        }
    }

    $podSitePrecheck = @{ SiteValue = "Not Checked"; SiteStatus = "FAILED"; SiteUrl = $null }
    try {
        if (-not (Test-Path "IIS:\Sites\PODRedirectService")) {
            $podSitePrecheck.SiteValue = "Site Not Found"
        } else {
            $siteBindings = (Get-Item "IIS:\Sites\PODRedirectService").Bindings.Collection
            $httpsB = $siteBindings | Where-Object { $_.protocol -eq "https" } | Select-Object -First 1
            if (-not $httpsB) {
                $podSitePrecheck.SiteValue = "No HTTPS Binding"
            } else {
                $ipAddr = $httpsB.bindingInformation.Split(':')[0]
                if ($ipAddr -eq "*" -or [string]::IsNullOrWhiteSpace($ipAddr)) { $ipAddr = "localhost" }
                $podSitePrecheck.SiteUrl = "https://$ipAddr/Index.html"
                $podSitePrecheck.SiteValue = $podSitePrecheck.SiteUrl
            }
        }
    } catch {
        $podSitePrecheck.SiteValue = $_.Exception.Message
    }

    # Queue all HTTP requests in parallel right now so they overlap with AWS Secrets / IIS / Cert / DNS checks
    $httpQueue = New-Object System.Collections.Generic.List[object]
    $apiUrlPre = $null; $apiStaticResult = $null
    if ($appSettingsExists -and $null -ne $appSettingsRaw) {
        if ($appSettingsJson -and $appSettingsJson.APIURL) { $apiUrlPre = $appSettingsJson.APIURL }
        elseif ($appSettingsRaw -match '"APIURL"\s*:\s*"([^"]+)"') { $apiUrlPre = $matches[1] }
        if ($apiUrlPre) {
            $baseApiUrl = $apiUrlPre -replace '/\{0\}.*$', ''
            if ($baseApiUrl -notmatch [regex]::Escape('accounts/issuerAccountIds')) {
                $apiStaticResult = 'FAILED - API URL is Not Expected'
            } else {
                $httpQueue.Add(@{ Key = 'APIURL'; Uri = $baseApiUrl })
            }
        } else { $apiStaticResult = 'APIURL Missing' }
    } else { $apiStaticResult = 'JSON File Not Found' }

    $podPreList = New-Object System.Collections.Generic.List[object]
    if ($appSettingsExists -and $null -ne $appSettingsRaw) {
        foreach ($m in ([regex]::Matches($appSettingsRaw, '"(POD\d+)"\s*:\s*"([^"]+)"'))) {
            $kName = $m.Groups[1].Value; $pUrl = $m.Groups[2].Value
            if ($kName -match '^POD[124]$') {
                $pItem = @{ Check = $kName; Value = $pUrl; QueueKey = $null; StaticStatus = $null }
                try {
                    $pBase = ([uri]$pUrl).GetLeftPart([System.UriPartial]::Authority)
                    $pItem.QueueKey = "POD_$kName"
                    $httpQueue.Add(@{ Key = $pItem.QueueKey; Uri = $pBase })
                } catch { $pItem.StaticStatus = "Error: $($_.Exception.Message)" }
                $podPreList.Add($pItem)
            }
        }
    }

    if ($APIHUBURL) { $httpQueue.Add(@{ Key = 'APIHUBURL'; Uri = $APIHUBURL }) }

    $authUrlPre = $null; $authStaticStatus = $null
    if ($appSettingsExists -and $null -ne $appSettingsRaw) {
        $authUrlPre = if ($appSettingsJson -and $appSettingsJson.AuthUrl) { $appSettingsJson.AuthUrl }
                      elseif ($appSettingsRaw -match '"AuthUrl"\s*:\s*"([^"]+)"') { $Matches[1] } else { $null }
        if ($authUrlPre) {
            if ($authUrlPre -match '^(https?:\/\/[^\/]+)') {
                $httpQueue.Add(@{ Key = 'AuthURL'; Uri = $Matches[1] })
            } else { $authStaticStatus = "Invalid URL" }
        } else { $authUrlPre = "AuthUrl Missing"; $authStaticStatus = "FAILED" }
    } else { $authUrlPre = "JSON File Missing"; $authStaticStatus = "FAILED" }

    if ($podSitePrecheck.SiteUrl) { $httpQueue.Add(@{ Key = 'PODSite'; Uri = $podSitePrecheck.SiteUrl; BypassProxy = $true }) }

    $httpPool = $null
    $httpHandles = New-Object System.Collections.Generic.List[object]
    $httpStartMs = $srvSw.ElapsedMilliseconds
    if ($httpQueue.Count -gt 0) {
        $httpPool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, 8)
        $httpPool.Open()
        foreach ($hq in $httpQueue) {
            $bypass = if ($hq.BypassProxy) { $true } else { $false }
            $psHttp = [PowerShell]::Create()
            $psHttp.RunspacePool = $httpPool
            $null = $psHttp.AddScript($httpWorkerScript).AddArgument($hq.Uri).AddArgument(10000).AddArgument($bypass)
            $httpHandles.Add([PSCustomObject]@{ Key = $hq.Key; PS = $psHttp; Handle = $psHttp.BeginInvoke() })
        }
    }
    $httpResultsMap = @{}

            # ==========================================================
            # LOG FOLDER CHECK
            # ==========================================================

            $expectedJsonLine = '"path": "D:/Logs/APIHUB/MergeAcrossAPI.log"'
            $expectedResolvedPath = "D:\Logs\APIHUB"
            $logResult = 'FAILED'

            if ($appSettingsExists -and $null -ne $appSettingsRaw) {
                $matchFound = $appSettingsRaw -match [regex]::Escape($expectedJsonLine)
                $folderExists = Test-Path $expectedResolvedPath

                if ($matchFound -and $folderExists) { $logResult = 'PASSED' }
                elseif ($matchFound -and -not $folderExists) { $logResult = 'Folder Missing' }
                elseif (-not $matchFound -and $folderExists) { $logResult = 'Path Mismatch in JSON' }
                else { $logResult = 'JSON Path & Folder Missing' }
            }
            else {
                $logResult = 'JSON File Not Found'
            }

            $results += [PSCustomObject]@{
                Check  = 'Log Folder'
                Value  = $expectedResolvedPath
                Status = $logResult
            }

            # ==========================================================
            # CERT FOLDER CHECK
            # ==========================================================

            $expectedJsonLine = '"CertFolder": "D:/CertFolder"'
            $resolvedPath = 'D:\CertFolder'
            $certResult = 'FAILED'

            if ($appSettingsExists -and $null -ne $appSettingsRaw) {
                $matchFound = $appSettingsRaw -match [regex]::Escape($expectedJsonLine)
                $folderExists = Test-Path $resolvedPath

                if ($matchFound -and $folderExists) { $certResult = 'PASSED' }
                elseif ($matchFound -and -not $folderExists) { $certResult = 'Folder Missing' }
                elseif (-not $matchFound -and $folderExists) { $certResult = 'Path Mismatch in JSON' }
                else { $certResult = 'JSON Path & Folder Missing' }
            }
            else {
                $certResult = 'JSON File Not Found'
            }

            $results += [PSCustomObject]@{
                Check  = 'Cert Folder'
                Value  = $resolvedPath
                Status = $certResult
            }

            # ==========================================================
            # COLLECT PARALLEL HTTP BATCH RESULTS (Hard 11s total cap)
            # ==========================================================

            if ($httpHandles.Count -gt 0) {
                $deadlineMs = $httpStartMs + 11000
                foreach ($hh in $httpHandles) {
                    $remMs = [Math]::Max(50, [int]($deadlineMs - $srvSw.ElapsedMilliseconds))
                    if (-not $hh.Handle.IsCompleted) {
                        $null = $hh.Handle.AsyncWaitHandle.WaitOne($remMs, $false)
                    }
                    if ($hh.Handle.IsCompleted) {
                        try {
                            $out = $hh.PS.EndInvoke($hh.Handle) | Select-Object -First 1
                            $httpResultsMap[$hh.Key] = $out
                        } catch {
                            $httpResultsMap[$hh.Key] = [PSCustomObject]@{ Success = $false; StatusCode = $null; Error = $_.Exception.Message; TimedOut = $false }
                        }
                    } else {
                        try { $hh.PS.Stop() } catch {}
                        $httpResultsMap[$hh.Key] = [PSCustomObject]@{ Success = $false; StatusCode = $null; Error = "Request Timed Out"; TimedOut = $true }
                    }
                    $hh.PS.Dispose()
                }
                if ($httpPool) { $httpPool.Close(); $httpPool.Dispose() }
            }
            $stepTimes.Add(("HttpWaitEnd={0:N1}s" -f $srvSw.Elapsed.TotalSeconds))

            # ==========================================================
            # API URL VALIDATION
            # ==========================================================

            $apiResult = if ($apiStaticResult) { $apiStaticResult } else {
                $httpRes = $httpResultsMap['APIURL']
                if (-not $httpRes) { 'Error: No response' }
                elseif ($httpRes.Success) {
                    if ($httpRes.StatusCode -eq 200) { 'Live (Unexpected 200)' }
                    else { "Unexpected ($($httpRes.StatusCode))" }
                }
                elseif ($null -ne $httpRes.StatusCode) {
                    if ($httpRes.StatusCode -eq 401) { 'PASSED' }
                    else { "Unexpected ($($httpRes.StatusCode))" }
                }
                else { "Error: $($httpRes.Error)" }
            }

            $results += [PSCustomObject]@{
                Check  = 'API URL'
                Value  = $apiUrlPre
                Status = $apiResult
            }

            # ==========================================================
            # POD URL VALIDATION
            # ==========================================================

            if ($appSettingsExists -and $null -ne $appSettingsRaw) {
                foreach ($pItem in $podPreList) {
                    $status = if ($pItem.StaticStatus) { $pItem.StaticStatus } else {
                        $httpRes = $httpResultsMap[$pItem.QueueKey]
                        if (-not $httpRes) { 'Error: No response' }
                        elseif ($httpRes.Success) {
                            if ($httpRes.StatusCode -eq 200) { 'PASSED' }
                            else { "UnPASSED ($($httpRes.StatusCode))" }
                        }
                        elseif ($httpRes.TimedOut) { 'Error: Request Timed Out' }
                        elseif ($null -ne $httpRes.StatusCode) { "Error: HTTP $($httpRes.StatusCode)" }
                        else { "Error: $($httpRes.Error)" }
                    }
                    $results += [PSCustomObject]@{
                        Check  = $pItem.Check
                        Value  = $pItem.Value
                        Status = $status
                    }
                }
            }
            else {
                $results += [PSCustomObject]@{
                    Check  = 'POD URLs'
                    Value  = ''
                    Status = 'JSON File Not Found'
                }
            }

            # ==========================================================
            # AWS SECRET KEY VALIDATION
            # ==========================================================

            $secSwStart = $srvSw.Elapsed.TotalSeconds
            if ($appSettingsJson) {
                $secRegion = $appSettingsJson.AWSConfiguration.SecretManagerRegionEndpointName
                $secClient = $null

                # Fast path: try AWS.Tools.SecretsManager or direct AWSSDK.SecretsManager.dll (~0.2s) before AWSPowerShell (~40s)
                if (-not (Get-Command Get-SECSecretValue -ErrorAction SilentlyContinue)) {
                    Import-Module AWS.Tools.SecretsManager -ErrorAction SilentlyContinue
                }
                if (-not (Get-Command Get-SECSecretValue -ErrorAction SilentlyContinue)) {
                    $sdkPaths = @(
                        "D:\ApiHub\PODRedirectService",
                        "C:\Program Files (x86)\AWS Tools\PowerShell\AWSPowerShell",
                        "C:\Program Files\AWS Tools\PowerShell\AWSPowerShell"
                    )
                    foreach ($sp in $sdkPaths) {
                        $coreDll = Join-Path $sp "AWSSDK.Core.dll"
                        $smDll   = Join-Path $sp "AWSSDK.SecretsManager.dll"
                        if ((Test-Path $coreDll) -and (Test-Path $smDll)) {
                            try {
                                Add-Type -Path $coreDll -ErrorAction SilentlyContinue
                                Add-Type -Path $smDll -ErrorAction SilentlyContinue
                                $regEp = [Amazon.RegionEndpoint]::GetBySystemName($secRegion)
                                $secClient = New-Object Amazon.SecretsManager.AmazonSecretsManagerClient($regEp)
                                break
                            } catch { $secClient = $null }
                        }
                    }
                }

                $secretKeys = @(
                    "APIUserId",
                    "APIPassword",
                    "AuthorizationUserIdAWSKey",
                    "AuthorizationPwdAWSKey"
                )

                foreach ($key in $secretKeys) {
                    $secretId = $appSettingsJson.AWSConfiguration.$key
                    if (-not $secretId) {
                        $status = "Missing in JSON"
                        $secretId = ''
                    }
                    else {
                        try {
                            if ($secClient) {
                                $smReq = New-Object Amazon.SecretsManager.Model.GetSecretValueRequest
                                $smReq.SecretId = $secretId
                                $secretValue = $secClient.GetSecretValue($smReq)
                            } else {
                                $secretValue = Get-SECSecretValue `
                                    -Region $secRegion `
                                    -SecretId $secretId `
                                    -ErrorAction Stop
                            }

                            if ($secretValue.SecretString) { $status = "PASSED" }
                            else { $status = "UnPASSED (no value returned)" }
                        }
                        catch {
                            $status = "UnPASSED ($($_.Exception.Message))"
                        }
                    }

                    $results += [PSCustomObject]@{
                        Check  = "Secret Key - $key"
                        Value  = $secretId
                        Status = $status
                    }
                }
                if ($secClient) { try { $secClient.Dispose() } catch {} }
            }
            elseif ($appSettingsExists) {
                $results += [PSCustomObject]@{
                    Check  = 'Secret Keys'
                    Value  = ''
                    Status = "Failed to read JSON"
                }
            }
            else {
                $results += [PSCustomObject]@{
                    Check  = 'Secret Keys'
                    Value  = ''
                    Status = 'JSON File Not Found'
                }
            }
            $stepTimes.Add(("Secrets={0:N1}s" -f ($srvSw.Elapsed.TotalSeconds - $secSwStart)))

            # ==========================================================
            # SECRET MANAGER REGION VALIDATION
            # ==========================================================

            $ThisServer = (hostname).ToLower()
            $ShortRegion = "UNKNOWN"
            $hostnameRegionMap = @{
                'e1' = 'us-east-1'
                'w2' = 'us-west-2'
            }
            foreach ($key in $hostnameRegionMap.Keys) {
                if ($ThisServer -match $key) { $ShortRegion = $key; break }
            }
            $expectedRegion = if ($ShortRegion -ne "UNKNOWN") { $hostnameRegionMap[$ShortRegion] } else { "UNKNOWN" }

            if ($appSettingsJson) {
                $regionValue = $appSettingsJson.AWSConfiguration.SecretManagerRegionEndpointName
                if (-not $regionValue) {
                    $status = "FAILED"
                    $value = "Missing in JSON"
                }
                elseif ($expectedRegion -eq "UNKNOWN") {
                    if ($regionValue -in $hostnameRegionMap.Values) { $status = "PASSED"; $value = $regionValue }
                    else { $status = "FAILED"; $value = "Unknown server region & invalid JSON value: $regionValue" }
                }
                elseif ($regionValue -eq $expectedRegion) {
                    $status = "PASSED"
                    $value = $regionValue
                }
                else {
                    $status = "FAILED"
                    $value = "Found: $regionValue | Expected: $expectedRegion"
                }
            }
            elseif ($appSettingsExists) {
                $status = "FAILED"
                $value = "Error parsing JSON"
            }
            else {
                $status = "FAILED"
                $value = "JSON File Not Found"
            }

            $results += [PSCustomObject]@{
                Check  = "SecretManagerRegionEndpointName"
                Value  = $value
                Status = $status
            }

            # ==========================================================
            # APPPOOL VALIDATION
            # ==========================================================

            $Computername = $env:COMPUTERNAME
            $Locations = @("PODRedirectService")
            $ExpectedAppPools = @{ "PODRedirectService" = "APIHUB" }

            if ($Locations.Count -eq 0) {

                $results += [PSCustomObject]@{
                    Check  = "AppPool"
                    Value  = ""
                    Status =
                        "No relevant IIS sites for this server ($Computername)"
                }
            }
            else {

                foreach ($Location in $Locations) {

                    try {

                        if (Test-Path "IIS:\Sites\$Location") {

                            $site =
                                Get-Item "IIS:\Sites\$Location"

                            $appPoolName =
                                $site.ApplicationPool

                            $expectedAppPool =
                                $ExpectedAppPools[$Location]

                            if ($appPoolName -eq $expectedAppPool) {

                                $status = "PASSED"
                            }
                            else {

                                $status =
                                    "FAILED (Expected: $expectedAppPool)"
                            }
                        }
                        else {

                            $status =
                                "WARNING (Site Not Found)"

                            $appPoolName = ""
                        }
                    }
                    catch {

                        $status =
                            "ERROR: $($_.Exception.Message)"

                        $appPoolName = ""
                    }

                    $results += [PSCustomObject]@{
                        Check  = "AppPool Validate"
                        Value  = $appPoolName
                        Status = $status
                    }
                }
            }

            # ==========================================================
            # SITE PROTOCOL VALIDATION
            # ==========================================================

            $ConfirmPreference = 'High'

            $Locations = @(
                "PODRedirectService"
            )

            foreach ($Location in $Locations) {

                $status = ""

                $protocols = ""

                try {

                    if (-not (Test-Path "IIS:\Sites\$Location")) {

                        $status =
                            "WARNING: Site Not Found"

                        $protocols = "N/A"
                    }
                    else {

                        $Bindings =
                            Get-WebBinding `
                                -Name $Location `
                                -ErrorAction SilentlyContinue |
                            Select-Object -ExpandProperty protocol

                        if (-not $Bindings) {

                            $protocols = "None"

                            $status =
                                "FAILED: No bindings found"
                        }
                        else {

                            $protocols =
                                (
                                    $Bindings |
                                    Sort-Object -Unique |
                                    ForEach-Object {
                                        $_.ToUpper()
                                    }
                                ) -join "/"

                            $hasHttp =
                                $Bindings |
                                Where-Object {
                                    $_ -ieq "http"
                                }

                            $hasHttps =
                                $Bindings |
                                Where-Object {
                                    $_ -ieq "https"
                                }

                            if ($hasHttp -and $hasHttps) {

                                $status = "PASSED"
                            }
                            elseif ($hasHttp) {

                                $status = "WARNING: Only HTTP"
                            }
                            elseif ($hasHttps) {

                                $status = "WARNING: Only HTTPS"
                            }
                            else {

                                $status =
                                    "FAILED: Unknown protocols"
                            }
                        }
                    }
                }
                catch {

                    $status =
                        "ERROR: $($_.Exception.Message)"

                    $protocols = "N/A"
                }

                $results += [PSCustomObject]@{
                    Check  = "Site Protocols"
                    Value  = $protocols
                    Status = $status
                }
            }

            # ==========================================================
            # APIHUB URL VALIDATION (Uses parallel HTTP result)
            # ==========================================================

            if (-not $APIHUBURL) {
                $results += [PSCustomObject]@{
                    Check  = "APIHUB URL Check"
                    Value  = "Unknown environment: $EnvironmentName"
                    Status = "FAILED"
                }
            }
            else {
                $httpRes = $httpResultsMap['APIHUBURL']
                if (-not $httpRes) {
                    $urlStatus = "FAILED"; $urlValue = "Error: No response"
                }
                elseif ($httpRes.Success) {
                    if ($httpRes.StatusCode -eq 200) {
                        $urlStatus = "PASSED"; $urlValue = "HTTP 200 OK"
                    }
                    else {
                        $urlStatus = "FAILED"; $urlValue = "HTTP Status Code: $($httpRes.StatusCode)"
                    }
                }
                elseif ($null -ne $httpRes.StatusCode) {
                    $urlStatus = "FAILED"; $urlValue = "HTTP Status Code: $($httpRes.StatusCode)"
                }
                else {
                    $urlStatus = "FAILED"; $urlValue = "Error: $($httpRes.Error)"
                }

                $results += [PSCustomObject]@{
                    Check  = "APIHUB URL Check"
                    Value  = $urlValue
                    Status = $urlStatus
                }
            }

            # ==========================================================
            # IIS CERT EXPIRATION CHECK
            # ==========================================================

            $now = Get-Date
            $warningDays = 30
            $sites = Get-ChildItem IIS:\Sites -ErrorAction SilentlyContinue
            $myCerts = @(Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue)

            foreach ($site in $sites) {
                $siteName = $site.Name
                $bindings = $site.Bindings.Collection

                foreach ($binding in $bindings) {
                    if ($binding.Protocol -eq 'https') {
                        if (-not $binding.CertificateHash) {
                            $results += [PSCustomObject]@{
                                Check  = "Cert Expiry - $siteName ($($binding.BindingInformation))"
                                Value  = "No certificate assigned"
                                Status = "FAILED"
                            }
                            continue
                        }

                        $bindingThumb = ($binding.CertificateHash).Replace(" ", "")
                        $cert = $myCerts | Where-Object { $_.Thumbprint -eq $bindingThumb } | Select-Object -First 1

                        if ($cert) {
                            $expirationDate = $cert.NotAfter
                            $expDateStr = $expirationDate.ToString('yyyy-MM-dd HH\:mm\:ss')

                            if ($expirationDate -le $now) {
                                $status = "FAILED"
                                $value = "Expired on: $expDateStr"
                            }
                            elseif ($expirationDate -le $now.AddDays($warningDays)) {
                                $status = "WARNING"
                                $value = "Expires soon: $expDateStr"
                            }
                            else {
                                $status = "PASSED"
                                $value = "Expires: $expDateStr"
                            }
                        }
                        else {
                            $status = "FAILED"
                            $value = "Certificate not found"
                        }

                        $results += [PSCustomObject]@{
                            Check  = "Cert Expiry - $siteName ($($binding.BindingInformation))"
                            Value  = $value
                            Status = $status
                        }
                    }
                }
            }

            # ==========================================================
            # FOLDER CERTIFICATE EXPIRATION
            # ==========================================================

            $certFolder = 'D:\CertFolder'

            $currentDate = Get-Date

            $warningDays = 30

            if (Test-Path $certFolder) {

                Get-ChildItem `
                    -Path $certFolder `
                    -Filter *.cer |
                ForEach-Object {

                    try {

                        $cert =
                            New-Object System.Security.Cryptography.X509Certificates.X509Certificate2

                        $cert.Import($_.FullName)

                        $expiryDate =
                            $cert.NotAfter

                        $expDateStr =
                            $expiryDate.ToString(
                                'yyyy-MM-dd HH\:mm\:ss'
                            )

                        if ($expiryDate -le $currentDate) {

                            $status = "FAILED"

                            $value =
                                "Expired on: $expDateStr"
                        }
                        elseif (
                            $expiryDate -le
                            $currentDate.AddDays($warningDays)
                        ) {

                            $status = "WARNING"

                            $value =
                                "Expires soon: $expDateStr"
                        }
                        else {

                            $status = "PASSED"

                            $value =
                                "Expires: $expDateStr"
                        }

                        $results += [PSCustomObject]@{
                            Check =
                                "Folder Cert Expiry - $($_.Name)"

                            Value  = $value
                            Status = $status
                        }
                    }
                    catch {

                        $results += [PSCustomObject]@{
                            Check =
                                "Folder Cert Expiry - $($_.Name)"

                            Value =
                                "Error: $($_.Exception.Message)"

                            Status = "FAILED"
                        }
                    }
                }
            }
            else {

                $results += [PSCustomObject]@{
                    Check  = "Folder Cert Expiry"
                    Value  = "Folder not found: $certFolder"
                    Status = "FAILED"
                }
            }

            # ==========================================================
            # APIHUB DLL VERSION
            # ==========================================================

            $DllPath =
                "D:\ApiHub\PODRedirectService\clrjit.dll"

            if (Test-Path $DllPath) {

                try {

                    $versionInfo =
                        (Get-Item $DllPath).VersionInfo

                    $fileVersion =
                        $versionInfo.FileVersion.Split(" ")[0]

                    $results += [PSCustomObject]@{
                        Check  = "APIHUB DLL Version"
                        Value  = $fileVersion
                        Status = "PASSED"
                    }
                }
                catch {

                    $results += [PSCustomObject]@{
                        Check  = "APIHUB DLL Version"
                        Value =
                            "Error: $($_.Exception.Message)"
                        Status = "FAILED"
                    }
                }
            }
            else {

                $results += [PSCustomObject]@{
                    Check  = "APIHUB DLL Version"
                    Value =
                        "File not found: $DllPath"
                    Status = "FAILED"
                }
            }

            # ==========================================================
            # AUTH URL VALIDATION (Uses parallel HTTP result)
            # ==========================================================

            $checkName = "AuthURL"
            $value = $authUrlPre
            $status = if ($authStaticStatus) { $authStaticStatus } else {
                $httpRes = $httpResultsMap['AuthURL']
                if ($httpRes -and $httpRes.Success) { "PASSED" }
                elseif ($httpRes -and $null -ne $httpRes.StatusCode) { $httpRes.StatusCode }
                else { "Unreachable" }
            }

            $results = $results | Where-Object { $_.Check -ne $checkName }
            $results += [PSCustomObject]@{
                Check  = $checkName
                Value  = $value
                Status = $status
            }

            # ==========================================================
            # PODREDIRECTSERVICE SITE ACCESS (Uses parallel HTTP result)
            # ==========================================================

            $checkName = "PODRedirectService Site Access"
            $value = $podSitePrecheck.SiteValue
            $status = if (-not $podSitePrecheck.SiteUrl) { $podSitePrecheck.SiteStatus } else {
                $httpRes = $httpResultsMap['PODSite']
                if ($httpRes -and $httpRes.Success) {
                    if ($httpRes.StatusCode -eq 200) { "PASSED" }
                    else { "HTTP $($httpRes.StatusCode)" }
                }
                elseif ($httpRes -and $null -ne $httpRes.StatusCode) {
                    "HTTP $($httpRes.StatusCode)"
                }
                else {
                    "Unreachable"
                }
            }

            $results = $results | Where-Object { $_.Check -ne $checkName }
            $results += [PSCustomObject]@{
                Check  = $checkName
                Value  = $value
                Status = $status
            }

            # ==========================================================
            # DNS RESOLVER / SERVICE IP VALIDATION
            # ==========================================================

            $dnsHostName =
                "ccservices.corecard.com"

            $dnsResolverValue = ""

            $serviceIPValue = ""

            $dnsStatus = "FAILED"

            try {

                $dnsResolver = @(
                    Get-DnsClientServerAddress `
                        -AddressFamily IPv4 |
                    ForEach-Object {
                        $_.ServerAddresses
                    }
                ) |
                Where-Object {
                    $_
                }

                if ($dnsResolver) {

                    $dnsResolverValue =
                        $dnsResolver -join ", "
                }
                else {

                    $dnsResolverValue =
                        "DNS Resolver IP Not Found"
                }

                $serviceIPs = @(
                    Resolve-DnsName `
                        -Name $dnsHostName `
                        -Type A `
                        -DnsOnly `
                        -ErrorAction Stop |
                    Where-Object {
                        $_.IPAddress
                    } |
                    Select-Object -ExpandProperty IPAddress
                )

                if ($serviceIPs) {

                    $serviceIPValue =
                        $serviceIPs -join ", "

                    $dnsStatus = "PASSED"
                }
                else {

                    $serviceIPValue =
                        "Service IP Not Found"

                    $dnsStatus = "FAILED"
                }
            }
            catch {

                $dnsStatus = "FAILED"

                $serviceIPValue =
                    "Error: $($_.Exception.Message)"
            }

            $results += [PSCustomObject]@{
                Check  = "DNS Resolver IP"
                Value  = $dnsResolverValue
                Status = $dnsStatus
            }

            $results += [PSCustomObject]@{
                Check  = "Service IP - $dnsHostName"
                Value  = $serviceIPValue
                Status = $dnsStatus
            }

            # ==========================================================
            # RETURN RESULTS
            # ==========================================================

            $stepTimes.Add(("Total={0:N1}s" -f $srvSw.Elapsed.TotalSeconds))
            $results += [PSCustomObject]@{
                Check  = "__TIMING__"
                Value  = ($stepTimes -join " | ")
                Status = "INFO"
            }

            $results

            # ==========================================================
            # REMOTE SERVER VALIDATION END
            # ==========================================================
}

# ======================================================================
# VALIDATION EXECUTION (Parallel Local Runspace + Parallel WinRM Batch)
# ======================================================================

$AllResults = @()
$LocalTargets = @()
$RemoteTargets = @()

foreach ($ServerObj in $ServerObjects) {
    $srvName = $ServerObj.Name
    $srvIP = $ServerObj.IpAddress
    $isLocal = ($srvName.ToLower() -eq $LocalHostName) -or
               ($srvName.ToLower() -eq $LocalEnvComp) -or
               ($srvName -ieq "localhost") -or
               ($srvName -eq "127.0.0.1") -or
               ($srvIP -and ($LocalIPs -contains $srvIP))

    if ($isLocal) {
        $LocalTargets += $ServerObj
    } else {
        $RemoteTargets += $ServerObj
    }
}

# Start local validation asynchronously so local + remote servers run concurrently
$LocalJobs = @()
foreach ($LocalObj in $LocalTargets) {
    $Server = $LocalObj.Name
    Write-Host "Starting local validation for '$Server'..." -ForegroundColor Green
    $ps = [PowerShell]::Create()
    $null = $ps.AddScript($ValidationScriptBlock).AddArgument($EnvironmentName).AddArgument($StackFull)
    $LocalJobs += [PSCustomObject]@{
        Server = $Server
        PS     = $ps
        Handle = $ps.BeginInvoke()
    }
}

# Execute all remote targets in a single parallel WinRM batch (no host/TrustedHosts edits)
$SucceededRemoteNames = @()
$RemoteErrorMap = @{}
if ($RemoteTargets.Count -gt 0) {
    $RemoteNames = @($RemoteTargets | ForEach-Object { $_.Name })
    Write-Host "`nRunning validation in parallel across $($RemoteNames.Count) remote server(s): $($RemoteNames -join ', ')..." -ForegroundColor Cyan

    $invokeErrors = @()
    $parallelResults = Invoke-Command `
        -ComputerName $RemoteNames `
        -SessionOption $option `
        -ThrottleLimit 32 `
        -ArgumentList @($EnvironmentName, $StackFull) `
        -ScriptBlock $ValidationScriptBlock `
        -ErrorAction SilentlyContinue `
        -ErrorVariable invokeErrors

    if ($parallelResults) {
        $filteredRemote = @()
        foreach ($item in $parallelResults) {
            if (-not $item) { continue }
            if ($item.Check -eq "__TIMING__") {
                Write-Host ("[Timer] {0}: {1}" -f $item.PSComputerName, $item.Value) -ForegroundColor DarkGray
                continue
            }
            if ($item.PSComputerName) {
                $matchedTarget = $RemoteTargets | Where-Object { $_.Name -ieq $item.PSComputerName } | Select-Object -First 1
                $canonicalName = if ($matchedTarget) { $matchedTarget.Name } else { $item.PSComputerName }
                $item | Add-Member -MemberType NoteProperty -Name "PSComputerName" -Value $canonicalName -Force
                if ($SucceededRemoteNames -notcontains $canonicalName) {
                    $SucceededRemoteNames += $canonicalName
                }
            }
            $filteredRemote += $item
        }
        $AllResults += $filteredRemote
    }

    foreach ($err in $invokeErrors) {
        $errTarget = if ($err.TargetObject) {
            "$($err.TargetObject)".Trim()
        } elseif ($err.OriginInfo -and $err.OriginInfo.PSComputerName) {
            "$($err.OriginInfo.PSComputerName)".Trim()
        } else {
            ""
        }
        if ($errTarget -and -not $RemoteErrorMap.ContainsKey($errTarget)) {
            $RemoteErrorMap[$errTarget] = $err.Exception.Message
        }
    }

    foreach ($ServerObj in $RemoteTargets) {
        $Server = $ServerObj.Name
        if ($SucceededRemoteNames -notcontains $Server) {
            $errMsg = if ($RemoteErrorMap.ContainsKey($Server)) { $RemoteErrorMap[$Server] } else { "WinRM connection failed or returned no data." }
            Write-Host "Validation failed for $Server`: $errMsg" -ForegroundColor Red
            $AllResults += [PSCustomObject]@{
                PSComputerName = $Server
                Check          = "WinRM Connection"
                Value          = $errMsg
                Status         = "FAILED"
            }
        }
    }
}

# Collect local async validation results
foreach ($job in $LocalJobs) {
    $Server = $job.Server
    try {
        $localResults = $job.PS.EndInvoke($job.Handle)
        $filteredLocal = @()
        foreach ($item in $localResults) {
            if (-not $item) { continue }
            if ($item.Check -eq "__TIMING__") {
                Write-Host ("[Timer] {0}: {1}" -f $Server, $item.Value) -ForegroundColor DarkGray
                continue
            }
            $item | Add-Member -MemberType NoteProperty -Name "PSComputerName" -Value $Server -Force
            $filteredLocal += $item
        }
        $AllResults += $filteredLocal
        Write-Host "Validation completed for local server '$Server'" -ForegroundColor Green
    }
    catch {
        Write-Host "Validation failed for $Server`: $($_.Exception.Message)" -ForegroundColor Red
        $AllResults += [PSCustomObject]@{
            PSComputerName = $Server
            Check          = "WinRM Connection"
            Value          = $_.Exception.Message
            Status         = "FAILED"
        }
    }
    finally {
        $job.PS.Dispose()
    }
}

# ======================================================================
# HTML REPORT
# ======================================================================

# Collect distinct servers maintaining input order
$DistinctServers = @()
if ($ServerObjects) {
    $DistinctServers = @($ServerObjects | Select-Object -ExpandProperty Name -Unique)
}
elseif ($ServerList) {
    $DistinctServers = @($ServerList | Select-Object -Unique)
}
else {
    $DistinctServers = @($AllResults | Where-Object { $_.PSComputerName } | Select-Object -ExpandProperty PSComputerName -Unique)
}
foreach ($srv in ($AllResults | Where-Object { $_.PSComputerName } | Select-Object -ExpandProperty PSComputerName -Unique)) {
    if ($srv -and ($DistinctServers -notcontains $srv)) {
        $DistinctServers += $srv
    }
}

# Normalize any host-specific IP bindings in check names like "Cert Expiry - Site (IP:Port:)" -> "Cert Expiry - Site"
foreach ($r in $AllResults) {
    if ($r.Check -match '^(Cert Expiry\s*-\s*[^(\r\n]+)\s*\(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}:.*?\)$') {
        $r.Check = $Matches[1].Trim()
    }
}

# Collect all distinct validation checks in appearance order (excluding WinRM Connection unless it is the only check)
$DistinctChecks = [System.Collections.Generic.List[string]]::new()
foreach ($r in $AllResults) {
    if ($r.Check -and ($r.Check -ne "WinRM Connection") -and (-not $DistinctChecks.Contains($r.Check))) {
        $DistinctChecks.Add($r.Check)
    }
}
if ($DistinctChecks.Count -eq 0) {
    $DistinctChecks.Add("WinRM Connection")
}

if (-not $MasterHost -or ($DistinctServers -and ($DistinctServers -notcontains $MasterHost))) {
    $MasterHost = if ($DistinctServers) { $DistinctServers | Select-Object -First 1 } else { "MASTER" }
}

# Table 1: Master Host Header & Row (Expected Values)
$t1HeaderCells = foreach ($chk in $DistinctChecks) {
    $chkEsc = [System.Net.WebUtility]::HtmlEncode($chk)
    "<TD><B>$chkEsc</B></TD>"
}
$t1Header = "<TR bgcolor=gray align=center><TD><B>Master Host</B></TD>$($t1HeaderCells -join '')</TR>"

$t1MasterCells = foreach ($chk in $DistinctChecks) {
    $m = $AllResults | Where-Object { $_.PSComputerName -eq $MasterHost -and $_.Check -eq $chk } | Select-Object -First 1
    $rawVal = if ($m -and $m.Value) { "$($m.Value)".Trim() } else { "PASSED" }
    $dispVal = if ($rawVal.Length -gt 60) { [System.Net.WebUtility]::HtmlEncode($rawVal.Substring(0, 57) + "...") } else { [System.Net.WebUtility]::HtmlEncode($rawVal) }
    $titleEsc = [System.Net.WebUtility]::HtmlEncode($rawVal)
    "<TD align=center bgcolor=white title='$titleEsc'>$dispVal</TD>"
}
$t1MasterRow = "<TR align=center><TD><B>$($MasterHost.ToUpper())</B></TD>$($t1MasterCells -join '')</TR>"

# Table 2: WEB Server Header & Server Rows (Actual Values)
$t2HeaderCells = foreach ($chk in $DistinctChecks) {
    $chkEsc = [System.Net.WebUtility]::HtmlEncode($chk)
    "<TD><B>$chkEsc</B></TD>"
}
$t2Header = "<TR bgcolor=gray align=center><TD><B>WEB Server</B></TD>$($t2HeaderCells -join '')</TR>"

$t2Rows = foreach ($srv in $DistinctServers) {
    $winrmFail = $AllResults | Where-Object { $_.PSComputerName -eq $srv -and $_.Check -eq "WinRM Connection" -and "$($_.Status)".ToUpper() -eq "FAILED" } | Select-Object -First 1

    if ($winrmFail -and ($DistinctChecks[0] -ne "WinRM Connection")) {
        $errEsc = [System.Net.WebUtility]::HtmlEncode($winrmFail.Value)
        "<TR align=center>
            <TD><B>$($srv.ToUpper())</B></TD>
            <TD colspan='$($DistinctChecks.Count)' align=center bgcolor='LightSalmon' title='$errEsc'><strong>WinRM Connection Failed:</strong> $errEsc</TD>
        </TR>"
    }
    else {
        $rowCells = foreach ($chk in $DistinctChecks) {
            $match = $AllResults | Where-Object { $_.PSComputerName -eq $srv -and $_.Check -eq $chk } | Select-Object -Last 1
            if ($match) {
                $statusNorm = "$($match.Status)".Trim().ToUpper()
                $isMatch = ($statusNorm -in @("PASSED", "200", "WORKING", "TRUE", "OK", "MATCHED") -or $statusNorm -like "*PASSED*")
                $cellBg = if ($isMatch) { "white" } else { "LightSalmon" }
                
                $rawVal = if ($match.Value) { "$($match.Value)".Trim() } else { "$($match.Status)" }
                $dispVal = if ($rawVal.Length -gt 60) { [System.Net.WebUtility]::HtmlEncode($rawVal.Substring(0, 57) + "...") } else { [System.Net.WebUtility]::HtmlEncode($rawVal) }
                $titleEsc = [System.Net.WebUtility]::HtmlEncode($rawVal)

                "<TD align=center bgcolor='$cellBg' title='$titleEsc'>$dispVal</TD>"
            }
            else {
                "<TD align=center bgcolor='LightSalmon' title='Not Applicable / Not Reported'>-</TD>"
            }
        }
        "<TR align=center><TD><B>$($srv.ToUpper())</B></TD>$($rowCells -join '')</TR>"
    }
}

$html = @"
<HTML>
<HEAD>
<TITLE>APIHUB Validation Report - $timestamp</TITLE>
<style>
body {
    font-family: 'Microsoft Tai Le', 'Segoe UI', Arial, sans-serif;
    background-color: #ffffff;
    margin: 20px;
}
table {
    border-collapse: collapse;
    font-family: 'Microsoft Tai Le', 'Segoe UI', Arial, sans-serif;
    font-size: 12px;
    margin-bottom: 25px;
}
th, td {
    border: 1px solid #999;
    padding: 6px 10px;
    text-align: center;
    vertical-align: middle;
    white-space: nowrap;
}
</style>
</HEAD>
<BODY>
<font color="#4682B4" face="Microsoft Tai le">
<H2>$($EnvironmentName.ToUpper()) - $($Environmentpod.ToUpper()) - APIHUB Validation Report</H2>
<H3>PLEASE VERIFY BELOW TABLE VALUES AND COMPARE WITH EXPECTED VALUES</H3>
</font>
<div style="overflow-x: auto; margin-bottom: 25px;">
<Table border=1 cellpadding=0 cellspacing=0>
$t1Header
$t1MasterRow
</Table>
</div>

<font color="#4682B4" face="Microsoft Tai le">
<H4>APIHUB Website Validation Report - Server Count $($DistinctServers.Count)</H4>
</font>
<div style="overflow-x: auto; margin-bottom: 25px;">
<Table border=1 cellpadding=0 cellspacing=0>
$t2Header
$($t2Rows -join "`n")
</Table>
</div>
</BODY>
</HTML>
"@

# ======================================================================
# SAVE REPORT
# ======================================================================

$html |
    Out-File `
        -FilePath $htmlFile `
        -Encoding UTF8

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host "APIHUB validation completed." -ForegroundColor Green
Write-Host "HTML Report:" -ForegroundColor Green
Write-Host "$htmlFile" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Green

Invoke-Item $htmlFile