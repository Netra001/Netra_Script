# Confirm imported correctly on Web Server

Get-ChildItem Cert:\LocalMachine\Root |
    Where-Object { $_.Subject -like "*CoreIssue*" -or $_.Subject -like "*YourOrg*" } |
    Select-Object Subject, Thumbprint, NotAfter, HasPrivateKey |
    Format-Table -AutoSize

# Expected:
# Subject                           Thumbprint   NotAfter    HasPrivateKey
# CN=CoreIssue-Internal-CA,O=Org   XXXX...      2036-...    False  ✅
#
# HasPrivateKey = False confirms only public cert was imported