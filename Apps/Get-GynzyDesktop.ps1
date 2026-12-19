function Get-GynzyDesktop {
    <#
        .SYNOPSIS
            Returns the latest Gynzy Desktop version number and download.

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

    # Get the latest update feed and extract the version number
    $UpdateFeed = Invoke-EvergreenRestMethod -Uri $res.Get.Update.Uri
    $Version = [RegEx]::Match($UpdateFeed, $res.Get.Update.MatchVersion).Groups[1].Value

    # Return a PSCustomObject for each download URI
    foreach ($Uri in $res.Get.Download.Uri) {
        [PSCustomObject]@{
            Version      = $Version
            Architecture = $res.Get.Download.Architecture
            Type         = Get-FileType -File $Uri
            URI          = $Uri
        }
    }
}
