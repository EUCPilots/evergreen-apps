function Get-AmazonWorkSpacesClient {
    <#
        .SYNOPSIS
	    Returns the latest Amazon WorkSpaces client for Windows (x64).

        .DESCRIPTION
	    Reads the Sparkle/WinSparkle appcast feed used by the client's auto-update check and
	    returns the latest release: version, release date, download URI, file type and architecture.

        .NOTES
	    Author: Adrian Scott
	    The feed URL is read from Manifests\AmazonWorkspacesClient.json (Get.Update.Uri).
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (Get-FunctionResource -AppName ("$($MyInvocation.MyCommand)".Split("-"))[1])
    )

    # Get the appcast feed
    $params = @{
        Uri = $res.Get.Update.Uri
    }
    $Content = Invoke-EvergreenRestMethod @params

    # Get the download URI
    $Uri = $Content.enclosure.url

    # Get the version from the Sparkle namespace
    $Version = $Content.enclosure.GetAttribute(
        "version",
        "http://www.andymatuschak.org/xml-namespaces/sparkle"
    )

    # Get the release date (A direct [DateTime] cast does not reliably recognise timezone abbreviations such as PST)
    $Date = [DateTime]::ParseExact(
        ($Content.pubDate -replace '\s+\S+\s+(\d{4})$', ' $1'),
        'ddd MMM dd HH:mm:ss yyyy',
        [Globalization.CultureInfo]::InvariantCulture
    ).ToString('yyyy-MM-dd')

    # Output the Evergreen application object
    [PSCustomObject] @{
        Version      = $Version
        Date         = $Date
        Type         = Get-FileType -File $Uri
        Architecture = Get-Architecture -String $res.Get.Download.Architecture
        Uri          = $Uri
    }
}
