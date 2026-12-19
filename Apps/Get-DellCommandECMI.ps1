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

    # Download and expand the Dell Update Catalog CAB file
    Write-Verbose  -Message "$($MyInvocation.MyCommand): Downloading Dell Update Catalog (.cab)"
    $CabFile = Save-File -Uri $res.Get.Update.Uri
        
    # Expand the downloaded CAB archive to extract the XML catalog
    $Files = Expand-CabArchive -Path $CabFile.FullName -DestinationPath (Join-Path -Path $CabFile.DirectoryName -ChildPath $CabFile.BaseName)

    # Log the number of files expanded from the CAB archive
    Write-Verbose -Message "$($MyInvocation.MyCommand): $($Files.Count) files expanded."
    $CatalogXmlFile = $Files | Where-Object { $_ -match $res.Get.Update.CatalogXmlFile }

    Write-Verbose -Message "$($MyInvocation.MyCommand): Reading Dell Update Catalog (from `"$CatalogXmlFile`")"
    [xml]$Catalog = Get-Content -LiteralPath $CatalogXmlFile -Raw -ErrorAction "Stop"

    # Namespace-independent selection makes the parser tolerant of Dell schema changes.
    $Packages = $Catalog.SelectNodes('//*[local-name()="SoftwareComponent"]')
    foreach ($Package in $Packages) {

        # Extract the path to the package file from the XML node
        $Path = [string]$Package.path
        if ([string]::IsNullOrWhiteSpace($Path)) {
            $PathNode = $Package.SelectSingleNode('./*[local-name()="Path"]')
            $Path = [string]$PathNode.InnerText
        }

        # Extract the file name from the path for further processing
        $FileName = [System.IO.Path]::GetFileName($Path)
        if ($FileName -notmatch $res.Get.Update.PackagePattern) {
            continue
        }
        Write-Verbose -Message "$($MyInvocation.MyCommand): Processing package file '$FileName'"

        # Attempt to locate the SHA256 hash node within the XML package node
        $HashNode = $Package.SelectSingleNode(
            $res.Get.Update.HashXPath
        )

        # Ensure that the hash node was found and log a warning if not
        if ($Path -match '^https?://') {
            $Uri = $Path
        }
        else {
            $Uri = [System.Uri]::new(
                [System.Uri]$res.Get.Update.BaseUri,
                $Path.TrimStart('/', '\')
            ).AbsoluteUri
        }

        # Construct the output object with relevant package information
        [PSCustomObject]@{
            Version      = [string]$Package.vendorVersion
            Date         = ConvertTo-DateTime -DateTime $Package.releaseDate
            Sha256       = if ($null -ne $HashNode) { $HashNode.InnerText.Trim() } else { $null }
            Architecture = Get-Architecture -String ($FileName -replace '_WINARM64_', '_arm64_')
            Type         = Get-FileType -File $Uri
            URI          = $Uri
        }
    }
}
