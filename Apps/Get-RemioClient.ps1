function Get-RemioClient {
    <#
        .SYNOPSIS
            Get the current version and download URL for Remio Client.

        .NOTES
            Author: Aaron Parker
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (Get-FunctionResource -AppName ("$($MyInvocation.MyCommand)".Split("-"))[1])
    )

    # Get the update feed for Remio Client from the specified URI.
    $UpdateFeed = Invoke-EvergreenRestMethod -Uri $res.Get.Update.Uri

    # Select the first item from the update feed. This should be the latest update.
    $LatestUpdate = $UpdateFeed | Select-Object -First 1

    # Iterate over each enclosure in the latest update.
    foreach ($item in $LatestUpdate.enclosure) {
        [PSCustomObject] @{
            Version      = $item.shortVersionString
            Date         = ConvertTo-DateTime -DateTime $LatestUpdate.pubDate
            Architecture = Get-Architecture -String $item.url
            Type         = Get-FileType -File $item.url
            URI          = $item.url
        }
    }
}
