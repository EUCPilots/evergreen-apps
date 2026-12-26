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

    $feed = Invoke-EvergreenRestMethod -Uri $res.Get.Uri -ContentType "application/xml" -ErrorAction "Stop"
    $version = [System.String] $feed.XML_DIZ_INFO.Program_Info.Program_Version
    $uri = [System.String] $feed.XML_DIZ_INFO.Web_Info.Download_URLs.Primary_Download_URL
    if ($version -notmatch '^\d+\.\d+\.\d+$' -or $uri -cne $res.Get.Installer.Replace("#version", $version)) {
        throw "The FileCat PAD did not contain a matching stable installer on FileCat.eu."
    }

    Write-Output -InputObject ([PSCustomObject] @{
        Version      = $version
        Architecture = "x64"
        Type         = "exe"
        URI          = $uri
    })
}
