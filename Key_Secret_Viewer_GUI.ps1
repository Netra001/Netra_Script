<#
######################################################################################################################
# Key & Secret File Viewer - Graphical User Interface (GUI)
# DEVELOPED BY:: Netra Chettri
# Version 3.6 | User Name Column Display, Key Creation & Expiry Date Tracking, OpenPGP Packet Parser
# Developed by Netra Chettri
# Date:: 19-Nov-2026
######################################################################################################################
#>

[CmdletBinding()]
param(
    [string]$RootPath = 'F:\DEVOPs\KEYS',
    [switch]$CLI
)

& (Join-Path $PSScriptRoot 'Key_Secret_Viewer.ps1') -RootPath $RootPath -CLI:$CLI
