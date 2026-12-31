function Get-FileCat {
    <#
        .SYNOPSIS
            Returns the latest FileCat Windows x64 installer version and URL.
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (Get-FunctionResource -AppName "FileCat")
    )

    # Retrieve the latest FileCat version and download URI from the PAD feed.
    $UpdateFeed = Invoke-EvergreenRestMethod -Uri $res.Get.Update.Uri -ContentType $res.Get.Update.ContentType

    # Ensure the update feed contains the expected XML structure.
    $Version = [System.String] $UpdateFeed.XML_DIZ_INFO.Program_Info.Program_Version
    $Uri = [System.String] $UpdateFeed.XML_DIZ_INFO.Web_Info.Download_URLs.Primary_Download_URL

    # Extract the release month, day, and year from the update feed.
    $Month = [System.String] $UpdateFeed.XML_DIZ_INFO.Program_Info.Program_Release_Month
    $Day = [System.String] $UpdateFeed.XML_DIZ_INFO.Program_Info.Program_Release_Day
    $Year = [System.String] $UpdateFeed.XML_DIZ_INFO.Program_Info.Program_Release_Year

    # Replace the version placeholder in the download URI with the actual version.
    if ($Version -notmatch '^\d+\.\d+\.\d+$' -or $Uri -cne $res.Get.Download.Uri.Replace("#version", $Version)) {
        throw "The FileCat PAD did not contain a matching stable installer on FileCat.eu."
    }

    # Replace the version placeholder in the URI with the actual version.
    Write-Output -InputObject ([PSCustomObject] @{
            Version      = $Version
            Date         = ConvertTo-DateTime -DateTime "$Year-$Month-$Day"
            Architecture = Get-Architecture -String $Uri
            Type         = Get-FileType -File $Uri
            URI          = $Uri
        })
}
