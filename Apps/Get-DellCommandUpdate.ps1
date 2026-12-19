function Get-DellCommandUpdate {
    <#
        .SYNOPSIS
            Returns Dell Command | Update releases from Dell's precedence catalog.

        .NOTES
            Author: Adrian Scott

            Downloads and expands PrecedenceCatalog.cab, then returns matching
            Dell Command | Update packages with version, release date, SHA256,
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
            $PathNode = $Package.SelectSingleNode(
                $res.Get.Update.HashXPath1
            )
            $Path = [string]$PathNode.InnerText
        }

        # Extract the file name from the path for further processing
        $FileName = [System.IO.Path]::GetFileName($Path)

        # Ignore packages that are not Dell Command | Update based on the file name pattern.
        if ($FileName -notmatch $res.Get.Update.PackagePattern) {
            continue
        }

        # Dell may publish multiple Dell Command | Update packages.
        # Only return packages applicable to the OptiPlex product family.
        $OptiPlexBrand = $Package.SelectSingleNode(
            $res.Get.Update.HashXPath2
        )

        # Skip packages that are not part of the OptiPlex product family
        if ($null -eq $OptiPlexBrand) {
            Write-Verbose -Message "$($MyInvocation.MyCommand):  Skipping non-OptiPlex package: $FileName"
            continue
        }

        # Log that an OptiPlex package has been found
        Write-Verbose -Message "$($MyInvocation.MyCommand):  OptiPlex package found: $FileName"
        $HashNode = $Package.SelectSingleNode(
            $res.Get.Update.HashXPath3
        )

        # Determine the channel based on the file name
        $Channel = if ($FileName -match '^Dell-Command-Update-Windows-Universal-Application_') {
            'Universal'
        }
        else {
            'Classic'
        }

        # Determine the full download URI for the package
        if ($Path -match '^https?://') {
            $Uri = $Path
        }
        else {
            $Uri = [System.Uri]::new(
                [System.Uri]$res.Get.Update.BaseUri,
                $Path.TrimStart('/', '\')
            ).AbsoluteUri
        }

        # Construct and output the PSCustomObject with package details
        [PSCustomObject]@{
            Version      = [string]$Package.vendorVersion
            Date         = ConvertTo-DateTime -DateTime $Package.releaseDate
            Channel      = $Channel
            Sha256       = if ($null -ne $HashNode) { $HashNode.InnerText.Trim() } else { $null }
            Architecture = Get-Architecture -String ($FileName -replace '_WINARM64_', '_arm64_')
            Type         = Get-FileType -File $Uri
            URI          = $Uri
        }
    }
}
