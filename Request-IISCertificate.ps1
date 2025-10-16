#Requires -Version 5.1
#Requires -Modules PKI, WebAdministration

<#
.SYNOPSIS
    Requests a SAN certificate for IIS bindings from Active Directory Certificate Services
    
.DESCRIPTION
    This script reads domain names from IIS_Bindings.txt and requests a single certificate
    with all domains as Subject Alternative Names using the Web Server v3 template.
    
.PARAMETER BindingsFile
    Path to the IIS bindings text file. Defaults to "IIS_Bindings.txt" in current directory.
    
.PARAMETER TemplateName
    Certificate template name. Defaults to "WebServerv3" (Web Server v3).
    
.PARAMETER CertificateAuthority
    Certificate Authority name. If not specified, uses auto-discovery.
    
.EXAMPLE
    .\Request-IISCertificate.ps1
    
.EXAMPLE
    .\Request-IISCertificate.ps1 -BindingsFile "C:\IIS\bindings.txt" -CertificateAuthority "CA01\Enterprise-CA"
#>

param(
    [Parameter()]
    [string]$TemplateName = "WebServerv3",
    
    [Parameter()]
    [string]$CertificateAuthority
)

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$timestamp] [$Level] $Message" -ForegroundColor $(
        switch ($Level) {
            "ERROR" { "Red" }
            "WARN" { "Yellow" }
            "SUCCESS" { "Green" }
            default { "White" }
        }
    )
}

# Set error action preference
$ErrorActionPreference = "Stop"

# Auto-generate IIS bindings file from current IIS configuration
$BindingsFile = Join-Path $PSScriptRoot "IIS_Bindings.txt"
Write-Log "Auto-generating IIS bindings from current IIS configuration..."

# Import WebAdministration module if not already loaded
if (-not (Get-Module -Name WebAdministration)) {
    Import-Module WebAdministration -ErrorAction Stop
}

# Get all HTTPS bindings with hostnames from IIS sites
$bindings = Get-ChildItem IIS:\Sites | ForEach-Object {
    $siteName = $_.Name
    Write-Log "Scanning site: $siteName"
    
    $_.Bindings.Collection | Where-Object { 
        # Only include HTTPS bindings with hostnames
        $_.protocol -eq "https" -and 
        $_.bindingInformation.Split(":")[2] -ne "" 
    } | ForEach-Object {
        $hostname = $_.bindingInformation.Split(":")[2]
        # Validate hostname format
        if ($hostname -match "^[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?)*$") {
            $hostname
        }
    }
} | Sort-Object -Unique

if ($bindings.Count -eq 0) {
    Write-Log "No HTTPS bindings with hostnames found in IIS" "WARN"
    Write-Log "Please ensure IIS sites have HTTPS bindings configured" "WARN"
    throw "No suitable IIS bindings found for certificate generation"
}

Write-Log "Found $($bindings.Count) unique HTTPS hostnames"

# Write the bindings to a text file
$bindings | Out-File -FilePath $BindingsFile -Encoding UTF8
Write-Log "Bindings file generated: $BindingsFile" "SUCCESS"




function Read-BindingsFile {
    param([string]$FilePath)
    
    Write-Log "Reading bindings file: $FilePath"
    
    if (-not (Test-Path $FilePath)) {
        throw "Bindings file not found: $FilePath"
    }
    
    # Read all domains from file, clean up whitespace, remove duplicates, and validate format
    $domains = Get-Content $FilePath | 
    Where-Object { $_.Trim() -ne "" } |
    ForEach-Object { $_.Trim() } |
    Where-Object { $_ -match "^[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?)*$" } |
    Sort-Object -Unique
    
    Write-Log "Found $($domains.Count) unique valid domains"
    return $domains
}

function Get-FriendlyName {
    $currentDate = Get-Date
    return "ALL Dev Servers $($currentDate.ToString('yyyy-MM'))"
}

function Find-WebServerTemplate {
    Write-Log "Auto-discovering Web Server certificate template..."
    
    # List of possible template names to try
    $possibleNames = @(
        "Web Server v3",
        "WebServer v3", 
        "WebServer",
        "Web Server",
        "IISWebServer",
        "SSL Certificate"
    )
    
    foreach ($templateName in $possibleNames) {
        try {
            Write-Log "Testing template: $templateName"
            # Test the template by attempting a dry run
            Get-Certificate -Template $templateName -WhatIf -ErrorAction Stop 2>$null | Out-Null
            Write-Log "Found working template: $templateName" "SUCCESS"
            return $templateName
        }
        catch {
            Write-Log "Template '$templateName' not available" "WARN"
        }
    }
    
    # If none of the common names work, try to get available templates
    Write-Log "Attempting to discover available templates..." "WARN"
    try {
        $output = & certutil -Template 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Log "Available templates from certutil:" "INFO"
            $templates = $output | Select-String "TemplatePropCommonName" | ForEach-Object {
                if ($_.Line -match "TemplatePropCommonName = (.+)") {
                    $matches[1].Trim()
                }
            }
            
            # Look for web server related templates
            $webTemplates = $templates | Where-Object { $_ -like "*web*" -or $_ -like "*server*" -or $_ -like "*SSL*" }
            
            if ($webTemplates.Count -gt 0) {
                Write-Log "Found potential web server templates:" "INFO"
                $webTemplates | ForEach-Object { Write-Log "  - $_" "INFO" }
                Write-Log "Please run the script with -TemplateName parameter using one of the above" "WARN"
            }
        }
    }
    catch {
        Write-Log "Could not discover templates automatically" "WARN"
    }
    
    throw "No suitable Web Server certificate template found. Please specify -TemplateName parameter."
}

function Request-Certificate {
    param(
        [string[]]$DnsNames,
        [string]$Template,
        [string]$CA,
        [string]$FriendlyName
    )
    
    if ($DnsNames.Count -eq 0) {
        throw "No DNS names provided for certificate request"
    }
    
    # IMPORTANT: This creates a SINGLE MULTI-DOMAIN certificate
    # - Common Name (CN) = First domain (certificate's primary name - required field)
    # - Subject Alternative Names (SAN) = ALL domains (what makes it work for all domains)
    # The resulting certificate will be valid for ALL domains in the $DnsNames array
    
    $commonName = $DnsNames[0]  # Primary name for CN field
    Write-Log "Creating SINGLE multi-domain certificate for ALL $($DnsNames.Count) domains"
    Write-Log "Certificate Common Name (CN): $commonName"
    Write-Log "Certificate will include ALL domains as Subject Alternative Names (SANs)"
    Write-Log "Template: $Template"
    Write-Log "Friendly Name: $FriendlyName"
    
    # Log all domains that will be included in the certificate
    Write-Log "All domains to be included in certificate:"
    for ($i = 0; $i -lt $DnsNames.Count; $i++) {
        Write-Log "  $($i + 1). $($DnsNames[$i])"
    }
    
    # Create certificate request parameters for SINGLE multi-domain certificate
    $certParams = @{
        Subject           = "CN=$commonName"              # Primary name (first domain)
        DnsName           = $DnsNames                     # ALL domains as SANs - this is the key!
        CertStoreLocation = "Cert:\LocalMachine\My"
        FriendlyName      = $FriendlyName
        KeyLength         = 2048
        KeyAlgorithm      = "RSA"
        HashAlgorithm     = "SHA256"
        KeyUsage          = @("DigitalSignature", "KeyEncipherment")
        KeyExportPolicy   = "Exportable"
        Provider          = "Microsoft RSA SChannel Cryptographic Provider"
    }
    
    try {
        Write-Log "Submitting certificate request to Active Directory..."
        Write-Log "This will create ONE certificate valid for ALL domains"
        
        if ($CA) {
            Write-Log "Using specified CA: $CA"
            # Request single certificate with all domains as SANs
            $cert = Get-Certificate -Template $Template -CertStoreLocation "Cert:\LocalMachine\My" -SubjectName "CN=$commonName" -DnsName $DnsNames -Url ldap:
        }
        else {
            Write-Log "Using auto-discovery for CA"
            # Request single certificate with all domains as SANs
            $cert = Get-Certificate -Template $Template -CertStoreLocation "Cert:\LocalMachine\My" -SubjectName "CN=$commonName" -DnsName $DnsNames -Url ldap:
        }
        
        if ($cert.Status -eq "Issued") {
            Write-Log "SUCCESS: Single multi-domain certificate issued!" "SUCCESS"
            Write-Log "Thumbprint: $($cert.Certificate.Thumbprint)" "SUCCESS"
            
            # Set friendly name
            $cert.Certificate.FriendlyName = $FriendlyName
            
            Write-Log "Certificate details:" "SUCCESS"
            Write-Log "Subject: $($cert.Certificate.Subject)" "SUCCESS"
            Write-Log "Issuer: $($cert.Certificate.Issuer)" "SUCCESS"
            Write-Log "Valid From: $($cert.Certificate.NotBefore)" "SUCCESS"
            Write-Log "Valid To: $($cert.Certificate.NotAfter)" "SUCCESS"
            Write-Log "Total SAN entries: $($cert.Certificate.DnsNameList.Count)" "SUCCESS"
            Write-Log "This ONE certificate covers ALL your domains!" "SUCCESS"
            return $cert.Certificate
        }
        else {
            throw "Certificate request failed with status: $($cert.Status). Details: $($cert.StatusMessage)"
        }
    }
    catch {
        Write-Log "Certificate request failed: $($_.Exception.Message)" "ERROR"
        throw
    }
}

function Validate-Certificate {
    param([System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate, [string[]]$ExpectedDnsNames)
    
    Write-Log "Validating that the single certificate contains ALL expected domains..."
    
    $sanList = $Certificate.DnsNameList | ForEach-Object { $_.Unicode }
    $missingDns = $ExpectedDnsNames | Where-Object { $_ -notin $sanList }
    
    Write-Log "Certificate contains $($sanList.Count) DNS names"
    Write-Log "Expected $($ExpectedDnsNames.Count) DNS names"
    
    if ($missingDns.Count -eq 0) {
        Write-Log "VALIDATION SUCCESS: Certificate contains ALL expected domains!" "SUCCESS"
        return $true
    }
    else {
        Write-Log "VALIDATION FAILED: Certificate missing domains: $($missingDns -join ', ')" "ERROR"
        return $false
    }
}

function Find-IISBindings {
    param([string[]]$DomainNames, [string]$CertificateThumbprint)
    
    Write-Log "Discovering IIS sites and bindings for certificate assignment..."
    
    try {
        # Import WebAdministration module if not already loaded
        if (-not (Get-Module -Name WebAdministration)) {
            Import-Module WebAdministration -ErrorAction Stop
            Write-Log "WebAdministration module imported successfully"
        }
        
        # Get all IIS sites using WebAdministration module
        $sites = Get-Website
        Write-Log "Found $($sites.Count) IIS sites"
        
        $bindingsToUpdate = @()
        
        foreach ($site in $sites) {
            Write-Log "Checking site: $($site.Name)"
            
            # Get HTTPS bindings for this site using WebAdministration
            $httpsBindings = Get-WebBinding -Name $site.Name | Where-Object { $_.protocol -eq "https" }
            
            foreach ($binding in $httpsBindings) {
                $bindingInfo = $binding.bindingInformation
                # Extract hostname from binding info (format: *:443:hostname or IP:443:hostname)
                if ($bindingInfo -match ":443:(.+)$") {
                    $hostname = $matches[1]
                    
                    # Check if this hostname matches any of our domains
                    if ($hostname -in $DomainNames) {
                        $bindingToUpdate = [PSCustomObject]@{
                            SiteName           = $site.Name
                            Hostname           = $hostname
                            BindingInformation = $bindingInfo
                            CurrentThumbprint  = $null  # Will be determined during update
                            Protocol           = $binding.protocol
                        }
                        $bindingsToUpdate += $bindingToUpdate
                        Write-Log "Found matching binding: $($site.Name) -> $hostname" "SUCCESS"
                    }
                }
            }
        }
        
        Write-Log "Found $($bindingsToUpdate.Count) HTTPS bindings to update"
        return $bindingsToUpdate
        
    }
    catch {
        Write-Log "Error discovering IIS bindings: $($_.Exception.Message)" "ERROR"
        throw
    }
}

function Update-IISCertificateBindings {
    param(
        [array]$BindingsToUpdate,
        [string]$NewCertificateThumbprint
    )
    
    Write-Log "Updating IIS certificate bindings with new certificate..."
    Write-Log "New certificate thumbprint: $NewCertificateThumbprint"
    
    $successCount = 0
    $failureCount = 0
    
    foreach ($binding in $BindingsToUpdate) {
        try {
            Write-Log "Updating binding: $($binding.SiteName) -> $($binding.Hostname)"
            
            # Use the correct approach for updating certificate binding
            try {
                # Parse the binding information to get IP and port
                if ($binding.BindingInformation -match "(.+):(\d+):(.*)") {
                    $ip = if ($matches[1] -eq "*") { "0.0.0.0" } else { $matches[1] }
                    $port = $matches[2]
                    $hostname = $matches[3]
                    
                    # Use WebAdministration cmdlets to update the certificate
                    # First, get the existing binding
                    $existingBinding = Get-WebBinding -Name $binding.SiteName -Protocol "https" | Where-Object { 
                        $_.bindingInformation -eq $binding.BindingInformation 
                    }
                    
                    if ($existingBinding) {
                        # Remove and recreate the binding with the new certificate
                        Remove-WebBinding -Name $binding.SiteName -Protocol "https" -HostHeader $hostname -Port $port
                        
                        # Create new binding with certificate
                        New-WebBinding -Name $binding.SiteName -Protocol "https" -HostHeader $hostname -Port $port -SslFlags 1
                        
                        # Get the binding again and set the certificate
                        $newBinding = Get-WebBinding -Name $binding.SiteName -Protocol "https" | Where-Object { 
                            $_.bindingInformation -like "*:$port`:$hostname" 
                        }
                        
                        if ($newBinding) {
                            # Use netsh to bind the certificate (most reliable method)
                            $netshCmd = "netsh http add sslcert hostnameport=${hostname}:$port certhash=$NewCertificateThumbprint appid={4dc3e181-e14b-4a21-b022-59fc669b0914} certstorename=MY"
                            
                            # Remove existing SSL binding first
                            & netsh http delete sslcert hostnameport="${hostname}:$port" 2>$null
                            
                            # Add new SSL binding
                            $netshResult = & cmd /c $netshCmd 2>&1
                            
                            if ($LASTEXITCODE -eq 0) {
                                Write-Log "Successfully updated certificate for $($binding.SiteName) -> $($binding.Hostname)" "SUCCESS"
                                $successCount++
                            }
                            else {
                                Write-Log "netsh failed for $($binding.SiteName) -> $($binding.Hostname): $netshResult" "ERROR"
                                $failureCount++
                            }
                        }
                        else {
                            Write-Log "Could not recreate binding for $($binding.SiteName) -> $($binding.Hostname)" "ERROR"
                            $failureCount++
                        }
                    }
                    else {
                        Write-Log "Could not find existing binding for $($binding.SiteName) -> $($binding.Hostname)" "ERROR"
                        $failureCount++
                    }
                }
                else {
                    Write-Log "Could not parse binding information for $($binding.SiteName) -> $($binding.Hostname)" "ERROR"
                    $failureCount++
                }
            }
            catch {
                Write-Log "Failed to update binding: $($_.Exception.Message)" "ERROR"
                $failureCount++
            }
            
        }
        catch {
            Write-Log "Failed to update binding $($binding.SiteName) -> $($binding.Hostname): $($_.Exception.Message)" "ERROR"
            $failureCount++
        }
    }
    
    Write-Log "Certificate binding update completed: $successCount success, $failureCount failures" $(if ($failureCount -eq 0) { "SUCCESS" } else { "WARN" })
    
    return @{
        SuccessCount  = $successCount
        FailureCount  = $failureCount
        TotalBindings = $BindingsToUpdate.Count
    }
}

function Validate-IISBindings {
    param([array]$UpdatedBindings, [string]$ExpectedThumbprint)
    
    Write-Log "Validating IIS certificate bindings..."
    
    $validationResults = @()
    
    foreach ($binding in $UpdatedBindings) {
        try {
            # Validate using netsh to check the SSL certificate binding
            $hostnameport = "$($binding.Hostname):443"
            $netshResult = & netsh http show sslcert hostnameport=$hostnameport 2>$null
            
            $thumbprintMatch = $false
            if ($netshResult -and ($netshResult | Select-String "Certificate Hash")) {
                $certHashLine = $netshResult | Select-String "Certificate Hash"
                if ($certHashLine -and $certHashLine.Line -like "*$ExpectedThumbprint*") {
                    $thumbprintMatch = $true
                }
            }
            
            if ($thumbprintMatch) {
                Write-Log "Binding validation success: $($binding.SiteName) -> $($binding.Hostname)" "SUCCESS"
                $validationResults += $true
            }
            else {
                Write-Log "Binding validation failed: $($binding.SiteName) -> $($binding.Hostname)" "ERROR"
                $validationResults += $false
            }
        }
        catch {
            Write-Log "Binding validation error: $($binding.SiteName) -> $($binding.Hostname): $($_.Exception.Message)" "ERROR"
            $validationResults += $false
        }
    }
    
    $successCount = ($validationResults | Where-Object { $_ -eq $true }).Count
    $totalCount = $validationResults.Count
    
    Write-Log "IIS binding validation: $successCount/$totalCount bindings correctly configured" $(if ($successCount -eq $totalCount) { "SUCCESS" } else { "WARN" })
    
    return $successCount -eq $totalCount
}

function Generate-Report {
    param(
        [array]$BindingsToUpdate,
        [string]$NewCertificateThumbprint,
        [string]$NewCertificateFriendlyName,
        [hashtable]$UpdateResults
    )
    
    Write-Log "Generating certificate update report..."
    
    $reportPath = Join-Path $PSScriptRoot "Report.txt"
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    
    $reportContent = @()
    $reportContent += "================================================================"
    $reportContent += "IIS Certificate Update Report"
    $reportContent += "================================================================"
    $reportContent += "Generated: $timestamp"
    $reportContent += "New Certificate: $NewCertificateFriendlyName"
    $reportContent += "New Certificate Thumbprint: $NewCertificateThumbprint"
    $reportContent += "Total Bindings Processed: $($BindingsToUpdate.Count)"
    $reportContent += "Successful Updates: $($UpdateResults.SuccessCount)"
    $reportContent += "Failed Updates: $($UpdateResults.FailureCount)"
    $reportContent += "================================================================"
    $reportContent += ""
    
    # Group bindings by site name for better organization
    $bindingsBySite = $BindingsToUpdate | Group-Object SiteName
    
    foreach ($siteGroup in $bindingsBySite) {
        $siteName = $siteGroup.Name
        $reportContent += "IIS Site Name: $siteName"
        
        foreach ($binding in $siteGroup.Group) {
            $oldCert = if ($binding.CurrentThumbprint) { $binding.CurrentThumbprint } else { "No Certificate" }
            $status = ""
            
            # Check if this binding was successfully updated
            try {
                $site = Get-IISSite -Name $binding.SiteName
                $httpsBinding = $site.Bindings | Where-Object { 
                    $_.Protocol -eq "https" -and $_.BindingInformation -eq $binding.BindingInformation 
                }
                
                if ($httpsBinding -and $httpsBinding.CertificateHash -eq $NewCertificateThumbprint) {
                    $status = " - SUCCESS"
                }
                else {
                    $status = " - FAILED"
                }
            }
            catch {
                $status = " - ERROR"
            }
            
            $reportContent += "  - $($binding.Hostname): $oldCert is updated to $NewCertificateThumbprint$status"
        }
        $reportContent += ""
    }
    
    # Add summary section
    $reportContent += "================================================================"
    $reportContent += "SUMMARY"
    $reportContent += "================================================================"
    
    if ($UpdateResults.FailureCount -eq 0) {
        $reportContent += "Status: ALL BINDINGS SUCCESSFULLY UPDATED"
    }
    else {
        $reportContent += "Status: PARTIAL SUCCESS - Some bindings failed to update"
        $reportContent += "Please manually check and update the failed bindings if needed"
    }
    
    $reportContent += "================================================================"
    
    # Write report to file
    try {
        $reportContent | Out-File -FilePath $reportPath -Encoding UTF8
        Write-Log "Report saved to: $reportPath" "SUCCESS"
        return $reportPath
    }
    catch {
        Write-Log "Failed to save report: $($_.Exception.Message)" "ERROR"
        return $null
    }
}

# Main execution
try {
    Write-Log "Starting IIS Certificate Request Process" "SUCCESS"
    Write-Log "GOAL: Create ONE multi-domain certificate for ALL domains in IIS_Bindings.txt" "SUCCESS"
    Write-Log "PowerShell Version: $($PSVersionTable.PSVersion)"
    Write-Log "Current User: $($env:USERNAME)"
    Write-Log "Computer: $($env:COMPUTERNAME)"
    
    # Check if PKI module is available
    if (-not (Get-Module -ListAvailable -Name PKI)) {
        Write-Log "PKI module not found. Attempting to import..." "WARN"
        Import-Module PKI -ErrorAction Stop
    }
    
    # Read and process bindings file - this gets ALL domains for the single certificate
    $domains = Read-BindingsFile -FilePath $BindingsFile
    
    if ($domains.Count -eq 0) {
        throw "No valid domains found in bindings file"
    }
    
    Write-Log "Will create ONE certificate covering all $($domains.Count) domains" "SUCCESS"
    
    # Auto-discover template name if not provided
    if ([string]::IsNullOrEmpty($TemplateName)) {
        $TemplateName = Find-WebServerTemplate
    }
    else {
        Write-Log "Using specified template: $TemplateName"
    }
    
    # Generate friendly name
    $friendlyName = Get-FriendlyName
    
    # Request single multi-domain certificate with ALL domains as SANs
    $certificate = Request-Certificate -DnsNames $domains -Template $TemplateName -CA $CertificateAuthority -FriendlyName $friendlyName
    
    # Validate that the single certificate contains all expected domains
    $isValid = Validate-Certificate -Certificate $certificate -ExpectedDnsNames $domains
    
    if ($isValid) {
        Write-Log "SUCCESS: Multi-domain certificate request completed!" "SUCCESS"
        Write-Log "Certificate installed in Local Machine Personal store" "SUCCESS"
        Write-Log "Thumbprint: $($certificate.Thumbprint)" "SUCCESS"
        Write-Log "This ONE certificate is valid for ALL $($domains.Count) domains!" "SUCCESS"
        
        # Now update IIS bindings with the new certificate
        Write-Log "Starting IIS binding update process..." "SUCCESS"
        
        # Initialize variables outside try block for proper scope
        $bindingsToUpdate = @()
        $updateResults = [hashtable]@{ 
            SuccessCount  = 0
            FailureCount  = 0
            TotalBindings = 0
        }
        
        try {
            # Check if WebAdministration module is available
            if (-not (Get-Module -ListAvailable -Name WebAdministration)) {
                Write-Log "WebAdministration module not found. Attempting to import..." "WARN"
                Import-Module WebAdministration -ErrorAction Stop
            }
            
            # Find IIS bindings that match our domains
            $bindingsToUpdate = Find-IISBindings -DomainNames $domains -CertificateThumbprint $certificate.Thumbprint
            
            if ($bindingsToUpdate.Count -eq 0) {
                Write-Log "No matching IIS HTTPS bindings found for the domains in the certificate" "WARN"
                Write-Log "The certificate is installed and ready for manual assignment to IIS bindings" "INFO"
            }
            else {
                # Update the certificate bindings
                $updateResults = Update-IISCertificateBindings -BindingsToUpdate $bindingsToUpdate -NewCertificateThumbprint $certificate.Thumbprint
                
                # Validate the binding updates
                $bindingValidation = Validate-IISBindings -UpdatedBindings $bindingsToUpdate -ExpectedThumbprint $certificate.Thumbprint
                
                if ($bindingValidation -and $updateResults.FailureCount -eq 0) {
                    Write-Log "SUCCESS: Certificate successfully assigned to all $($updateResults.SuccessCount) IIS bindings!" "SUCCESS"
                }
                else {
                    Write-Log "PARTIAL SUCCESS: Certificate assigned to $($updateResults.SuccessCount)/$($updateResults.TotalBindings) IIS bindings" "WARN"
                    if ($updateResults.FailureCount -gt 0) {
                        Write-Log "Please check the failed bindings and assign the certificate manually if needed" "WARN"
                    }
                }
                
                # Report will be generated after try/catch block
            }
            
        }
        catch {
            Write-Log "IIS binding update failed: $($_.Exception.Message)" "ERROR"
            Write-Log "Certificate is installed but you'll need to manually assign it to IIS bindings" "WARN"
            
            # Update the results to reflect failure
            $updateResults = [hashtable]@{
                SuccessCount  = 0
                FailureCount  = $bindingsToUpdate.Count
                TotalBindings = $bindingsToUpdate.Count
            }
        }
        
        # Generate report after all operations (success or failure)
        if ($bindingsToUpdate.Count -gt 0) {
            try {
                # Ensure updateResults is a proper hashtable
                if ($updateResults -isnot [hashtable]) {
                    Write-Log "Converting updateResults to hashtable for report generation" "WARN"
                    $updateResults = [hashtable]@{
                        SuccessCount  = if ($updateResults.SuccessCount) { $updateResults.SuccessCount } else { 0 }
                        FailureCount  = if ($updateResults.FailureCount) { $updateResults.FailureCount } else { $bindingsToUpdate.Count }
                        TotalBindings = $bindingsToUpdate.Count
                    }
                }
                
                $reportPath = Generate-Report -BindingsToUpdate $bindingsToUpdate -NewCertificateThumbprint $certificate.Thumbprint -NewCertificateFriendlyName $friendlyName -UpdateResults $updateResults
                if ($reportPath) {
                    Write-Log "Certificate update report available at: $reportPath" "SUCCESS"
                }
            }
            catch {
                Write-Log "Failed to generate report: $($_.Exception.Message)" "ERROR"
                Write-Log "UpdateResults type: $($updateResults.GetType().FullName)" "ERROR"
            }
        }
        
    }
    else {
        Write-Log "Certificate request completed but validation failed" "WARN"
    }
}
catch {
    Write-Log "Script execution failed: $($_.Exception.Message)" "ERROR"
    Write-Log "Stack trace: $($_.Exception.StackTrace)" "ERROR"
    exit 1
}

Write-Log "Script execution completed" "SUCCESS"


