function Get-DellCommandECMI {
    <#
        .SYNOPSIS
            Returns Dell Command | Endpoint Configure for Microsoft Intune releases from Dell's precedence catalog.

        .NOTES
            Author: Adrian Scott

            Downloads and expands PrecedenceCatalog.cab, then returns matching
            Dell Command | Endpoint Configure for Microsoft Intune packages with version, release date, SHA256,
            channel, architecture, file type and download URI.
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (Get-FunctionResource -AppName ("$($MyInvocation.MyCommand)".Split("-"))[1])
    )

    # Prepare temporary paths for catalog extraction
    $TempPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ([System.Guid]::NewGuid().Guid)
    $CabPath = Join-Path -Path $TempPath -ChildPath "DCUCab"
    $XmlPath = Join-Path -Path $TempPath -ChildPath "DCUXml"
    $CatalogCab = Join-Path -Path $CabPath -ChildPath $res.Get.Update.CatalogFile
    $CatalogXmlFile = Join-Path -Path $XmlPath -ChildPath $res.Get.Update.CatalogXml
    Write-Verbose  -Message "$($MyInvocation.MyCommand): Temp Path  = $($TempPath)"

    try {
        # Download and expand the Dell Update Catalog CAB file
        Write-Verbose  -Message "$($MyInvocation.MyCommand): Downloading Dell Update Catalog (.cab)"
        $CabFile = Save-File -Uri $res.Get.Update.Uri
        
        # Expand the downloaded CAB archive to extract the XML catalog
        $Files = Expand-CabArchive -Path $CabFile.FullName -DestinationPath $CabFile.DirectoryName

        # Log the number of files expanded from the CAB archive
        Write-Verbose -Message "$($MyInvocation.MyCommand): $($Files.Count) files expanded."
        $CatalogXmlFile = $Files | Where-Object { $_ -match $res.Get.Update.CatalogXmlFile }

        Write-Verbose  -Message "$($MyInvocation.MyCommand): Reading Dell Update Catalog (from `"$CatalogXmlFile`")"
        [xml]$Catalog = Get-Content -LiteralPath $CatalogXmlFile -Raw -ErrorAction "Stop"

        # Namespace-independent selection makes the parser tolerant of Dell schema changes.
        $Packages = $Catalog.SelectNodes('//*[local-name()="SoftwareComponent"]')

        foreach ($Package in $Packages) {
            $Path = [string]$Package.path

            if ([string]::IsNullOrWhiteSpace($Path)) {
                $PathNode = $Package.SelectSingleNode('./*[local-name()="Path"]')
                $Path = [string]$PathNode.InnerText
            }

            $FileName = [System.IO.Path]::GetFileName($Path)

            if ($FileName -notmatch $res.Get.Update.PackagePattern) {
                continue
            }

            $HashNode = $Package.SelectSingleNode(
                './/*[local-name()="Hash" and translate(@algorithm, "abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ")="SHA256"]'
            )

            $Architecture = if ($FileName -match '_WINARM64_') {
                'arm64'
            }
            elseif ($FileName -match '_WIN64_') {
                'x64'
            }
            else {
                'Unknown'
            }

            if ($Path -match '^https?://') {
                $Uri = $Path
            }
            else {
                $Uri = [System.Uri]::new(
                    [System.Uri]$res.Get.Update.BaseUri,
                    $Path.TrimStart('/', '\')
                ).AbsoluteUri
            }

            $StartDate = $null
            if (-not [string]::IsNullOrWhiteSpace([string]$Package.releaseDate)) {
                $ParsedDate = [datetime]::MinValue
                if ([datetime]::TryParse(
                        [string]$Package.releaseDate,
                        [System.Globalization.CultureInfo]::InvariantCulture,
                        [System.Globalization.DateTimeStyles]::AllowWhiteSpaces,
                        [ref]$ParsedDate
                    )) {
                    $StartDate = $ParsedDate.ToString('yyyy-MM-dd')
                }
                else {
                    $StartDate = [string]$Package.releaseDate
                }
            }

            [PSCustomObject]@{
                Version      = [string]$Package.vendorVersion
                StartDate    = $StartDate
                SHA256       = if ($null -ne $HashNode) { $HashNode.InnerText.Trim() } else { $null }
                Architecture = Get-Architecture -String $Architecture
                Type         = Get-FileType -File $Uri
                URI          = $Uri
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $TempPath) {
            # Final Cleanup
            Write-Verbose  -Message "$($MyInvocation.MyCommand): Cleaning up..."
            # Get-ChildItem -Path $TempPath -Recurse
            Remove-Item -LiteralPath $TempPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
