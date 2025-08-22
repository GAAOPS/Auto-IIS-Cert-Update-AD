# Product Requirements Document (PRD)
## IIS Certificate Request Automation Script

### Overview
A PowerShell script that automates the process of requesting SSL certificates from Active Directory Certificate Services for multiple IIS bindings using a single SAN (Subject Alternative Name) certificate.

### Business Requirements
- **Objective**: Automate certificate enrollment for development servers to reduce manual overhead
- **Scope**: Support multiple domain names from IIS bindings in a single certificate request
- **Template**: Use "Web Server v3" certificate template for enrollment
- **Policy**: Utilize Active Directory Enrollment Policy for certificate requests

### Technical Requirements

#### Input
- **Source File**: `IIS_Bindings.txt` (auto-generated from live IIS configuration)
- **Format**: One FQDN per line (e.g., `dev1.preview.company.com`)
- **Content**: HTTPS hostnames extracted from current IIS sites
- **Auto-Generation**: Script automatically discovers and extracts HTTPS bindings from IIS

#### Certificate Specifications
- **Template**: WebServerv3 (auto-discovered from available AD templates)
- **Common Name (CN)**: First domain from the bindings file
- **Subject Alternative Names (SAN)**: All domains from the bindings file as DNS entries
- **Friendly Name**: Format `"ALL Dev Servers YYYY-MM"` (e.g., "ALL Dev Servers 2025-08")

#### Functional Requirements
1. **IIS Discovery & File Generation**
   - Auto-scan all IIS sites for HTTPS bindings
   - Extract hostnames from HTTPS bindings only
   - Validate hostname format and remove invalid entries
   - Generate `IIS_Bindings.txt` in script directory
   - Deduplicate entries automatically

2. **Template Discovery**
   - Auto-discover available certificate templates from AD
   - Test template availability before certificate request
   - Fall back to specified template or common template names

3. **Certificate Request**
   - Generate certificate request using WebServerv3 template
   - Set CN to first valid domain
   - Add all domains as DNS SANs
   - Apply friendly name with current year-month

4. **Active Directory Integration**
   - Use configured AD enrollment policy
   - Submit request through PowerShell certificate cmdlets
   - Handle enrollment authentication automatically

#### Technical Constraints
- **Platform**: Windows Server with AD Certificate Services
- **Authentication**: Current user context with enrollment permissions
- **PowerShell Version**: 5.1+ (Windows PowerShell with PKI module)

#### Output Requirements
- **Success**: Certificate installed in local machine store
- **IIS Integration**: Certificate automatically assigned to IIS bindings using netsh
- **Report Generation**: Detailed `Report.txt` file with binding update status
- **Logging**: Comprehensive progress and error reporting
- **Validation**: Verify certificate contains all expected SANs and bindings are updated

#### IIS Binding Management
1. **Site Discovery**
   - Use WebAdministration module to scan IIS sites
   - Match domains to existing HTTPS bindings in IIS
   - Handle multiple sites with same domain patterns

2. **Certificate Assignment**
   - Use netsh commands for reliable SSL certificate binding
   - Update certificate for each hostname:port combination
   - Handle SNI (Server Name Indication) bindings properly
   - Remove existing SSL bindings before adding new ones

3. **Validation**
   - Use netsh to verify certificate assignments
   - Validate certificate thumbprint matches expected value
   - Generate comprehensive report of all binding updates

4. **Report Generation**
   - Create detailed `Report.txt` in script directory
   - Show old vs new certificate for each binding
   - Include success/failure status for each operation
   - Provide summary statistics

### Implementation Notes
- Use PowerShell PKI module for certificate operations (`Get-Certificate`)
- Use WebAdministration module for IIS discovery (`Get-Website`, `Get-WebBinding`)
- Use netsh commands for SSL certificate binding (most reliable method)
- Leverage Active Directory enrollment policy for certificate enrollment
- Auto-discover certificate templates using certutil and template testing
- Generate bindings file automatically from live IIS configuration
- Handle potential enrollment and IIS binding errors gracefully
- Provide comprehensive logging and detailed reporting
- Use PowerShell 5.1 compatible methods for maximum compatibility

### Acceptance Criteria
1. **Auto-Discovery**: Script automatically discovers all HTTPS bindings from IIS
2. **File Generation**: Creates `IIS_Bindings.txt` with valid hostnames only
3. **Template Discovery**: Auto-discovers and uses correct certificate template (WebServerv3)
4. **Certificate Request**: Includes all domains as SANs with proper CN and friendly name
5. **Certificate Installation**: Successfully enrolls and installs in Local Machine Personal store
6. **IIS Integration**: Finds and updates all matching HTTPS bindings using netsh
7. **Validation**: Confirms all certificate bindings are correctly assigned
8. **Report Generation**: Creates detailed `Report.txt` with complete binding status
9. **Error Handling**: Comprehensive error handling for all operations
10. **Automation**: Process completes without manual file creation or intervention
11. **Reliability**: Uses netsh for certificate binding (most reliable method)
12. **Compatibility**: Works with PowerShell 5.1+ and Windows Server environments