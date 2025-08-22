# IIS Certificate Request Automation Script

**Author:** Ghodrat Ashournia  
**Version:** 1.0  
**Date:** August 2025

A PowerShell script that automates the complete process of requesting SSL certificates from Active Directory Certificate Services and automatically assigning them to IIS bindings.

## 🚀 Features

- **Fully Automated**: No manual file creation or binding updates required
- **Auto-Discovery**: Automatically discovers all HTTPS bindings from your IIS sites
- **Template Detection**: Auto-discovers available certificate templates from Active Directory
- **Single Multi-Domain Certificate**: Creates one SAN certificate for all your domains
- **IIS Integration**: Automatically updates all matching HTTPS bindings with the new certificate
- **Comprehensive Reporting**: Generates detailed reports of all operations
- **Error Handling**: Robust error handling with detailed logging

## 📋 Prerequisites

- Windows Server with IIS installed
- Active Directory Certificate Services configured
- PowerShell 5.1 or later
- User account with:
  - Certificate enrollment permissions in AD
  - Local administrator rights on the server
  - IIS management permissions

## 📦 Required Modules

The script automatically handles module imports, but ensure these are available:
- `PKI` (for certificate operations)
- `WebAdministration` (for IIS management)

## 🎯 What the Script Does

1. **Discovers IIS Configuration**: Scans all IIS sites for HTTPS bindings
2. **Generates Bindings File**: Creates `IIS_Bindings.txt` with all valid hostnames
3. **Discovers Certificate Templates**: Auto-detects available AD certificate templates
4. **Requests Certificate**: Creates a single SAN certificate with all domains
5. **Updates IIS Bindings**: Automatically assigns the certificate to all HTTPS bindings
6. **Validates Installation**: Confirms all bindings are correctly configured
7. **Generates Report**: Creates detailed `Report.txt` with complete status

## 🚀 Quick Start

### Basic Usage

Simply run the script with default settings:

```powershell
.\Request-IISCertificate.ps1
```

This will:
- Auto-discover your IIS HTTPS bindings
- Use the default WebServerv3 template
- Auto-discover the Certificate Authority
- Update all matching IIS bindings
- Generate a comprehensive report

### Advanced Usage

Specify a custom certificate template:

```powershell
.\Request-IISCertificate.ps1 -TemplateName "WebServerv3"
```

Specify a specific Certificate Authority:

```powershell
.\Request-IISCertificate.ps1 -CertificateAuthority "MYDC01\Enterprise-CA"
```

Both parameters together:

```powershell
.\Request-IISCertificate.ps1 -TemplateName "WebServer" -CertificateAuthority "MYDC01\Enterprise-CA"
```

## 📝 Parameters

| Parameter | Type | Required | Default | Description |
|-----------|------|----------|---------|-------------|
| `TemplateName` | String | No | `"WebServerv3"` | Certificate template name to use |
| `CertificateAuthority` | String | No | Auto-discovery | Specific CA to use for enrollment |

## 📊 Example Output

```
[2025-08-22 10:30:15] [SUCCESS] Starting IIS Certificate Request Process
[2025-08-22 10:30:15] [SUCCESS] GOAL: Create ONE multi-domain certificate for ALL domains in IIS_Bindings.txt
[2025-08-22 10:30:15] [INFO] Auto-generating IIS bindings from current IIS configuration...
[2025-08-22 10:30:15] [INFO] Scanning site: Default Web Site
[2025-08-22 10:30:15] [INFO] Scanning site: MyApp-Dev
[2025-08-22 10:30:15] [SUCCESS] ✓ Found matching binding: MyApp-Dev -> app-dev.company.com
[2025-08-22 10:30:16] [SUCCESS] Found 25 unique HTTPS hostnames
[2025-08-22 10:30:16] [SUCCESS] Bindings file generated: D:\IIS Certs\IIS_Bindings.txt
[2025-08-22 10:30:16] [INFO] Found 25 unique valid domains
[2025-08-22 10:30:16] [SUCCESS] Will create ONE certificate covering all 25 domains
[2025-08-22 10:30:16] [INFO] Auto-discovering Web Server certificate template...
[2025-08-22 10:30:16] [SUCCESS] ✓ Found working template: WebServerv3
[2025-08-22 10:30:17] [SUCCESS] SUCCESS: Multi-domain certificate request completed!
[2025-08-22 10:30:17] [SUCCESS] Certificate installed in Local Machine Personal store
[2025-08-22 10:30:17] [SUCCESS] Thumbprint: C3116E2FAC76520A1B5A02BCE8CC421B688B55D4
[2025-08-22 10:30:17] [SUCCESS] This ONE certificate is valid for ALL 25 domains!
[2025-08-22 10:30:17] [SUCCESS] Starting IIS binding update process...
[2025-08-22 10:30:18] [SUCCESS] ✓ Successfully updated certificate for MyApp-Dev -> app-dev.company.com
[2025-08-22 10:30:18] [SUCCESS] ✓ Successfully updated certificate for API-Site -> api-dev.company.com
[2025-08-22 10:30:19] [SUCCESS] SUCCESS: Certificate successfully assigned to all 25 IIS bindings!
[2025-08-22 10:30:19] [SUCCESS] Certificate update report available at: D:\IIS Certs\Report.txt
[2025-08-22 10:30:19] [SUCCESS] Script execution completed
```

## 📄 Generated Files

### IIS_Bindings.txt
Auto-generated file containing all discovered HTTPS hostnames:
```
app-dev.company.com
api-dev.company.com
admin-dev.company.com
portal-dev.company.com
```

### Report.txt
Comprehensive report of all certificate binding updates:
```
================================================================
IIS Certificate Update Report
================================================================
Generated: 2025-08-22 10:30:19
New Certificate: ALL Dev Servers 2025-08
New Certificate Thumbprint: C3116E2FAC76520A1B5A02BCE8CC421B688B55D4
Total Bindings Processed: 25
Successful Updates: 25
Failed Updates: 0
================================================================

IIS Site Name: MyApp-Dev
  - app-dev.company.com: 1A2B3C4D5E6F7890 is updated to C3116E2FAC76520A1B5A02BCE8CC421B688B55D4 ✓ SUCCESS

IIS Site Name: API-Site
  - api-dev.company.com: No Certificate is updated to C3116E2FAC76520A1B5A02BCE8CC421B688B55D4 ✓ SUCCESS

================================================================
SUMMARY
================================================================
Status: ALL BINDINGS SUCCESSFULLY UPDATED
================================================================
```

## 🛠️ Troubleshooting

### Common Issues

**Certificate Template Not Found**
```
[ERROR] No suitable Web Server certificate template found
```
**Solution**: Specify a different template name or check available templates in your Certificate Authority.

**No HTTPS Bindings Found**
```
[WARN] No HTTPS bindings with hostnames found in IIS
```
**Solution**: Ensure your IIS sites have HTTPS bindings configured with proper hostnames.

**Permission Denied**
```
[ERROR] Access denied during certificate enrollment
```
**Solution**: Ensure your user account has certificate enrollment permissions in Active Directory.

**IIS Binding Update Failed**
```
[ERROR] netsh failed for SiteName -> hostname
```
**Solution**: Run PowerShell as Administrator and ensure the certificate was properly installed.

### Debug Mode

For additional troubleshooting information, check the generated files:
- Review `IIS_Bindings.txt` to see discovered hostnames
- Check `Report.txt` for detailed binding update status
- Look for specific error messages in the console output

## 🔍 How It Works

### Step 1: IIS Discovery
The script scans your IIS configuration using the WebAdministration module:
```powershell
Get-ChildItem IIS:\Sites | ForEach-Object {
    $_.Bindings.Collection | Where-Object { 
        $_.protocol -eq "https" -and 
        $_.bindingInformation.Split(":")[2] -ne "" 
    }
}
```

### Step 2: Certificate Template Discovery
Tests common template names and uses `certutil` to discover available templates:
```powershell
$possibleNames = @("Web Server v3", "WebServerv3", "WebServer", "Web Server")
foreach ($templateName in $possibleNames) {
    Get-Certificate -Template $templateName -WhatIf
}
```

### Step 3: Certificate Request
Creates a single SAN certificate with all discovered domains:
```powershell
Get-Certificate -Template $TemplateName -SubjectName "CN=$commonName" -DnsName $domains
```

### Step 4: IIS Binding Updates
Uses `netsh` commands for reliable SSL certificate binding:
```powershell
netsh http add sslcert hostnameport="$hostname:443" certhash=$thumbprint
```

## 📋 Certificate Details

The generated certificate includes:
- **Common Name (CN)**: First domain from the discovered bindings
- **Subject Alternative Names (SAN)**: All discovered HTTPS hostnames
- **Friendly Name**: "ALL Dev Servers YYYY-MM" (e.g., "ALL Dev Servers 2025-08")
- **Template**: WebServerv3 (or specified template)
- **Store Location**: Local Machine Personal Store

## 🔒 Security Considerations

- Script requires administrator privileges for IIS management
- Certificate private key is stored in Local Machine store
- Uses current user context for AD certificate enrollment
- Validates all hostnames before certificate request
- No sensitive information is logged or stored in plain text

## 📞 Support

If you encounter issues:
1. Check the prerequisites are met
2. Review the generated `Report.txt` file
3. Verify your user permissions in Active Directory
4. Ensure certificate templates are properly configured
5. Run PowerShell as Administrator

## 📄 Related Files

- `PRD.md` - Product Requirements Document
- `Get-AvailableTemplates.ps1` - Template discovery utility
- `Test-Script.ps1` - Logic validation script

---

**Note**: This script is designed for internal development environments. For production use, ensure proper testing and review of your certificate enrollment policies.