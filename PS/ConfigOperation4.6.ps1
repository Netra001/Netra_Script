######################################################################################################################
# Config Operation | DEVELOPED BY::Utsav Tyagi
# Version 4.3 | Updataion of NetworkManagementAPI in WCF and gmsa user Date: 22-July-2026 | Enhanced By Netra Chettri
#  Version 4.4 | Enhancement of Restart Process on Process Management | Date: 19-September-2026 | Enhanced By: Gowtham Javvadi
# Version 4.4.1 | Enhancement of Restart Process with PID Verification | Date: 21-September-2026 | Enhanced By: Gowtham Javvadi
# Version 4.5 | Enhancement of Multi-Threaded Execution for Config Operations | Date: 22-September-2026 | Enhanced By: Gowtham Javvadi
# Version 4.6 | Enhancement of Remove Module for Config Operations | Date: 23-September-2026 | Enhanced By: Gowtham Javvadi
#======================================================================================================================

Clear-Host

if (-not (Test-Path "D:\Backup")) {
    New-Item -ItemType Directory -Path "D:\Backup" -Force | Out-Null
}

try { Stop-Transcript -ErrorAction SilentlyContinue | Out-Null } catch { }

$ScriptStartTime = Get-Date
$ScriptStartTimeStr = $ScriptStartTime.ToString('yyyy-MM-dd HH:mm:ss')
$TranscriptPath = "D:\Backup\Config_Operation4.6_serverCount_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
Start-Transcript -Path $TranscriptPath -Append

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " CONFIG OPERATIONS SCRIPT LAUNCHED" -ForegroundColor Cyan
Write-Host " Start Time   : $ScriptStartTimeStr" -ForegroundColor Cyan
Write-Host " Host / User  : $env:COMPUTERNAME / $env:USERNAME" -ForegroundColor Cyan
Write-Host " Transcript   : $TranscriptPath" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

Get-ChildItem D:\ -Recurse | Unblock-File

$ThisServer = (Hostname).ToLower()
if($ThisServer -match 'e1')
{$Region = "us-east-1"
$ShortRegion = 'e1'
} elseif($ThisServer -match 'w2')
{$Region = "us-west-2"
$ShortRegion = 'w2'
}

$AWSVarialbes = (aws ec2 describe-instances --query "Reservations[*].Instances[*].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name,Environment:Tags[?Key=='environment']|[0].Value,Status:State.environment,Stack:Tags[?Key=='stack']|[0].Value,Status:State.stack,Attribution:Tags[?Key=='attribution']|[0].Value,Status:State.attribution}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='$ThisServer'" "Name=availability-zone,Values='*'" --region $Region | ConvertFrom-Json)

$EnvironmentName = $AWSVarialbes.Environment.ToLower()
$Environmentattributon = $AWSVarialbes.Attribution.ToLower()
$ProjectName = $Environmentattributon.ToUpper()

#$EnvironmentStack = ($AWSVarialbes.Stack.ToLower())[0]

$EnvironmentStack = $NULL

$AvailabilityZonesDefaultServerType = "tnp"
#$AZsComboBoxList = $NULL
#$AZsComboBoxList = ((aws ec2 describe-instances --query "Reservations[*].Instances[*].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='*$AvailabilityZonesDefaultServerType$ShortRegion$EnvironmentName$EnvironmentStack*'" "Name=availability-zone,Values='*'" --region $Region | ConvertFrom-Json).AvailabilityZone) | Sort-Object  | Get-Unique

# Multi-threading configuration
# Maximum number of target servers processed concurrently.
# Applies to Process, Task, IIS and File Management operations.
$MaxThreads = 15
if ($MaxThreads -lt 1) { $MaxThreads = 1 }

$CopyFileDirectory = "C:\CopyFiles"

if(Test-Path -Path $CopyFileDirectory){Remove-Item -Force -Path $CopyFileDirectory -Recurse}

if(Test-Path -Path $CopyFileDirectory){Write-Host "Unable to delete the folder, please remove manually and try again - " $CopyFileDirectory
Break Script}


#---------------------------------------------------------[Initialisations]--------------------------------------------------------
# Init PowerShell Gui
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

#$ExitTimeout = Start-Sleep -Seconds 10
#$ExitTimeout
#Read-Host "Wait"
#If ($ExitTimeout -eq "10"){break}




do{

$RunJob = $NULL



#---------------------------------------------------------[Form]--------------------------------------------------------

[System.Windows.Forms.Application]::EnableVisualStyles()

$ConfigOperationsForm                    = New-Object system.Windows.Forms.Form
$ConfigOperationsForm.ClientSize         = '500,500'
$ConfigOperationsForm.text               = "Config Operations By Utsav Tyagi"
$ConfigOperationsForm.BackColor          = "#ffffff"
$ConfigOperationsForm.TopMost            = $false
$ConfigOperationsForm.StartPosition      = 'CenterScreen'
#$Icon                                = New-Object system.drawing.icon ("C:\Users\utsav.tyagi\Downloads\Custom-Icon-Design-Mono-General-2-Document.ico")
#$ConfigOperationsForm.Icon               = $Icon

$Title                           = New-Object system.Windows.Forms.Label
$Title.text                      = "Config Operations"
$Title.AutoSize                  = $true
$Title.width                     = 25
$Title.height                    = 10
$Title.location                  = New-Object System.Drawing.Point(20,0)
$Title.Font                      = 'Microsoft Sans Serif,15'

$EnvironmentNameLabel            = New-Object system.Windows.Forms.Label
$EnvironmentNameLabel.text       = $EnvironmentName.ToUpper()
$EnvironmentNameLabel.AutoSize   = $true
$EnvironmentNameLabel.width      = 25
$EnvironmentNameLabel.height     = 10
$EnvironmentNameLabel.location   = New-Object System.Drawing.Point(320,0)
$EnvironmentNameLabel.Font       = 'Microsoft Sans Serif,15'


$ProjectLabel                     = New-Object System.Windows.Forms.Label
$ProjectLabel.text                = "$ProjectName"
$ProjectLabel.AutoSize            = $false
$ProjectLabel.width               = 100
$ProjectLabel.height              = 20
$ProjectLabel.location            = New-Object System.Drawing.Point(20,40)
$ProjectLabel.Font                = 'Microsoft Sans Serif,10'

$PODsComboBox                     = New-Object System.Windows.Forms.ComboBox
$PODsComboBox.text                = "Select POD"
$PODsComboBox.AutoSize            = $false
$PODsComboBox.width               = 150
$PODsComboBox.height              = 20
$PODsComboBox.location            = New-Object System.Drawing.Point(120,40)
$PODsComboBox.Font                = 'Microsoft Sans Serif,10'

$StacksComboBox                     = New-Object System.Windows.Forms.ComboBox
$StacksComboBox.text                = "Select Stack"
$StacksComboBox.AutoSize            = $false
$StacksComboBox.width               = 150
$StacksComboBox.height              = 20
$StacksComboBox.location            = New-Object System.Drawing.Point(320,40)
$StacksComboBox.Font                = 'Microsoft Sans Serif,10'

$OperationsComboBox                     = New-Object System.Windows.Forms.ComboBox
$OperationsComboBox.text                = "Select Operation"
$OperationsComboBox.AutoSize            = $false
$OperationsComboBox.width               = 450
$OperationsComboBox.height              = 20
$OperationsComboBox.location            = New-Object System.Drawing.Point(20,80)
$OperationsComboBox.Font                = 'Microsoft Sans Serif,10'


$JobsComboBox                     = New-Object System.Windows.Forms.ComboBox
$JobsComboBox.text                = "Select Job"
$JobsComboBox.AutoSize            = $false
$JobsComboBox.width               = 450
$JobsComboBox.height              = 20
$JobsComboBox.location            = New-Object System.Drawing.Point(20,120)
$JobsComboBox.Font                = 'Microsoft Sans Serif,10'

$ProcessTaskLabel                      = New-Object System.Windows.Forms.Label
$ProcessTaskLabel.text                = "Select Process/Task / Site"
$ProcessTaskLabel.AutoSize            = $false
$ProcessTaskLabel.width               = 150
$ProcessTaskLabel.height              = 40
$ProcessTaskLabel.location            = New-Object System.Drawing.Point(20,160)
$ProcessTaskLabel.Font                = 'Microsoft Sans Serif,10'


$ProcessTaskComboBox                     = New-Object System.Windows.Forms.CheckedListBox
$ProcessTaskComboBox.text                = "Select - Process Name / Task Name / Website"
$ProcessTaskComboBox.AutoSize            = $false
$ProcessTaskComboBox.width               = 300
$ProcessTaskComboBox.height              = 80
$ProcessTaskComboBox.location            = New-Object System.Drawing.Point(170,160)
$ProcessTaskComboBox.Font                = 'Microsoft Sans Serif,10'
$ProcessTaskComboBox.AllowDrop            = $True
$ProcessTaskComboBox.CheckOnClick           = $True
#$ProcessTaskComboBox.GetItemCheckState(0)           = $True
$ProcessTaskComboBox.HorizontalScrollbar          = $True
#$ProcessTaskComboBox.ScrollAlwaysVisible          = $True

$ProcessTaskAllLink               = New-Object System.Windows.Forms.LinkLabel
$ProcessTaskAllLink.Text          = "[All]"
$ProcessTaskAllLink.Location      = New-Object System.Drawing.Point(20, 205)
$ProcessTaskAllLink.AutoSize      = $true
$ProcessTaskAllLink.Font          = 'Microsoft Sans Serif,8.5'

$ProcessTaskNoneLink              = New-Object System.Windows.Forms.LinkLabel
$ProcessTaskNoneLink.Text         = "[Clear]"
$ProcessTaskNoneLink.Location     = New-Object System.Drawing.Point(60, 205)
$ProcessTaskNoneLink.AutoSize     = $true
$ProcessTaskNoneLink.Font         = 'Microsoft Sans Serif,8.5'


$AZsLabel                      = New-Object System.Windows.Forms.Label
$AZsLabel.text                = "Select AZs"
$AZsLabel.AutoSize            = $false
$AZsLabel.width               = 150
$AZsLabel.height              = 20
$AZsLabel.location            = New-Object System.Drawing.Point(20,260)
$AZsLabel.Font                = 'Microsoft Sans Serif,10'

$AZsAllLink                       = New-Object System.Windows.Forms.LinkLabel
$AZsAllLink.Text                  = "[All]"
$AZsAllLink.Location              = New-Object System.Drawing.Point(20, 285)
$AZsAllLink.AutoSize              = $true
$AZsAllLink.Font                  = 'Microsoft Sans Serif,8.5'

$AZsNoneLink                      = New-Object System.Windows.Forms.LinkLabel
$AZsNoneLink.Text                 = "[Clear]"
$AZsNoneLink.Location             = New-Object System.Drawing.Point(60, 285)
$AZsNoneLink.AutoSize             = $true
$AZsNoneLink.Font                 = 'Microsoft Sans Serif,8.5'



$AZsComboBox                     = New-Object System.Windows.Forms.CheckedListBox
$AZsComboBox.text                = "Select Availablity Zone"
$AZsComboBox.AutoSize            = $false
$AZsComboBox.width               = 300
$AZsComboBox.height              = 60
$AZsComboBox.location            = New-Object System.Drawing.Point(170,260)
$AZsComboBox.Font                = 'Microsoft Sans Serif,10'
$AZsComboBox.AllowDrop            = $True
$AZsComboBox.CheckOnClick           = $True


$ServerRangeLabel                      = New-Object System.Windows.Forms.Label
$ServerRangeLabel.text                = "Select Server Range"
$ServerRangeLabel.AutoSize            = $false
$ServerRangeLabel.width               = 200
$ServerRangeLabel.height              = 20
$ServerRangeLabel.location            = New-Object System.Drawing.Point(20,340)
$ServerRangeLabel.Font                = 'Microsoft Sans Serif,10'


$ServerRangeStartLabel                      = New-Object System.Windows.Forms.Label
$ServerRangeStartLabel.text                = "Start"
$ServerRangeStartLabel.AutoSize            = $false
$ServerRangeStartLabel.width               = 40
$ServerRangeStartLabel.height              = 20
$ServerRangeStartLabel.location            = New-Object System.Drawing.Point(260,340)
$ServerRangeStartLabel.Font                = 'Microsoft Sans Serif,10'


$ServerRangeStart                      = New-Object System.Windows.Forms.NumericUpDown
$ServerRangeStart.text                = "Select Server Range"
$ServerRangeStart.AutoSize            = $false
$ServerRangeStart.width               = 50
$ServerRangeStart.height              = 20
$ServerRangeStart.location            = New-Object System.Drawing.Point(300,340)
$ServerRangeStart.Font                = 'Microsoft Sans Serif,10'
$ServerRangeStart.Minimum              = 0
$ServerRangeStart.Maximum              = 999
#$ServerRangeStart.Enabled              = $false



$ServerRangeEndLabel                      = New-Object System.Windows.Forms.Label
$ServerRangeEndLabel.text                = "End"
$ServerRangeEndLabel.AutoSize            = $false
$ServerRangeEndLabel.width               = 40
$ServerRangeEndLabel.height              = 20
$ServerRangeEndLabel.location            = New-Object System.Drawing.Point(380,340)
$ServerRangeEndLabel.Font                = 'Microsoft Sans Serif,10'


$ServerRangeEnd                     = New-Object System.Windows.Forms.NumericUpDown
$ServerRangeEnd.text                = "Select Server Range"
$ServerRangeEnd.AutoSize            = $false
$ServerRangeEnd.width               = 50
$ServerRangeEnd.height              = 20
$ServerRangeEnd.location            = New-Object System.Drawing.Point(420,340)
$ServerRangeEnd.Font                = 'Microsoft Sans Serif,10'
$ServerRangeEnd.Minimum             = 0
$ServerRangeEnd.Maximum             = 999
#$ServerRangeEnd.Enabled              = $false


$ServerTypesLabel                      = New-Object System.Windows.Forms.Label
$ServerTypesLabel.text                = "Select Server Type"
$ServerTypesLabel.AutoSize            = $false
$ServerTypesLabel.width               = 150
$ServerTypesLabel.height              = 20
$ServerTypesLabel.location            = New-Object System.Drawing.Point(20,380)
$ServerTypesLabel.Font                = 'Microsoft Sans Serif,10'


$ServerTypesComboBox                     = New-Object System.Windows.Forms.CheckedListBox
$ServerTypesComboBox.text                = "Select Server Type"
$ServerTypesComboBox.AutoSize            = $false
$ServerTypesComboBox.width               = 300
$ServerTypesComboBox.height              = 60
$ServerTypesComboBox.location            = New-Object System.Drawing.Point(170,380)
$ServerTypesComboBox.Font                = 'Microsoft Sans Serif,10'
$ServerTypesComboBox.AllowDrop            = $True
$ServerTypesComboBox.CheckOnClick           = $True

$ServerTypesAppLink               = New-Object System.Windows.Forms.LinkLabel
$ServerTypesAppLink.Text          = "[App]"
$ServerTypesAppLink.Location      = New-Object System.Drawing.Point(20, 405)
$ServerTypesAppLink.AutoSize      = $true
$ServerTypesAppLink.Font          = 'Microsoft Sans Serif,8.5'

$ServerTypesAllLink               = New-Object System.Windows.Forms.LinkLabel
$ServerTypesAllLink.Text          = "[All]"
$ServerTypesAllLink.Location      = New-Object System.Drawing.Point(58, 405)
$ServerTypesAllLink.AutoSize      = $true
$ServerTypesAllLink.Font          = 'Microsoft Sans Serif,8.5'

$ServerTypesNoneLink              = New-Object System.Windows.Forms.LinkLabel
$ServerTypesNoneLink.Text         = "[Clear]"
$ServerTypesNoneLink.Location     = New-Object System.Drawing.Point(92, 405)
$ServerTypesNoneLink.AutoSize     = $true
$ServerTypesNoneLink.Font         = 'Microsoft Sans Serif,8.5'


if($Environmentattributon -eq "cookie"){
$PODsList = @("COOKIE-POD2", "COOKIE-POD4")}
else{$PODsList = @("POD3-JAZZ")}

$StackList = @("Blue", "Green", "None")

$OperationsList = @("Process Management", "Task Management", "IIS Management", "File Management", "Remove Management")

$ProcessesList = @("DbbAppServer*","Rundbb*","DbbAppServer_CoreAuth*", "DbbAppServer_CoreIssue*", "DbbAppServer_Services*", "Rundbb_AccountParametersUpdates*", "Rundbb_AccountReinstate*", "Rundbb_ACHBHubCreatePIIRequest*", "Rundbb_ACHBHubSendPIIRequest*", "Rundbb_ACHCreatePIIRequest*", "Rundbb_ACHSendPIIRequest*", "Rundbb_AlertNotification*", "Rundbb_BatchNotification", "Rundbb_BatchNotification2", "Rundbb_CBRBHubCreatePIIRequest*", "Rundbb_CBRBHubSendPIIRequest*", "Rundbb_CBRCreatePIIRequest*", "Rundbb_CBRSendPIIRequest*", "Rundbb_CoreAuthAging*", "Rundbb_CoreAuthManualAdminMessage*", "Rundbb_CoreAuthRetryAlert*", "Rundbb_CoreIssueRetryAlert*", "Rundbb_DBPD*", "Rundbb_ETNP*", "Rundbb_MCSink*", "Rundbb_MCSource*", "Rundbb_MergeAccounts*", "Rundbb_MSMQ*", "Rundbb_RetailAuthJobs*", "Rundbb_RewardAutoRedeem*", "Rundbb_Rewardnotification*", "Rundbb_TNP*", "Rundbb_UpdateCall*","Rundbb_APJob*","Rundbb_PendingTxn*","Rundbb_RewardPromoDetails*","Rundbb_APIQueue*","Rundbb_CBRManualDF*","Rundbb_BulkCardFileValidator*","Rundbb_IPMSettlement*","Rundbb_BulkSOLDAPICall*","keyedhashpopulator*","Rundbb_BillPayPayment*","Rundbb_LockBox*","Rundbb_ThirdPartyAlerts*","Rundbb_ThirdPartyAlertsCBES*","Rundbb_AccountCreation*","Rundbb_BroadcastMsgAcrossPOD*")

$TasksList = @("Task_*","Task_DbbAppServer_CoreAuth*", "Task_DbbAppServer_CoreIssue*", "Task_DbbAppServer_Services*", "Task_AccountParametersUpdates*", "Task_AccountReinstate*", "Task_ACHBHubCreatePIIRequest*", "Task_ACHBHubSendPIIRequest*", "Task_ACHCreatePIIRequest*", "Task_ACHSendPIIRequest*", "Task_AlertNotification*", "Task_BatchNotification", "Task_BatchNotification2", "Task_CBRBHubCreatePIIRequest*", "Task_CBRBHubSendPIIRequest*", "Task_CBRCreatePIIRequest*", "Task_CBRSendPIIRequest*", "Task_CoreAuthAging*", "Task_CoreAuthManualAdminMessage*", "Task_CoreAuthRetryAlert*", "Task_CoreIssueRetryAlert*", "Task_DBPD*", "Task_ETNP*", "Task_MCSink*", "Task_MCSource*", "Task_MergeAccounts*", "Task_MSMQ*", "Task_RetailAuthJobs*", "Task_RewardAutoRedeem*", "Task_Rewardnotification*", "Task_TNP*", "Task_UpdateCall*", "Task_RewardPromoDetails*", "Task_PendingTxn*", "Task_APJob*" , "Task_RewardPromoDetails*", "Task_APIQueue*" , "Task_CBRManualDF*" , "Task_BulkCardFileValidator*" ,"Task_IPMSettlement*" ,"Task_BulkSOLDAPICall*" ,"Task_keyedhashpopulator*" ,"Task_BillPayPayment*" ,"Task_LockBox*","Task_ThirdPartyAlerts*","Task_ThirdPartyAlertsCBES*" ,"Task_AccountCreation*" ,"Task_BroadcastMsgAcrossPOD*", "Amazon Ec2 Launch - Userdata Execution")

$WebSiteList = @("CoreIssue", "Services", "CoreCredit", "WCFServer", "WCF", "CoreCardServices", "NetworkManagementAPI")

$CopyList = @("APP_SETUP", "WCF_SETUP", "WEB_SETUP", "EWEB_SETUP", "KMS_SETUP", "RPD_SETUP")

#$AZsComboBoxList = @("us-east-1a", "us-east-1b","us-east-1c")

$ServerTypesComboBoxList = @("svc", "iss", "aut", "tnp", "awf", "src", "snk", "bat", "wcf", "web", "ew", "kms", "rpd")

#Clear-Variable CopyFileDirectory

$Script:CopySourcePath = $NULL
$Script:CopySourcePathArchive = $NULL

foreach($POD in $PODsList){[void]$PODsComboBox.Items.Add($POD)}

foreach($Stacks in $StackList){[void]$StacksComboBox.Items.Add($Stacks)}

foreach($Operations in $OperationsList){[void]$OperationsComboBox.Items.Add($Operations)}

#foreach($AZs in $AZsComboBoxList){[void]$AZsComboBox.Items.Add($AZs)}

foreach($ServerTypes in $ServerTypesComboBoxList){[void]$ServerTypesComboBox.Items.Add($ServerTypes)}

function Update-SubmitButtonState {
    $canSubmit = ($PODsComboBox.SelectedIndex -ne -1) -and 
                 ($StacksComboBox.SelectedIndex -ne -1) -and 
                 ($JobsComboBox.SelectedIndex -ne -1) -and 
                 ($ProcessTaskComboBox.CheckedItems.Count -gt 0 -or $ProcessTaskComboBox.SelectedIndex -ne -1) -and 
                 ($AZsComboBox.CheckedItems.Count -gt 0 -or $AZsComboBox.SelectedIndex -ne -1) -and 
                 ($ServerTypesComboBox.CheckedItems.Count -gt 0 -or $ServerTypesComboBox.SelectedIndex -ne -1) -and 
                 ([double]$ServerRangeEnd.Value -gt 0)
    $SubmitButton.Enabled = $canSubmit
}

$ProcessTaskAllLink.Add_LinkClicked{
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){
        $ProcessTaskComboBox.SetItemChecked($i, $true)
    }
    Update-SubmitButtonState
}
$ProcessTaskNoneLink.Add_LinkClicked{
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){
        $ProcessTaskComboBox.SetItemChecked($i, $false)
    }
    Update-SubmitButtonState
}

$AZsAllLink.Add_LinkClicked{
    for($i = 0; $i -lt $AZsComboBox.Items.Count; $i++){
        $AZsComboBox.SetItemChecked($i, $true)
    }
    Update-SubmitButtonState
}
$AZsNoneLink.Add_LinkClicked{
    for($i = 0; $i -lt $AZsComboBox.Items.Count; $i++){
        $AZsComboBox.SetItemChecked($i, $false)
    }
    Update-SubmitButtonState
}

$ServerTypesAppLink.Add_LinkClicked{
    $AppServerTypes = @("svc", "iss", "aut", "tnp", "awf", "src", "snk", "bat")
    for($i = 0; $i -lt $ServerTypesComboBox.Items.Count; $i++){
        $item = $ServerTypesComboBox.Items[$i].ToString()
        if ($AppServerTypes -contains $item) {
            $ServerTypesComboBox.SetItemChecked($i, $true)
        } else {
            $ServerTypesComboBox.SetItemChecked($i, $false)
        }
    }
    Update-SubmitButtonState
}

$ServerTypesAllLink.Add_LinkClicked{
    for($i = 0; $i -lt $ServerTypesComboBox.Items.Count; $i++){
        $ServerTypesComboBox.SetItemChecked($i, $true)
    }
    Update-SubmitButtonState
}
$ServerTypesNoneLink.Add_LinkClicked{
    for($i = 0; $i -lt $ServerTypesComboBox.Items.Count; $i++){
        $ServerTypesComboBox.SetItemChecked($i, $false)
    }
    Update-SubmitButtonState
}

$PODsComboBox.Add_SelectedIndexChanged{
    Update-SubmitButtonState
}

$StacksComboBox.Add_SelectedIndexChanged{
    Update-SubmitButtonState
$AZsComboBox.Items.Clear()
$AZsComboBoxList = $NULL
#$StacksComboBox.SelectedItem.ToString().ToLower()[0]
If($StacksComboBox.SelectedItem.ToString() -eq "Blue"){$script:EnvironmentStack = "b"}
elseif($StacksComboBox.SelectedItem.ToString() -eq "Green"){$script:EnvironmentStack = "g"}
else{$script:EnvironmentStack = $NULL}
$AZsComboBoxList = ((aws ec2 describe-instances --query "Reservations[*].Instances[*].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='*$AvailabilityZonesDefaultServerType$ShortRegion$EnvironmentName$script:EnvironmentStack*'" "Name=availability-zone,Values='*'" --region $Region | ConvertFrom-Json).AvailabilityZone) | Sort-Object | Get-Unique
foreach($AZs in $AZsComboBoxList){[void]$AZsComboBox.Items.Add($AZs)}

}


$OperationsComboBox.Add_SelectedIndexChanged{
$JobsComboBox.Items.Clear()
$ProcessTaskComboBox.Items.Clear()
#$AZsComboBox.Items.Clear()
#$ServerTypesComboBox.Items.Clear()
#[System.Windows.Forms.MessageBox]::Show($OperationsComboBox.SelectedItem.ToString() ) 

If($OperationsComboBox.SelectedItem.ToString() -eq "Process Management"){
$JobsList = @("Stop Processes", "Start Processes", "Restart Processes")
foreach($Jobs in $JobsList){[void]$JobsComboBox.Items.Add($Jobs)}
#foreach($ProcessesTasks in $ProcessesList){$ProcessTaskComboBox.Items.Add($ProcessesTasks)}
#foreach($ServerTypes in $ServerTypesComboBoxList){$ServerTypesComboBox.Items.Add($ServerTypes)}
#foreach($AZs in $AZsComboBoxList){$AZsComboBox.Items.Add($AZs)}
}

elseif($OperationsComboBox.SelectedItem.ToString() -eq "Task Management"){
$JobsList = @("Disable Tasks", "Enable Tasks")
foreach($Jobs in $JobsList){[void]$JobsComboBox.Items.Add($Jobs)}
#foreach($ProcessesTasks in $TasksList){$ProcessTaskComboBox.Items.Add($ProcessesTasks)}
#foreach($ServerTypes in $ServerTypesComboBoxList){$ServerTypesComboBox.Items.Add($ServerTypes)}
#foreach($AZs in $AZsComboBoxList){$AZsComboBox.Items.Add($AZs)}
}

elseif($OperationsComboBox.SelectedItem.ToString() -eq "IIS Management"){
$JobsList = @("Stop IIS", "Start IIS", "Reset IIS", "Stop and Disable W3SVC", "Enable and Start W3SVC", "Stop ScaleService", "Start ScaleService", "Recycle AppPool", "Set Connect As - gmsa-app-svc$", "Set Connect As - gmsa-app-upg$", "Set Connect As - gmsa-web-svc$", "Set AppPool User - gmsa-app-svc$", "Set AppPool User - gmsa-app-upg$", "Set AppPool User - gmsa-web-svc$", "Set X-Request-ID", "Disable IIS Logging", "Enable IIS Logging", "Set Worker Process 1", "Set Worker Process 4", "Set Worker Process 64", "Enable32bitApplication True", "Enable32bitApplication False", "IdleTimeoutAction Terminate", "IdleTimeoutAction Suspend")
foreach($Jobs in $JobsList){[void]$JobsComboBox.Items.Add($Jobs)}
#foreach($ProcessesTasks in $TasksList){$ProcessTaskComboBox.Items.Add($ProcessesTasks)}
#foreach($ServerTypes in $ServerTypesComboBoxList){$ServerTypesComboBox.Items.Add($ServerTypes)}
#foreach($AZs in $AZsComboBoxList){$AZsComboBox.Items.Add($AZs)}
}
elseif($OperationsComboBox.SelectedItem.ToString() -eq "File Management"){
$JobsList = @("Copy APP_SETUP", "Copy WCF_SETUP", "Copy WEB_SETUP", "Copy EWEB_SETUP", "Copy KMS_SETUP", "Copy RPD_SETUP")
foreach($Jobs in $JobsList){[void]$JobsComboBox.Items.Add($Jobs)}
#foreach($ProcessesTasks in $TasksList){$ProcessTaskComboBox.Items.Add($ProcessesTasks)}
#foreach($ServerTypes in $ServerTypesComboBoxList){$ServerTypesComboBox.Items.Add($ServerTypes)}
#foreach($AZs in $AZsComboBoxList){$AZsComboBox.Items.Add($AZs)}
}
elseif($OperationsComboBox.SelectedItem.ToString() -eq "Remove Management"){
$JobsList = @("Remove APP_SETUP", "Remove WCF_SETUP", "Remove WEB_SETUP", "Remove EWEB_SETUP", "Remove KMS_SETUP", "Remove RPD_SETUP", "Remove Unused DLLs", "Remove CC-Runtime & Shmem", "Clean Temp Files", "Remove Custom Path")
foreach($Jobs in $JobsList){[void]$JobsComboBox.Items.Add($Jobs)}
}


else{
$JobsComboBox.Items.Clear()
$JobsComboBox.text = "Select Job"


$ProcessTaskComboBox.Items.Clear()
$ProcessTaskComboBox.text = "Select - Process Name / Task Name"

#$AZsComboBox.Items.Clear()
#$AZsComboBox.text = "Select Availablity Zone"

#$ServerTypesComboBox.Items.Clear()
#$ServerTypesComboBox.text = "Select Server Type"
}

$JobsComboBox.text = "Select Job"
$ProcessTaskComboBox.text = "Select - Process Name / Task Name"
#$AZsComboBox.text                = "Select Availablity Zone"
#$ServerTypesComboBox.text = "Select Server Type"



$ServerRangeStart.Value                =0
$ServerRangeStart.Enabled              = $true
$ServerRangeEnd.Enabled              = $true
$ServerRangeEnd.Value              = 0
$SubmitButton.Enabled               = $false
}


$JobsComboBox.Add_SelectedIndexChanged{

$ProcessTaskComboBox.Items.Clear()
if($JobsComboBox.SelectedItem.ToString() -eq "Stop Processes"){
foreach($ProcessesTasks in $ProcessesList){[void]$ProcessTaskComboBox.Items.Add($ProcessesTasks)}}

elseif($JobsComboBox.SelectedItem.ToString() -eq "Start Processes"){
foreach($ProcessesTasks in $TasksList){[void]$ProcessTaskComboBox.Items.Add($ProcessesTasks)}
}
elseif($JobsComboBox.SelectedItem.ToString() -eq "Restart Processes"){
foreach($ProcessesTasks in $ProcessesList){[void]$ProcessTaskComboBox.Items.Add($ProcessesTasks)}
}
elseif(($JobsComboBox.SelectedItem.ToString() -eq "Disable Tasks") -or ($JobsComboBox.SelectedItem.ToString() -eq "Enable Tasks")){
foreach($ProcessesTasks in $TasksList){[void]$ProcessTaskComboBox.Items.Add($ProcessesTasks)}}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Stop IIS") -or ($JobsComboBox.SelectedItem.ToString() -eq "Start IIS") -or ($JobsComboBox.SelectedItem.ToString() -eq "Reset IIS") -or ($JobsComboBox.SelectedItem.ToString() -eq "Stop and Disable W3SVC") -or ($JobsComboBox.SelectedItem.ToString() -eq "Enable and Start W3SVC")){
[void]$ProcessTaskComboBox.Items.Add("IIS")}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Stop ScaleService") -or ($JobsComboBox.SelectedItem.ToString() -eq "Start ScaleService")){
[void]$ProcessTaskComboBox.Items.Add("ScaleService")}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Recycle AppPool")  -or ($JobsComboBox.SelectedItem.ToString() -eq "Set Connect As - gmsa-app-svc$") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set Connect As - gmsa-app-upg$") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set Connect As - gmsa-web-svc$") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set AppPool User - gmsa-app-svc$") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set AppPool User - gmsa-app-upg$") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set AppPool User - gmsa-web-svc$") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set X-Request-ID") -or ($JobsComboBox.SelectedItem.ToString() -eq "Disable IIS Logging") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set Worker Process 1") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set Worker Process 4") -or ($JobsComboBox.SelectedItem.ToString() -eq "Set Worker Process 64")-or ($JobsComboBox.SelectedItem.ToString() -eq "Enable32bitApplication True")-or ($JobsComboBox.SelectedItem.ToString() -eq "Enable32bitApplication False")){
foreach($ProcessesTasks in $WebSiteList){[void]$ProcessTaskComboBox.Items.Add($ProcessesTasks)}}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Copy APP_SETUP")){

$Script:CopySourcePath = join-path -path $CopyFileDirectory -childpath  $JobsComboBox.SelectedItem.ToString().Split(" ")[1]
$Script:CopySourcePathArchive = $Script:CopySourcePath + "_Archive"

#$Script:CopySourcePath = "$CopyFileDirectory\APP_SETUP"
#$Script:CopySourcePathArchive =  "$CopyFileDirectory\APP_SETUP_Archive"

if((Test-Path -Path $Script:CopySourcePath) -or (Test-Path -Path $Script:CopySourcePathArchive)){
$BothDirectoryPaths = "$Script:CopySourcePath\   OR   $Script:CopySourcePathArchive\"
$DeleteSourcePath = [System.Windows.MessageBox]::Show($BothDirectoryPaths,'Folders already exist, Do you want to delete it and recreate blank folders ?','YesNo','Question')
}

If($DeleteSourcePath  -eq "Yes"){
if(Test-Path -Path $Script:CopySourcePath){Remove-Item -Force -Path $Script:CopySourcePath -Recurse}
if(Test-Path -Path $Script:CopySourcePathArchive){Remove-Item -Force -Path $Script:CopySourcePathArchive -Recurse}

if(Test-Path -Path $Script:CopySourcePath){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePath
Break Script}
if(Test-Path -Path $Script:CopySourcePathArchive){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePathArchive
Break Script}
}

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\DBBSetup\DSLs\CI\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\DBBSetup\DSLs\CoreAuth\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\DBBSetup\DSLs\Modularization\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\DBBSetup\BatchScripts\CoreAuth\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\DBBSetup\BatchScripts\CoreIssue\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\DBBSetup\ScaleFiles\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\CC_runtime\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\CC_Python\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\TraceFiles\CoreAuth\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP\TraceFiles\CoreIssue\" | Out-Null

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\APP_SETUP_Archive\" | Out-Null

[System.Windows.MessageBox]::Show($Script:CopySourcePath,'Copy required files to below path, Press OK to open the folder','OK','Question')
Invoke-Item $Script:CopySourcePath
[void]$ProcessTaskComboBox.Items.Add("Confirm Files Copied to Path ? - $Script:CopySourcePath")

}



elseif(($JobsComboBox.SelectedItem.ToString() -eq "Copy WCF_SETUP")){

$Script:CopySourcePath = join-path -path $CopyFileDirectory -childpath  $JobsComboBox.SelectedItem.ToString().Split(" ")[1]
$Script:CopySourcePathArchive = $Script:CopySourcePath + "_Archive"

#$Script:CopySourcePath = "$CopyFileDirectory\APP_SETUP"
#$Script:CopySourcePathArchive =  "$CopyFileDirectory\APP_SETUP_Archive"

if((Test-Path -Path $Script:CopySourcePath) -or (Test-Path -Path $Script:CopySourcePathArchive)){
$BothDirectoryPaths = "$Script:CopySourcePath\   OR   $Script:CopySourcePathArchive\"
$DeleteSourcePath = [System.Windows.MessageBox]::Show($BothDirectoryPaths,'Folders already exist, Do you want to delete it and recreate blank folders ?','YesNo','Question')
}

If($DeleteSourcePath  -eq "Yes"){
if(Test-Path -Path $Script:CopySourcePath){Remove-Item -Force -Path $Script:CopySourcePath -Recurse}
if(Test-Path -Path $Script:CopySourcePathArchive){Remove-Item -Force -Path $Script:CopySourcePathArchive -Recurse}

if(Test-Path -Path $Script:CopySourcePath){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePath
Break Script}
if(Test-Path -Path $Script:CopySourcePathArchive){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePathArchive
Break Script}
}


New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WCF_SETUP\WebServer\CoreCardServices\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WCF_SETUP\WebServer\WCF\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WCF_SETUP\WebServer\NetworkManagementAPI\" | Out-Null

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WCF_SETUP_Archive\" | Out-Null

[System.Windows.MessageBox]::Show($Script:CopySourcePath,'Copy required files to below path, Press OK to open the folder','OK','Question')
Invoke-Item $Script:CopySourcePath
[void]$ProcessTaskComboBox.Items.Add("Confirm Files Copied to Path ? - $Script:CopySourcePath")
}



elseif(($JobsComboBox.SelectedItem.ToString() -eq "Copy WEB_SETUP")){

$Script:CopySourcePath = join-path -path $CopyFileDirectory -childpath  $JobsComboBox.SelectedItem.ToString().Split(" ")[1]
$Script:CopySourcePathArchive = $Script:CopySourcePath + "_Archive"

#$Script:CopySourcePath = "$CopyFileDirectory\APP_SETUP"
#$Script:CopySourcePathArchive =  "$CopyFileDirectory\APP_SETUP_Archive"

if((Test-Path -Path $Script:CopySourcePath) -or (Test-Path -Path $Script:CopySourcePathArchive)){
$BothDirectoryPaths = "$Script:CopySourcePath\   OR   $Script:CopySourcePathArchive\"
$DeleteSourcePath = [System.Windows.MessageBox]::Show($BothDirectoryPaths,'Folders already exist, Do you want to delete it and recreate blank folders ?','YesNo','Question')
}

If($DeleteSourcePath  -eq "Yes"){
if(Test-Path -Path $Script:CopySourcePath){Remove-Item -Force -Path $Script:CopySourcePath -Recurse}
if(Test-Path -Path $Script:CopySourcePathArchive){Remove-Item -Force -Path $Script:CopySourcePathArchive -Recurse}

if(Test-Path -Path $Script:CopySourcePath){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePath
Break Script}
if(Test-Path -Path $Script:CopySourcePathArchive){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePathArchive
Break Script}
}


New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WEB_SETUP\WebServer\DBBScale\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WEB_SETUP\WebServer\ScaleService\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WEB_SETUP\WebServer\DBBWEB\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WEB_SETUP\WebServer\Services\" | Out-Null

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\WEB_SETUP_Archive\" | Out-Null

[System.Windows.MessageBox]::Show($Script:CopySourcePath,'Copy required files to below path, Press OK to open the folder','OK','Question')
Invoke-Item $Script:CopySourcePath
[void]$ProcessTaskComboBox.Items.Add("Confirm Files Copied to Path ? - $Script:CopySourcePath")
}



elseif(($JobsComboBox.SelectedItem.ToString() -eq "Copy EWEB_SETUP")){

$Script:CopySourcePath = join-path -path $CopyFileDirectory -childpath  $JobsComboBox.SelectedItem.ToString().Split(" ")[1]
$Script:CopySourcePathArchive = $Script:CopySourcePath + "_Archive"

#$Script:CopySourcePath = "$CopyFileDirectory\APP_SETUP"
#$Script:CopySourcePathArchive =  "$CopyFileDirectory\APP_SETUP_Archive"

if((Test-Path -Path $Script:CopySourcePath) -or (Test-Path -Path $Script:CopySourcePathArchive)){
$BothDirectoryPaths = "$Script:CopySourcePath\   OR   $Script:CopySourcePathArchive\"
$DeleteSourcePath = [System.Windows.MessageBox]::Show($BothDirectoryPaths,'Folders already exist, Do you want to delete it and recreate blank folders ?','YesNo','Question')
}

If($DeleteSourcePath  -eq "Yes"){
if(Test-Path -Path $Script:CopySourcePath){Remove-Item -Force -Path $Script:CopySourcePath -Recurse}
if(Test-Path -Path $Script:CopySourcePathArchive){Remove-Item -Force -Path $Script:CopySourcePathArchive -Recurse}

if(Test-Path -Path $Script:CopySourcePath){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePath
Break Script}
if(Test-Path -Path $Script:CopySourcePathArchive){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePathArchive
Break Script}
}


New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\EWEB_SETUP\WebServer\CoreCredit\" | Out-Null

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\EWEB_SETUP_Archive\" | Out-Null

[System.Windows.MessageBox]::Show($Script:CopySourcePath,'Copy required files to below path, Press OK to open the folder','OK','Question')
Invoke-Item $Script:CopySourcePath
[void]$ProcessTaskComboBox.Items.Add("Confirm Files Copied to Path ? - $Script:CopySourcePath")
}



elseif(($JobsComboBox.SelectedItem.ToString() -eq "Copy KMS_SETUP")){

$Script:CopySourcePath = join-path -path $CopyFileDirectory -childpath  $JobsComboBox.SelectedItem.ToString().Split(" ")[1]
$Script:CopySourcePathArchive = $Script:CopySourcePath + "_Archive"

#$Script:CopySourcePath = "$CopyFileDirectory\APP_SETUP"
#$Script:CopySourcePathArchive =  "$CopyFileDirectory\APP_SETUP_Archive"

if((Test-Path -Path $Script:CopySourcePath) -or (Test-Path -Path $Script:CopySourcePathArchive)){
$BothDirectoryPaths = "$Script:CopySourcePath\   OR   $Script:CopySourcePathArchive\"
$DeleteSourcePath = [System.Windows.MessageBox]::Show($BothDirectoryPaths,'Folders already exist, Do you want to delete it and recreate blank folders ?','YesNo','Question')
}

If($DeleteSourcePath  -eq "Yes"){
if(Test-Path -Path $Script:CopySourcePath){Remove-Item -Force -Path $Script:CopySourcePath -Recurse}
if(Test-Path -Path $Script:CopySourcePathArchive){Remove-Item -Force -Path $Script:CopySourcePathArchive -Recurse}

if(Test-Path -Path $Script:CopySourcePath){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePath
Break Script}
if(Test-Path -Path $Script:CopySourcePathArchive){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePathArchive
Break Script}
}


New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\KMS_SETUP\KMS\KMM\" | Out-Null

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\KMS_SETUP_Archive\" | Out-Null

[System.Windows.MessageBox]::Show($Script:CopySourcePath,'Copy required files to below path, Press OK to open the folder','OK','Question')
Invoke-Item $Script:CopySourcePath
[void]$ProcessTaskComboBox.Items.Add("Confirm Files Copied to Path ? - $Script:CopySourcePath")
}


elseif(($JobsComboBox.SelectedItem.ToString() -eq "Copy RPD_SETUP")){

$Script:CopySourcePath = join-path -path $CopyFileDirectory -childpath  $JobsComboBox.SelectedItem.ToString().Split(" ")[1]
$Script:CopySourcePathArchive = $Script:CopySourcePath + "_Archive"

#$Script:CopySourcePath = "$CopyFileDirectory\APP_SETUP"
#$Script:CopySourcePathArchive =  "$CopyFileDirectory\APP_SETUP_Archive"

if((Test-Path -Path $Script:CopySourcePath) -or (Test-Path -Path $Script:CopySourcePathArchive)){
$BothDirectoryPaths = "$Script:CopySourcePath\   OR   $Script:CopySourcePathArchive\"
$DeleteSourcePath = [System.Windows.MessageBox]::Show($BothDirectoryPaths,'Folders already exist, Do you want to delete it and recreate blank folders ?','YesNo','Question')
}

If($DeleteSourcePath  -eq "Yes"){
if(Test-Path -Path $Script:CopySourcePath){Remove-Item -Force -Path $Script:CopySourcePath -Recurse}
if(Test-Path -Path $Script:CopySourcePathArchive){Remove-Item -Force -Path $Script:CopySourcePathArchive -Recurse}

if(Test-Path -Path $Script:CopySourcePath){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePath
Break Script}
if(Test-Path -Path $Script:CopySourcePathArchive){Write-Host "Folder Already exist please delete and try again - " $Script:CopySourcePathArchive
Break Script}
}

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\RPD_SETUP\ReportDelivery\ReportDelivery\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\RPD_SETUP\ReportDelivery\DataFeed\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\RPD_SETUP\ReportDelivery\DataReports\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\RPD_SETUP\CC_Python\" | Out-Null
New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\RPD_SETUP\PlatformCode\" | Out-Null

New-Item -ItemType Directory -Force -Path "$CopyFileDirectory\RPD_SETUP_Archive\" | Out-Null

[System.Windows.MessageBox]::Show($Script:CopySourcePath,'Copy required files to below path, Press OK to open the folder','OK','Question')
Invoke-Item $Script:CopySourcePath
[void]$ProcessTaskComboBox.Items.Add("Confirm Files Copied to Path ? - $Script:CopySourcePath")
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove APP_SETUP")){
    $AppSetupPaths = @(
        "D:\DBBSetup\DSLs\CI\",
        "D:\DBBSetup\DSLs\CoreAuth\",
        "D:\DBBSetup\DSLs\Modularization\",
        "D:\DBBSetup\BatchScripts\CoreAuth\",
        "D:\DBBSetup\BatchScripts\CoreIssue\",
        "D:\DBBSetup\ScaleFiles\",
        "D:\CC_runtime\",
        "D:\CC_Python\",
        "D:\TraceFiles\CoreAuth\",
        "D:\TraceFiles\CoreIssue\"
    )
    foreach($Path in $AppSetupPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove WCF_SETUP")){
    $WcfSetupPaths = @(
        "D:\WebServer\CoreCardServices\",
        "D:\WebServer\WCF\",
        "D:\WebServer\NetworkManagementAPI\"
    )
    foreach($Path in $WcfSetupPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove WEB_SETUP")){
    $WebSetupPaths = @(
        "D:\WebServer\DBBScale\",
        "D:\WebServer\ScaleService\",
        "D:\WebServer\DBBWEB\",
        "D:\WebServer\Services\"
    )
    foreach($Path in $WebSetupPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove EWEB_SETUP")){
    $EwebSetupPaths = @(
        "D:\WebServer\CoreCredit\"
    )
    foreach($Path in $EwebSetupPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove KMS_SETUP")){
    $KmsSetupPaths = @(
        "D:\KMS\KMM\"
    )
    foreach($Path in $KmsSetupPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove RPD_SETUP")){
    $RpdSetupPaths = @(
        "D:\ReportDelivery\ReportDelivery\",
        "D:\ReportDelivery\DataFeed\",
        "D:\ReportDelivery\DataReports\",
        "D:\ReportDelivery\CC_Python\",
        "D:\ReportDelivery\PlatformCode\"
    )
    foreach($Path in $RpdSetupPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove Unused DLLs")){
    $UnusedDLLOptions = @(
        "Unused DLLs - CoreCredit",
        "Unused DLLs - WCF",
        "Unused DLLs - CoreCardServices"
    )
    foreach($Opt in $UnusedDLLOptions){ [void]$ProcessTaskComboBox.Items.Add($Opt) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove CC-Runtime & Shmem")){
    $RuntimePaths = @(
        "D:\CC_runtime\*",
        "C:\corecard_services\shmem.bin"
    )
    foreach($Path in $RuntimePaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Clean Temp Files")){
    $TempPaths = @(
        "C:\TEMP\*.zip",
        "C:\CopyFiles\"
    )
    foreach($Path in $TempPaths){ [void]$ProcessTaskComboBox.Items.Add($Path) }
    for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){ $ProcessTaskComboBox.SetItemChecked($i, $true) }
    if($ProcessTaskComboBox.Items.Count -gt 0){ $ProcessTaskComboBox.SelectedIndex = 0 }
}

elseif(($JobsComboBox.SelectedItem.ToString() -eq "Remove Custom Path")){
    $CustomPathForm = New-Object System.Windows.Forms.Form
    $CustomPathForm.Text = "Enter Paths to Remove"
    $CustomPathForm.Size = New-Object System.Drawing.Size(560, 360)
    $CustomPathForm.StartPosition = "CenterScreen"
    $CustomPathForm.FormBorderStyle = "FixedDialog"
    $CustomPathForm.MaximizeBox = $false
    $CustomPathForm.MinimizeBox = $false
    $CustomPathForm.TopMost = $true

    $PromptLabel = New-Object System.Windows.Forms.Label
    $PromptLabel.Text = "Enter or paste file / folder paths to remove on target servers:`n(Enter one path per line, or separate multiple paths with commas/semicolons)"
    $PromptLabel.Location = New-Object System.Drawing.Point(15, 15)
    $PromptLabel.Size = New-Object System.Drawing.Size(520, 35)
    $PromptLabel.Font = New-Object System.Drawing.Font("Microsoft Sans Serif", 9)
    $CustomPathForm.Controls.Add($PromptLabel)

    $PathsTextBox = New-Object System.Windows.Forms.TextBox
    $PathsTextBox.Multiline = $true
    $PathsTextBox.ScrollBars = "Both"
    $PathsTextBox.WordWrap = $false
    $PathsTextBox.Location = New-Object System.Drawing.Point(15, 55)
    $PathsTextBox.Size = New-Object System.Drawing.Size(515, 210)
    $PathsTextBox.Font = New-Object System.Drawing.Font("Consolas", 9.5)
    $CustomPathForm.Controls.Add($PathsTextBox)

    $BtnOK = New-Object System.Windows.Forms.Button
    $BtnOK.Text = "Add Paths"
    $BtnOK.Location = New-Object System.Drawing.Point(335, 275)
    $BtnOK.Size = New-Object System.Drawing.Size(95, 30)
    $BtnOK.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $CustomPathForm.Controls.Add($BtnOK)

    $BtnCancel = New-Object System.Windows.Forms.Button
    $BtnCancel.Text = "Cancel"
    $BtnCancel.Location = New-Object System.Drawing.Point(435, 275)
    $BtnCancel.Size = New-Object System.Drawing.Size(95, 30)
    $BtnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $CustomPathForm.Controls.Add($BtnCancel)

    $CustomPathForm.AcceptButton = $BtnOK
    $CustomPathForm.CancelButton = $BtnCancel

    $DialogResult = $CustomPathForm.ShowDialog()

    if ($DialogResult -eq [System.Windows.Forms.DialogResult]::OK -and -not [string]::IsNullOrWhiteSpace($PathsTextBox.Text)) {
        $RawEntries = $PathsTextBox.Text -split "[\r\n,;]+"
        foreach ($Entry in $RawEntries) {
            $CleanPath = $Entry.Trim().Trim('"').Trim("'")
            if (-not [string]::IsNullOrWhiteSpace($CleanPath) -and -not ($ProcessTaskComboBox.Items.Contains($CleanPath))) {
                [void]$ProcessTaskComboBox.Items.Add($CleanPath)
            }
        }
        for($i = 0; $i -lt $ProcessTaskComboBox.Items.Count; $i++){
            $ProcessTaskComboBox.SetItemChecked($i, $true)
        }
        if($ProcessTaskComboBox.Items.Count -gt 0){
            $ProcessTaskComboBox.SelectedIndex = 0
        }
    }
}


else{
$JobsComboBox.Items.Clear()
$JobsComboBox.text = "Select Job"


$ProcessTaskComboBox.Items.Clear()
$ProcessTaskComboBox.text = "Select - Process Name / Task Name"

$AZsComboBox.Items.Clear()
$AZsComboBox.text = "Select Availablity Zone"

$ServerTypesComboBox.Items.Clear()
$ServerTypesComboBox.text = "Select Server Type"


}

Update-SubmitButtonState

}




#$ProcessTaskComboBox.Add__ItemCheck{
#$ProcessTaskComboBox.SetItemChecked(1,'$true')
#If($ProcessTaskComboBox.GetItemCheckState(0).ToString() -eq "Checked"){
#$ProcessTaskComboBox.SetItemCheckState(1,"Checked")
#}}

$ProcessTaskComboBox.Add_SelectedIndexChanged{
    Update-SubmitButtonState
}


$AZsComboBox.Add_SelectedIndexChanged{
    Update-SubmitButtonState
}



$ServerTypesComboBox.Add_SelectedIndexChanged{
    Update-SubmitButtonState
}

$ServerRangeEnd.Add_ValueChanged{
    Update-SubmitButtonState
}

#$ServerRangeEnd.Add_ValueChanged{
#$ServerRangeEnd.Minimum = $ServerRangeStart.Value.ToString()}

#$ServerRangeStart.Add_ValueChanged{
#$ServerRangeStart.Maximum = $ServerRangeEnd.Value.ToString()}






$SubmitButton                       = New-Object system.Windows.Forms.Button
$SubmitButton.BackColor             = "#ffffff"
$SubmitButton.text                  = "Submit"
$SubmitButton.width                 = 90
$SubmitButton.height                = 30
$SubmitButton.location              = New-Object System.Drawing.Point(205,460)
$SubmitButton.Font                  = 'Microsoft Sans Serif,10'
$SubmitButton.ForeColor             = "#000"
$SubmitButton.Enabled               = $false
$SubmitButton.DialogResult          = [System.Windows.Forms.DialogResult]::OK
$ConfigOperationsForm.CancelButton   = $SubmitButton
$ConfigOperationsForm.Controls.Add($SubmitButton)


$BottomLabel            = New-Object system.Windows.Forms.Label
$BottomLabel.text       = "Contact : utsav.tyagi@corecard.com"
$BottomLabel.AutoSize   = $true
$BottomLabel.width      = 50
$BottomLabel.height     = 10
$BottomLabel.location   = New-Object System.Drawing.Point(315,485)
$BottomLabel.Font       = 'Microsoft Sans Serif,8'

$ConfigOperationsForm.controls.AddRange(@($Title,$EnvironmentNameLabel,$ProjectLabel,$PODsComboBox,$StacksComboBox,$OperationsComboBox,$JobsComboBox,$ProcessTaskLabel,$ProcessTaskComboBox,$ProcessTaskAllLink,$ProcessTaskNoneLink,$AZsLabel,$AZsComboBox,$AZsAllLink,$AZsNoneLink,$ServerTypesLabel,$ServerTypesComboBox,$ServerTypesAppLink,$ServerTypesAllLink,$ServerTypesNoneLink,$ServerRangeLabel,$ServerRangeStartLabel,$ServerRangeStart,$ServerRangeEndLabel,$ServerRangeEnd,$BottomLabel))

#-----------------------------------------------------------[Functions]------------------------------------------------------------
Clear-Host

$Results=  $ConfigOperationsForm.ShowDialog()


$SelectedProcesses = @()



if ($Results -eq [System.Windows.Forms.DialogResult]::OK)
{
Clear-Host
Write-Host "PROJECT" -ForegroundColor Blue -BackgroundColor White
Write-Host $ProjectName

Write-Host "`nPOD" -ForegroundColor Blue -BackgroundColor White
Write-Host $PODsComboBox.SelectedItem.ToString()

Write-Host "`nStack" -ForegroundColor Blue -BackgroundColor White
Write-Host $StacksComboBox.SelectedItem.ToString()

Write-Host "`nOperation" -ForegroundColor Blue -BackgroundColor White
Write-Host $OperationsComboBox.SelectedItem.ToString()

Write-Host "`nJob" -ForegroundColor Blue -BackgroundColor White
Write-Host $JobsComboBox.SelectedItem.ToString()

Write-Host "`nProcesses Name / Tasks Name / Websites Name / Paths" -ForegroundColor Blue -BackgroundColor White
foreach($item in $ProcessTaskComboBox.CheckedItems) {
    Write-Host $item
}

Write-Host "`nAvailability Zone" -ForegroundColor Blue -BackgroundColor White
foreach($item in $AZsComboBox.CheckedItems) {
    Write-Host $item
}

Write-Host "`nServer Range" -ForegroundColor Blue -BackgroundColor White
Write-Host "$($ServerRangeStart.Value) - $($ServerRangeEnd.Value)"


Write-Host "`nServer Type" -ForegroundColor Blue -BackgroundColor White
foreach($item in $ServerTypesComboBox.CheckedItems) {
    Write-Host $item
}


Write-Host ""

Read-Host "Verify and Press Enter"
}else {
Clear-Host
$ScriptEndTime = Get-Date
$ScriptDuration = $ScriptEndTime - $ScriptStartTime
$ScriptDurationStr = "{0:D2}h:{1:D2}m:{2:D2}s" -f [int]$ScriptDuration.TotalHours, $ScriptDuration.Minutes, $ScriptDuration.Seconds

Write-Host "==========================================================" -ForegroundColor Red
Write-Host " SCRIPT EXECUTION ENDED" -ForegroundColor Red
Write-Host " Start Time     : $ScriptStartTimeStr" -ForegroundColor Red
Write-Host " End Time       : $($ScriptEndTime.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor Red
Write-Host " Total Session  : $ScriptDurationStr" -ForegroundColor Red
Write-Host " Transcript Log : $TranscriptPath" -ForegroundColor Red
Write-Host "==========================================================" -ForegroundColor Red
Write-Host "Exiting" -ForegroundColor Red
try { Stop-Transcript -ErrorAction SilentlyContinue | Out-Null } catch { }
Break Script}

Write-Host "Performing given action..." -ForegroundColor Green


#$OperationsComboBox.SelectedItem.ToString()
#$JobsComboBox.SelectedItem.ToString()
#$ProcessTaskComboBox.CheckedItems
#$AZsComboBox.CheckedItems
#$ServerRangeStart.Value.ToString()
#$ServerRangeEnd.Value.ToString()
#$ServerTypesComboBox.CheckedItems


If($JobsComboBox.SelectedItem.ToString() -match "Copy "){

$Script:CompressedFileName = $JobsComboBox.SelectedItem.ToString().Split(" ")[1] + ".zip"
#$Script:CompressedFileName

$CompressedFilePath =  join-path -path $Script:CopySourcePathArchive -childpath $Script:CompressedFileName
$PODS3 = $PODsComboBox.SelectedItem.ToString().Split("-")[1].ToLower()

$CopyPathS3 = $NULL
$CopyPathS3 = "s3://corecard-$PODS3-$EnvironmentName-$Region-config-files/COPYFILES/$CompressedFileName"


$compressfiles = @{
  Path = "$CopySourcePath\*"
  CompressionLevel = "Fastest"
  DestinationPath = "$CompressedFilePath"
  Force = $True}

Compress-Archive @compressfiles

aws s3 rm $CopyPathS3 # --recursive
aws s3 cp $CompressedFilePath $CopyPathS3
#Read-Host "Wait"

#Read-Host "Copy Copy Copy"


}






$ServerList = $NULL
$ServerList = @()
$ServerListAZST = $NULL
$ServerListAZST = @()


ForEach($ServerType in $ServerTypesComboBox.CheckedItems) {

Write-Host "ServerTpye - $ServerType" -ForegroundColor Blue -BackgroundColor White


ForEach($AZItem in $AZsComboBox.CheckedItems) {

#Write-Host "Availability Zone" $AZItem  -ForegroundColor Blue -BackgroundColor White
$ServerListAZST = (((aws ec2 describe-instances --query "Reservations[*].Instances[*].{AvailabilityZone:Placement.AvailabilityZone,IpAddress:PrivateIpAddress,Type:InstanceType,Name:Tags[?Key=='Name']|[0].Value,Status:State.Name}" --filters "Name=instance-state-name,Values=running" "Name=tag:Name,Values='*$ServerType$ShortRegion$EnvironmentName$script:EnvironmentStack*'" "Name=availability-zone,Values='$AZItem'" --region $Region | ConvertFrom-Json) | Select-Object @{n = "Name"; e = { $_.Name } },@{n = "AvailabilityZone"; e = { $_.AvailabilityZone } }, @{n = "serial"; e = { if ($_.Name -match '(\d+)\D*$') { [double]$Matches[1] } else { 0 } } } |Sort-Object -Property serial) | Where-Object -Property serial -ge $ServerRangeStart.Value | Where-Object -Property serial -le $ServerRangeEnd.Value )
$ServerListAZST | Out-Host
$ServerList += $ServerListAZST
}
}
$ServerList = @($ServerList.Name | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
#$ServerList | Out-Host

# Server execution summary
$TotalServerCount = @($ServerList | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique).Count

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host " Total Servers Selected      : $TotalServerCount" -ForegroundColor Green
Write-Host " Maximum Concurrent Threads : $MaxThreads" -ForegroundColor Yellow
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

if ($TotalServerCount -eq 0) {
Write-Host "No Server in the the gven criteria... Please try again"
Break Script
}


Read-Host "Please verify the server list and press enter to continue or Stop the script"

if ($OperationsComboBox.SelectedItem.ToString() -eq "Remove Management") {
    Write-Host ""
    Write-Host "==========================================================" -ForegroundColor Red -BackgroundColor Yellow
    Write-Host " WARNING: You are about to REMOVE/DELETE files or folders!" -ForegroundColor Red -BackgroundColor Yellow
    Write-Host " Operation: $($OperationsComboBox.SelectedItem)" -ForegroundColor Red
    Write-Host " Job      : $($JobsComboBox.SelectedItem)" -ForegroundColor Red
    Write-Host " Targets  : $($ProcessTaskComboBox.CheckedItems -join ', ')" -ForegroundColor Red
    Write-Host " Servers  : $TotalServerCount server(s)" -ForegroundColor Red
    Write-Host "==========================================================" -ForegroundColor Red -BackgroundColor Yellow
    $Confirm = Read-Host "Type 'YES' to confirm and proceed with removal"
    if ($Confirm -ne "YES") {
        Write-Host "Removal cancelled by user." -ForegroundColor Yellow
        continue
    }
}



$OperationStartTime = Get-Date
$OperationStartTimeStr = $OperationStartTime.ToString("yyyy-MM-dd HH:mm:ss")

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host " OPERATION STARTED" -ForegroundColor Green
Write-Host " Start Time   : $OperationStartTimeStr" -ForegroundColor Green
Write-Host " Operation    : $($OperationsComboBox.SelectedItem)" -ForegroundColor Green
Write-Host " Job          : $($JobsComboBox.SelectedItem)" -ForegroundColor Green
Write-Host " Target(s)    : $($ProcessTaskComboBox.CheckedItems -join ', ')" -ForegroundColor Green
Write-Host " Target Count : $TotalServerCount server(s)" -ForegroundColor Green
Write-Host " Max Threads  : $MaxThreads" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green
Write-Host ""

$option = New-PSSessionOption -ProxyAccessType NoProxyServer -OpenTimeout 20000

$RemoteResults = Invoke-Command -ComputerName $ServerList -SessionOption $option -ThrottleLimit $MaxThreads -ErrorAction SilentlyContinue -ScriptBlock {

param ($EnvironmentName, $OperationsParam, $JobsParam, $ProcessTasksParam, $CopyPathS3Param)

$computername = hostname

# Per-server execution result. File Management can explicitly change this
# to Failed when download/extraction does not complete successfully.
$OperationStatus = "Completed"
$OperationError = ""

if($OperationsParam -eq "Process Management"){
#if($ProcessTasksParam -eq "ALL"){$ProcessTasksParam = 'DbbAppServer*', 'Rundbb*'}
#$ProcessTasksParam
#Write-Host "1. Process Management"
If ($JobsParam  -eq "Stop Processes") {
#if($ProcessTasksParam -eq "ALL"){$ProcessTasksParam = 'Task_*'}
$ProcessTasksListNames = $NULL
$ProcessTasksListNames = (Get-Process -Name $ProcessTasksParam).Name
If ($ProcessTasksListNames -ne $NULL){Write-Host "Process stopping on "  $computername :  $ProcessTasksListNames
Get-Process -Name $ProcessTasksListNames | Stop-Process -Force}
else{Write-Host "Process Stopping on "  $computername ": " "No Process to Stop"}
}
    
If ($JobsParam  -eq "Start Processes") {
$ProcessTasksListNames = $NULL
$ProcessTasksListNames = (Get-ScheduledTask  -TaskName $ProcessTasksParam -ErrorAction SilentlyContinue | Start-ScheduledTask -ErrorAction SilentlyContinue).TaskName
If((Get-ScheduledTask  -TaskName $ProcessTasksParam -ErrorAction SilentlyContinue) -ne $NULL){
Write-Host "Process starting on "  $computername ": " (((Get-ScheduledTask  -TaskName $ProcessTasksParam -ErrorAction SilentlyContinue).TaskName).replace("Task_","  Task_"))#
}
#else{Write-Host "Process starting on "  $computername ": " "No Process to Start"}
}
If ($JobsParam -eq "Restart Processes") {

    foreach ($ProcessPattern in $ProcessTasksParam) {

        $RestartTime = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

        try {

            # 1. Check process BEFORE restart.
            $RunningProcesses = @(Get-Process -Name $ProcessPattern -ErrorAction SilentlyContinue)

            # IMPORTANT:
            # If the process is not running, DO NOT start it.
            if ($RunningProcesses.Count -eq 0) {

                Write-Host "SKIPPED on $computername : $ProcessPattern - Process was not running" -ForegroundColor Yellow

                [PSCustomObject]@{
                    Server         = $computername
                    ProcessName    = $ProcessPattern
                    OldPID         = "-"
                    NewPID         = "-"
                    RestartTime    = $RestartTime
                    RestartStatus  = "Skipped - Process Not Running"
                    TaskName       = "-"
                }

                continue
            }

            # 2. Capture ALL old PIDs.
            $OldPIDs = @($RunningProcesses | Select-Object -ExpandProperty Id)

            Write-Host "Process restarting on $computername : $ProcessPattern"
            Write-Host "Old PID(s): $($OldPIDs -join ', ')"

            # 3. Stop ONLY the process instances that were running.
            foreach ($Process in $RunningProcesses) {
                Stop-Process -Id $Process.Id -Force -ErrorAction Stop
            }

            # 4. Wait for process termination.
            Start-Sleep -Seconds 10

            # 5. Convert process name to scheduled task name.
            if ($ProcessPattern -like "Rundbb_*") {
                $TaskPattern = "Task_" + ($ProcessPattern -replace '^Rundbb_', '')
            }
            else {
                $TaskPattern = "Task_$ProcessPattern"
            }

            Write-Host "Process-to-task mapping on $computername : $ProcessPattern -> $TaskPattern"

            # 6. Find and start matching scheduled tasks.
            $ScheduledTasks = @(Get-ScheduledTask -TaskName $TaskPattern -ErrorAction SilentlyContinue)

            if ($ScheduledTasks.Count -eq 0) {

                Write-Host "FAILED on $computername : No matching scheduled task found - $TaskPattern" -ForegroundColor Red

                [PSCustomObject]@{
                    Server         = $computername
                    ProcessName    = $ProcessPattern
                    OldPID         = ($OldPIDs -join ", ")
                    NewPID         = "-"
                    RestartTime    = $RestartTime
                    RestartStatus  = "Failed - Scheduled Task Not Found"
                    TaskName       = $TaskPattern
                }

                continue
            }

            $StartedTaskNames = @()

            foreach ($ScheduledTask in $ScheduledTasks) {

                try {
                    Start-ScheduledTask -TaskName $ScheduledTask.TaskName -ErrorAction Stop
                    $StartedTaskNames += $ScheduledTask.TaskName

                    Write-Host "Scheduled task started on $computername : $($ScheduledTask.TaskName)"
                }
                catch {
                    Write-Host "ERROR starting task on $computername : $($ScheduledTask.TaskName) - $($_.Exception.Message)" -ForegroundColor Red
                }
            }

            # 7. Wait up to 30 seconds for the NEW process PID.
            $NewPIDs = @()
            $Deadline = (Get-Date).AddSeconds(30)

            do {

                Start-Sleep -Seconds 2

                $NewProcesses = @(Get-Process -Name $ProcessPattern -ErrorAction SilentlyContinue)

                $NewPIDs = @($NewProcesses | Select-Object -ExpandProperty Id)

                if ($NewPIDs.Count -gt 0) {
                    break
                }

            } while ((Get-Date) -lt $Deadline)

            # 8. Verify that at least one NEW PID is different from the old PID.
            $DifferentPIDFound = $false

            foreach ($NewPID in $NewPIDs) {

                if ($OldPIDs -notcontains $NewPID) {
                    $DifferentPIDFound = $true
                    break
                }
            }

            if ($DifferentPIDFound) {

                $RestartStatus = "Restart Successful"

                Write-Host "RESTART SUCCESSFUL on $computername : $ProcessPattern" -ForegroundColor Green
                Write-Host "Old PID(s): $($OldPIDs -join ', ')"
                Write-Host "New PID(s): $($NewPIDs -join ', ')"

            }
            elseif ($NewPIDs.Count -eq 0) {

                $RestartStatus = "Failed - Process Did Not Start"

                Write-Host "RESTART FAILED on $computername : $ProcessPattern - Process did not start" -ForegroundColor Red

            }
            else {

                $RestartStatus = "Failed - PID Did Not Change"

                Write-Host "RESTART FAILED on $computername : $ProcessPattern - PID did not change" -ForegroundColor Red
            }

            # 9. Return one HTML-report-ready result for this server/process.
            [PSCustomObject]@{
                Server         = $computername
                ProcessName    = $ProcessPattern
                OldPID         = ($OldPIDs -join ", ")
                NewPID         = if ($NewPIDs.Count -gt 0) { $NewPIDs -join ", " } else { "-" }
                RestartTime    = $RestartTime
                RestartStatus  = $RestartStatus
                TaskName       = if ($StartedTaskNames.Count -gt 0) { $StartedTaskNames -join ", " } else { $TaskPattern }
            }
        }
        catch {

            Write-Host "ERROR restarting on $computername : $ProcessPattern - $($_.Exception.Message)" -ForegroundColor Red

            [PSCustomObject]@{
                Server         = $computername
                ProcessName    = $ProcessPattern
                OldPID         = if ($OldPIDs) { $OldPIDs -join ", " } else { "-" }
                NewPID         = "-"
                RestartTime    = $RestartTime
                RestartStatus  = "Failed - $($_.Exception.Message)"
                TaskName       = if ($TaskPattern) { $TaskPattern } else { "-" }
            }
        }
    }
}

}

elseif($OperationsParam -eq "Task Management"){

If ($JobsParam -eq "Disable Tasks") {
$ProcessTasksListNames = $NULL
foreach ($Task in $ProcessTasksParam){
$ProcessTasksListNames += (Get-ScheduledTask  -TaskName "*$Task*" -ErrorAction SilentlyContinue | Disable-ScheduledTask).TaskName}
if ($ProcessTasksListNames -ne $NULL){Write-Host "Disabled Jobs on "  $computername ":"  $ProcessTasksListNames.replace("Task_","  Task_")}
#else{Write-Host "Process starting on "  $computername ": " "No Task to Disable"}

}
If ($JobsParam  -eq "Enable Tasks") {
$ProcessTasksListNames = $NULL
foreach ($Task in $ProcessTasksParam){
$ProcessTasksListNames += (Get-ScheduledTask  -TaskName "*$Task*" -ErrorAction SilentlyContinue | Enable-ScheduledTask).TaskName}
if ($ProcessTasksListNames -ne $NULL){Write-Host "Enabled Jobs on "  $computername ":"  $ProcessTasksListNames.replace("Task_","  Task_")}
#else{Write-Host "Process starting on "  $computername ": " "No Task to Enable"}

}
}

elseif($OperationsParam -eq "IIS Management"){

If ($JobsParam -eq "Stop IIS"){
$IISResetResult = IISRESET /stop
Write-Host $computername  $IISResetResult}

If ($JobsParam -eq "Start IIS"){
$IISResetResult = IISRESET /start
Write-Host $computername  $IISResetResult} 

If ($JobsParam -eq "Reset IIS"){
$IISResetResult = IISRESET
Write-Host $computername  $IISResetResult} 

If ($JobsParam -eq "Stop and Disable W3SVC"){
$W3SVCService = Get-WmiObject Win32_Service  -filter "Name = 'W3SVC'" 
$W3SVCService.stopservice()
$W3SVCService.ChangeStartMode("Disabled")  
Write-Host $computername  " - Stop and Disable W3SVC"}

If ($JobsParam -eq "Enable and Start W3SVC"){
$W3SVCService = Get-WmiObject Win32_Service  -filter "Name = 'W3SVC'" 
$W3SVCService.ChangeStartMode("Automatic")  
$W3SVCService.startservice()
Write-Host $computername  " - Enable and Start W3SVC"}

If ($JobsParam -eq "Stop ScaleService"){
Get-Process -Name dbbScaleService | Stop-Process -Force
Write-Host $computername  " - Stop ScaleService"} 

If ($JobsParam -eq "Start ScaleService"){
$ScaleService = Get-WmiObject Win32_Service  -filter "Name = 'DbbScaleService'" 
$ScaleService.startservice()
Write-Host $computername  " - Start ScaleService"}

If ($JobsParam -eq "Recycle AppPool"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Restart-WebAppPool $WebAppPool
$WebAppPool
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool Recyled..."
}
}

If ($JobsParam -eq "Set Connect As - gmsa-app-svc$"){
$EnvironmentName = $EnvironmentName.ToUpper()
$SecretObj = (Get-SECSecretValue -Secretid "$EnvironmentName/app-service-secret")
$Secret = $SecretObj.SecretString | ConvertFrom-Json
$DomainName = ($Secret.domainNetBIOSName).ToUpper()
$Username = $Secret.username
$DomainUsername = "$DomainName\$Username"
#$Password = $Secret.password
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
Set-WebConfiguration "/system.applicationHost/sites/site[@name='Webserver']/application[@path='/$Site']/VirtualDirectory[@path='/']" -Value @{userName = $DomainUsername; password = $Secret.password}

}else{
Set-WebConfiguration "/system.applicationHost/sites/site[@name='$Site']/application[@path='/']/VirtualDirectory[@path='/']" -Value @{userName = $DomainUsername; password = $Secret.password}
}
Write-Host "$computername; Website - $Site; ConnectAs - $Username"
}
}

If ($JobsParam -eq "Set Connect As - gmsa-app-upg$"){
$EnvironmentName = $EnvironmentName.ToUpper()
$SecretObj = (Get-SECSecretValue -Secretid "$EnvironmentName/app-upgrade-secret")
$Secret = $SecretObj.SecretString | ConvertFrom-Json
$DomainName = ($Secret.domainNetBIOSName).ToUpper()
$Username = $Secret.username
$DomainUsername = "$DomainName\$Username"
#$Password = $Secret.password
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
Set-WebConfiguration "/system.applicationHost/sites/site[@name='Webserver']/application[@path='/$Site']/VirtualDirectory[@path='/']" -Value @{userName = $DomainUsername; password = $Secret.password}

}else{
Set-WebConfiguration "/system.applicationHost/sites/site[@name='$Site']/application[@path='/']/VirtualDirectory[@path='/']" -Value @{userName = $DomainUsername; password = $Secret.password}
}
Write-Host "$computername; Website - $Site; ConnectAs - $Username"
}
}

If ($JobsParam -eq "Set Connect As - gmsa-web-svc$"){
$EnvironmentName = $EnvironmentName.ToUpper()
$SecretObj = (Get-SECSecretValue -Secretid "$EnvironmentName/web-service-secret")
$Secret = $SecretObj.SecretString | ConvertFrom-Json
$DomainName = ($Secret.domainNetBIOSName).ToUpper()
$Username = $Secret.username
$DomainUsername = "$DomainName\$Username"
#$Password = $Secret.password
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
Set-WebConfiguration "/system.applicationHost/sites/site[@name='Webserver']/application[@path='/$Site']/VirtualDirectory[@path='/']" -Value @{userName = $DomainUsername; password = $Secret.password}

}else{
Set-WebConfiguration "/system.applicationHost/sites/site[@name='$Site']/application[@path='/']/VirtualDirectory[@path='/']" -Value @{userName = $DomainUsername; password = $Secret.password}
}
Write-Host "$computername; Website - $Site; ConnectAs - $DomainUsername"
}
}

If ($JobsParam -eq "Set AppPool User - gmsa-app-svc$"){
$EnvironmentName = $EnvironmentName.ToUpper()
$SecretObj = (Get-SECSecretValue -Secretid "$EnvironmentName/app-service-secret")
$Secret = $SecretObj.SecretString | ConvertFrom-Json
$DomainName = ($Secret.domainNetBIOSName).ToUpper()
$Username = $Secret.username
$DomainUsername = "$DomainName\$Username"
#$Password = $Secret.password
Import-Module WebAdministration
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Restart-WebAppPool $WebAppPool
$WebAppPool
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel -value @{userName = $DomainUsername; password = $Secret.password; identitytype = 3 }

Write-Host "$computername; Website - $Site; ; AppPool - $WebAppPool; User - $DomainUsername"
}
} 

If ($JobsParam -eq "Set AppPool User - gmsa-app-upg$"){
$EnvironmentName = $EnvironmentName.ToUpper()
$SecretObj = (Get-SECSecretValue -Secretid "$EnvironmentName/app-upgrade-secret")
$Secret = $SecretObj.SecretString | ConvertFrom-Json
$DomainName = ($Secret.domainNetBIOSName).ToUpper()
$Username = $Secret.username
$DomainUsername = "$DomainName\$Username"
#$Password = $Secret.password
Import-Module WebAdministration
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Restart-WebAppPool $WebAppPool
$WebAppPool
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel -value @{userName = $DomainUsername; password = $Secret.password; identitytype = 3 }

Write-Host "$computername; Website - $Site; ; AppPool - $WebAppPool; User - $DomainUsername"
}
} 

If ($JobsParam -eq "Set AppPool User - gmsa-web-svc$"){
$EnvironmentName = $EnvironmentName.ToUpper()
$SecretObj = (Get-SECSecretValue -Secretid "$EnvironmentName/web-service-secret")
$Secret = $SecretObj.SecretString | ConvertFrom-Json
$DomainName = ($Secret.domainNetBIOSName).ToUpper()
$Username = $Secret.username
$DomainUsername = "$DomainName\$Username"
#$Password = $Secret.password
Import-Module WebAdministration
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Restart-WebAppPool $WebAppPool
$WebAppPool
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel -value @{userName = $DomainUsername; password = $Secret.password; identitytype = 3 }

Write-Host "$computername; Website - $Site; ; AppPool - $WebAppPool; User - $DomainUsername"
}
}

If ($JobsParam -eq "Set X-Request-ID"){
Import-Module WebAdministration
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
New-ItemProperty 'IIS:\Sites\Webserver' -Name logfile.customFields.collection -Value @{logFieldName='X-Request-ID';sourceType='RequestHeader';sourceName='X-Request-ID'}
New-ItemProperty 'IIS:\Sites\Webserver' -Name logfile.customFields.collection -Value @{logFieldName='X-Request-ID';sourceType='RequestHeader';sourceName='X-Request-ID'}
}else{
New-ItemProperty 'IIS:\Sites\$Site' -Name logfile.customFields.collection -Value @{logFieldName='X-Request-ID';sourceType='RequestHeader';sourceName='X-Request-ID'}
New-ItemProperty 'IIS:\Sites\$Site' -Name logfile.customFields.collection -Value @{logFieldName='X-Request-ID';sourceType='RequestHeader';sourceName='X-Request-ID'}
}
Write-Host "$computername; Website - $Site; X-Request-ID - Enabled"
}
}

If ($JobsParam -eq "Disable IIS Logging"){
Import-Module WebAdministration
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
Set-ItemProperty -Path 'IIS:\Sites\Webserver' -Name Logfile.enabled -Value $false
}else{
Set-ItemProperty -Path 'IIS:\Sites\$Site' -Name Logfile.enabled -Value $false
}
Write-Host "$computername; Website - $Site; IIS Logging - Disabled"
}
}

If ($JobsParam -eq "Enable IIS Logging"){
Import-Module WebAdministration
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
Set-ItemProperty -Path 'IIS:\Sites\Webserver' -Name Logfile.enabled -Value $true
}else{
Set-ItemProperty -Path 'IIS:\Sites\$Site' -Name Logfile.enabled -Value $true
}
Write-Host "$computername; Website - $Site; IIS Logging - Enabled"
}
}

If ($JobsParam -eq "Set Worker Process 1"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel -value @{maxProcesses = 1}
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; MaxProcesses = (Get-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel).maxProcesses"
}
}

If ($JobsParam -eq "Set Worker Process 4"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel -value @{maxProcesses = 4}
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; MaxProcesses = (Get-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel).maxProcesses"
}
}

If ($JobsParam -eq "Set Worker Process 64"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel -value @{maxProcesses = 64}
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; MaxProcesses = (Get-ItemProperty "IIS:\AppPools\$WebAppPool" -name processModel).maxProcesses"
}
}

If ($JobsParam -eq "Enable32bitApplication True"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty IIS:\AppPools\$WebAppPool -Name enable32BitAppOnWin64 -Value 'true'
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; MaxProcesses = (Get-ItemProperty IIS:\AppPools\$WebAppPool -Name enable32BitAppOnWin64).Value"
}
}

If ($JobsParam -eq "Enable32bitApplication False"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty IIS:\AppPools\$WebAppPool -Name enable32BitAppOnWin64 -Value 'false'
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; MaxProcesses = (Get-ItemProperty IIS:\AppPools\$WebAppPool -Name enable32BitAppOnWin64).Value"
}
}

If ($JobsParam -eq "IdleTimeoutAction Terminate"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -Name processModel.idleTimeoutAction -Value Terminate
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; IdleTimeoutAction = Get-ItemProperty IIS:\AppPools\$WebAppPool -Name processModel.idleTimeoutAction"
}
}

If ($JobsParam -eq "IdleTimeoutAction Suspend"){
foreach($Site in $ProcessTasksParam){
If(($Site -eq "WCF") -or ($Site -eq "CoreCardServices") -or ($Site -eq "NetworkManagementAPI")){
$WebAppPool = (Get-WebApplication -name $Site | Where ItemXPath -Match "Webserver").applicationPool
}else{
$WebAppPool = (Get-Website -Name $Site).applicationPool}
Set-ItemProperty "IIS:\AppPools\$WebAppPool" -Name processModel.idleTimeoutAction -Value Suspend
Write-Host "$computername; WebSite - $Site Web; WebAppPool- $WebAppPool; IdleTimeoutAction = Get-ItemProperty IIS:\AppPools\$WebAppPool -Name processModel.idleTimeoutAction"
}
}



}


elseif($OperationsParam -eq "File Management"){

Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] Starting file deployment on $computername..."

#if(Test-Path -Path D:\TEST\){
#Remove-Item -Force -Path D:\TEST\ -Recurse}

If ($JobsParam -match "Copy"){

    $CompressedFileNameonDestServer = $JobsParam.Split(" ")[1] + ".zip"
    $LocalZipPath = "C:\TEMP\$CompressedFileNameonDestServer"

    try {

        # Make sure an old copy cannot be mistaken for a successful download.
        if (Test-Path -LiteralPath $LocalZipPath) {
            Remove-Item -Force -LiteralPath $LocalZipPath -ErrorAction Stop
        }

        # Download and explicitly validate the AWS CLI exit code.
        & aws s3 cp $CopyPathS3Param $LocalZipPath
        $AwsExitCode = $LASTEXITCODE

        if ($AwsExitCode -ne 0) {
            throw "S3 download failed with AWS exit code $AwsExitCode"
        }

        # Do not continue to extraction if the download did not create the file.
        if (-not (Test-Path -LiteralPath $LocalZipPath -PathType Leaf)) {
            throw "S3 download reported success, but the file was not found: $LocalZipPath"
        }

        # Extraction must succeed before the server is marked completed.
        Expand-Archive -LiteralPath $LocalZipPath -DestinationPath "D:\" -Force -ErrorAction Stop

        # Clean up temporary archive after successful extraction
        if (Test-Path -LiteralPath $LocalZipPath) {
            Remove-Item -Force -LiteralPath $LocalZipPath -ErrorAction SilentlyContinue
        }

        Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] File deployment successful on $computername : $CompressedFileNameonDestServer" -ForegroundColor Green

    }
    catch {

        $OperationStatus = "Failed"
        $OperationError = $_.Exception.Message

        Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] FILE DEPLOYMENT FAILED on $computername : $OperationError" -ForegroundColor Red

        # Do not leave a partial/failed archive behind.
        if (Test-Path -LiteralPath $LocalZipPath) {
            try {
                Remove-Item -Force -LiteralPath $LocalZipPath -ErrorAction SilentlyContinue
            }
            catch {
                # Preserve the original deployment failure.
            }
        }
    }
}

else{
    $OperationStatus = "Failed"
    $OperationError = "Invalid File Management option: $JobsParam"
    Write-Host "$OperationError" -ForegroundColor Red
}
}
elseif($OperationsParam -eq "Remove Management"){

    Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] Executing Remove Management on $computername - Job: $JobsParam" -ForegroundColor Cyan

    $ProtectedPaths = @(
        'C:\', 'C:\Windows', 'C:\Windows\*', 'C:\Program Files', 'C:\Program Files\*',
        'C:\Program Files (x86)', 'C:\Program Files (x86)\*', 'D:\', 'D:\*'
    )

    try {
        $RemovedCount = 0
        $NotFoundCount = 0

        if ($JobsParam -eq "Remove Unused DLLs") {
            $UnusedDLLMapping = @{
                "Unused DLLs - CoreCredit" = @{
                    BasePath = "E:\Trace\Package\Base\*\CoreCredit\bin"
                    Files    = @("CoreCard.SAML2.dll")
                }
                "Unused DLLs - WCF" = @{
                    BasePath = "E:\Trace\Package\Base\*\WCFServer\WCF\bin"
                    Files    = @(
                        "Elmah.dll", "Microsoft.Extensions.Configuration.Abstractions.dll",
                        "Microsoft.Extensions.Configuration.Binder.dll", "Microsoft.Extensions.Configuration.dll",
                        "Microsoft.Extensions.Configuration.EnvironmentVariables.dll", "Microsoft.Extensions.Configuration.FileExtensions.dll",
                        "Microsoft.Extensions.Configuration.Json.dll", "Microsoft.Extensions.DependencyInjection.dll",
                        "Microsoft.Extensions.FileProviders.Abstractions.dll", "Microsoft.Extensions.FileProviders.Physical.dll",
                        "Microsoft.Extensions.FileSystemGlobbing.dll", "Microsoft.Extensions.Logging.Console.dll",
                        "Microsoft.Extensions.Logging.dll", "Microsoft.Extensions.ObjectPool.dll",
                        "Microsoft.Extensions.Options.ConfigurationExtensions.dll", "Microsoft.Extensions.Options.dll",
                        "Microsoft.Extensions.PlatformAbstractions.dll", "Microsoft.Net.Http.Headers.dll",
                        "Microsoft.Practices.ServiceLocation.dll", "Microsoft.Practices.Unity.Configuration.dll",
                        "Microsoft.Practices.Unity.dll", "Microsoft.Practices.Unity.RegistrationByConvention.dll",
                        "Microsoft.Win32.Primitives.dll", "System.AppContext.dll", "System.ComponentModel.Primitives.dll",
                        "System.ComponentModel.TypeConverter.dll", "System.Console.dll", "System.Globalization.Calendars.dll",
                        "System.IO.Compression.ZipFile.dll", "System.IO.FileSystem.dll", "System.IO.FileSystem.Primitives.dll",
                        "System.Net.Http.dll", "System.Net.Sockets.dll", "System.Runtime.InteropServices.RuntimeInformation.dll",
                        "System.Security.Cryptography.Algorithms.dll", "System.Security.Cryptography.Encoding.dll",
                        "System.Security.Cryptography.Primitives.dll", "System.Security.Cryptography.X509Certificates.dll"
                    )
                }
                "Unused DLLs - CoreCardServices" = @{
                    BasePath = "E:\Trace\Package\Base\*\WCFServer\CoreCardServices\bin"
                    Files    = @("Essential.Diagnostics.Core.dll", "IdentityModel.dll", "System.Net.Http.dll")
                }
            }

            foreach ($SelectedDLLGroup in $ProcessTasksParam) {
                if ($UnusedDLLMapping.ContainsKey($SelectedDLLGroup)) {
                    $GroupInfo = $UnusedDLLMapping[$SelectedDLLGroup]
                    $ResolvedDirs = @(Get-Item -Path $GroupInfo.BasePath -ErrorAction SilentlyContinue)

                    if ($ResolvedDirs.Count -eq 0) {
                        Write-Host "Directory not found on $computername : $($GroupInfo.BasePath)" -ForegroundColor Yellow
                    }

                    foreach ($Dir in $ResolvedDirs) {
                        foreach ($FileName in $GroupInfo.Files) {
                            $TargetFile = Join-Path $Dir.FullName $FileName
                            if (Test-Path -LiteralPath $TargetFile) {
                                Remove-Item -LiteralPath $TargetFile -Force -ErrorAction Stop
                                Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] Deleted on $computername : $TargetFile" -ForegroundColor Green
                                $RemovedCount++
                            } else {
                                Write-Host "Not found on $computername : $TargetFile" -ForegroundColor Gray
                                $NotFoundCount++
                            }
                        }
                    }
                }
            }
        }
        else {
            foreach ($TargetPath in $ProcessTasksParam) {
                if ([string]::IsNullOrWhiteSpace($TargetPath)) { continue }

                $TrimmedPath = $TargetPath.Trim().TrimEnd('\', '/')
                if ($ProtectedPaths -contains $TargetPath -or $ProtectedPaths -contains $TrimmedPath -or $TrimmedPath.Length -le 3) {
                    Write-Host "BLOCKED on $computername : Protected system path cannot be deleted - $TargetPath" -ForegroundColor Red
                    throw "Safety block: Protected system path cannot be deleted: $TargetPath"
                }

                if ($TargetPath -match '\*') {
                    $MatchingItems = @(Get-ChildItem -Path $TargetPath -Force -ErrorAction SilentlyContinue)
                    if ($MatchingItems.Count -gt 0) {
                        foreach ($Item in $MatchingItems) {
                            Remove-Item -LiteralPath $Item.FullName -Recurse -Force -ErrorAction Stop
                            Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] Deleted on $computername : $($Item.FullName)" -ForegroundColor Green
                            $RemovedCount++
                        }
                    } else {
                        Write-Host "No matching files/folders on $computername : $TargetPath" -ForegroundColor Yellow
                        $NotFoundCount++
                    }
                }
                else {
                    if (Test-Path -LiteralPath $TargetPath) {
                        Remove-Item -LiteralPath $TargetPath -Recurse -Force -ErrorAction Stop
                        Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] Deleted on $computername : $TargetPath" -ForegroundColor Green
                        $RemovedCount++
                    } else {
                        Write-Host "Path not found on $computername : $TargetPath" -ForegroundColor Gray
                        $NotFoundCount++
                    }
                }
            }
        }

        Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] Remove operation completed on $computername (Removed: $RemovedCount, Not Found: $NotFoundCount)" -ForegroundColor Green
    }
    catch {
        $OperationStatus = "Failed"
        $OperationError = $_.Exception.Message
        Write-Host "[$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm:ss'))] REMOVE OPERATION FAILED on $computername : $OperationError" -ForegroundColor Red
    }
}
    # Completion marker used by the caller for the execution summary.
    # A remote invocation can finish executing while the actual operation
    # still failed. Use the explicit per-server status instead of treating
    # every reached marker as successful.
    [PSCustomObject]@{
        __ConfigOperationsCompletion = $true
        Server                   = $computername
        Operation                = $OperationsParam
        Status                   = $OperationStatus
        Error                    = $OperationError
    }

} -ArgumentList $EnvironmentName, $OperationsComboBox.SelectedItem.ToString(), $JobsComboBox.SelectedItem.ToString(), $ProcessTaskComboBox.CheckedItems, $CopyPathS3

# Final execution summary.
# SUCCESS is counted only when the remote completion marker explicitly reports
# Status = Completed. A reached marker with Status = Failed is a failed server.
# A missing marker is also treated as not completed (for example, a remoting failure).
$ServerResults = @(
    $RemoteResults |
    Where-Object { $_.__ConfigOperationsCompletion -eq $true } |
    Select-Object Server, Operation, Status, Error -Unique
)

$SuccessfulServers = @(
    $ServerResults |
    Where-Object { $_.Status -eq "Completed" } |
    Select-Object -ExpandProperty Server -Unique
)

$FailedServers = @(
    $ServerResults |
    Where-Object { $_.Status -eq "Failed" } |
    Select-Object -ExpandProperty Server -Unique
)

$ReportedServers = @(
    $ServerResults |
    Select-Object -ExpandProperty Server -Unique
)

$CompletedServerCount = $SuccessfulServers.Count
$ExplicitFailedCount = $FailedServers.Count
$MissingResultCount = [Math]::Max(0, $TotalServerCount - $ReportedServers.Count)
$NotCompletedCount = $ExplicitFailedCount + $MissingResultCount

$OperationEndTime = Get-Date
$OperationEndTimeStr = $OperationEndTime.ToString("yyyy-MM-dd HH:mm:ss")
$OperationDuration = $OperationEndTime - $OperationStartTime
$OperationDurationStr = "{0:D2}h:{1:D2}m:{2:D2}s" -f [int]$OperationDuration.TotalHours, $OperationDuration.Minutes, $OperationDuration.Seconds

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host " Operation Summary" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host " Operation          : $($OperationsComboBox.SelectedItem) - $($JobsComboBox.SelectedItem)"
Write-Host " Start Time         : $OperationStartTimeStr" -ForegroundColor Yellow
Write-Host " End Time           : $OperationEndTimeStr" -ForegroundColor Yellow
Write-Host " Total Duration     : $OperationDurationStr ($([Math]::Round($OperationDuration.TotalSeconds, 1))s)" -ForegroundColor Yellow
Write-Host " Total Servers      : $TotalServerCount"
Write-Host " Completed          : $CompletedServerCount" -ForegroundColor Green
Write-Host " Not Completed      : $NotCompletedCount" -ForegroundColor $(if ($NotCompletedCount -gt 0) { "Red" } else { "Green" })
Write-Host " Max Threads        : $MaxThreads" -ForegroundColor Yellow
Write-Host "============================================" -ForegroundColor Cyan

if ($NotCompletedCount -gt 0) {

    Write-Host ""
    Write-Host "Failed / Not Completed Servers:" -ForegroundColor Red

    $FailedDetails = @(
        $ServerResults |
        Where-Object { $_.Status -eq "Failed" } |
        Select-Object Server, Error -Unique
    )

    foreach ($FailedDetail in $FailedDetails) {
        Write-Host " - $($FailedDetail.Server) : $($FailedDetail.Error)" -ForegroundColor Red
    }

    if ($MissingResultCount -gt 0) {
        $MissingServers = @(
            $ServerList |
            Where-Object { $ReportedServers -notcontains $_ } |
            Select-Object -Unique
        )

        foreach ($MissingServer in $MissingServers) {
            Write-Host " - $MissingServer : No completion result returned (remote execution failure/timeout)" -ForegroundColor Red
        }
    }
}

# Save dedicated per-operation summary file for independent verification
try {
    $SafeJobName = ($JobsComboBox.SelectedItem.ToString() -replace '[^\w\-]', '_')
    $OpLogFile = "D:\Backup\Operation_${SafeJobName}_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    $FailedServerListText = if ($NotCompletedCount -gt 0) {
        "FAILED / NOT COMPLETED SERVERS ($NotCompletedCount):`r`n" +
        ($FailedDetails | ForEach-Object { " - $($_.Server) : $($_.Error)" } | Out-String) +
        ($MissingServers | ForEach-Object { " - $_ : No completion result returned (timeout/connection failure)" } | Out-String)
    } else {
        "All servers completed successfully."
    }

    $OpLogText = @"
================================================================================
 CONFIG OPERATION EXECUTION LOG
================================================================================
 Operation          : $($OperationsComboBox.SelectedItem)
 Job                : $($JobsComboBox.SelectedItem)
 Project            : $ProjectName
 Environment        : $($EnvironmentName.ToUpper())
 POD                : $($PODsComboBox.SelectedItem)
 Stack              : $($StacksComboBox.SelectedItem)
 Target Items       : $($ProcessTaskComboBox.CheckedItems -join ', ')
 Availability Zones : $($AZsComboBox.CheckedItems -join ', ')
 Server Range       : $($ServerRangeStart.Value) - $($ServerRangeEnd.Value)
 Server Types       : $($ServerTypesComboBox.CheckedItems -join ', ')
--------------------------------------------------------------------------------
 EXECUTION TIMINGS:
 Start Time         : $OperationStartTimeStr
 End Time           : $OperationEndTimeStr
 Total Duration     : $OperationDurationStr ($([Math]::Round($OperationDuration.TotalSeconds, 1)) seconds)
--------------------------------------------------------------------------------
 RESULTS SUMMARY:
 Total Servers      : $TotalServerCount
 Completed          : $CompletedServerCount
 Not Completed      : $NotCompletedCount
 Max Threads        : $MaxThreads
--------------------------------------------------------------------------------
 COMPLETED SERVERS ($($SuccessfulServers.Count)):
$($SuccessfulServers | ForEach-Object { " - $_" } | Out-String)
--------------------------------------------------------------------------------
 $FailedServerListText
================================================================================
"@
    $OpLogText | Out-File -FilePath $OpLogFile -Encoding utf8 -Force
    Write-Host ""
    Write-Host " Dedicated Operation Log Saved: $OpLogFile" -ForegroundColor Cyan
}
catch { }

Write-Host ""

Read-Host "Press Enter to continue"

} while (1 -eq 1)

$ScriptEndTime = Get-Date
$ScriptDuration = $ScriptEndTime - $ScriptStartTime
$ScriptDurationStr = "{0:D2}h:{1:D2}m:{2:D2}s" -f [int]$ScriptDuration.TotalHours, $ScriptDuration.Minutes, $ScriptDuration.Seconds

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host " SCRIPT SESSION COMPLETED" -ForegroundColor Green
Write-Host " Start Time       : $ScriptStartTimeStr" -ForegroundColor Green
Write-Host " End Time         : $($ScriptEndTime.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor Green
Write-Host " Total Session    : $ScriptDurationStr" -ForegroundColor Green
Write-Host " Transcript Log   : $TranscriptPath" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green

try { Stop-Transcript -ErrorAction SilentlyContinue | Out-Null } catch { }
