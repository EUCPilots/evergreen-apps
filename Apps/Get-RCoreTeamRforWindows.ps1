function Get-RCoreTeamRforWindows {
    <#
        .SYNOPSIS
            Get the current version, release date, download URL and
            MD5 checksum for R for Windows.

        .NOTES
            Authors: Aaron Parker & Adrian Scott
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseSingularNouns", "", Justification = "Product name is a plural")]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (Get-FunctionResource -AppName ("$($MyInvocation.MyCommand)".Split("-"))[1])
    )

    # Read the RCoreTeamRforWindows version from the YML source
    $params = @{
        Uri = $res.Get.Update.Uri
        Raw = $true
    }
    $Content = Invoke-EvergreenWebRequest @params

    if ($null -ne $Content) {
        try {
            $Version = [version]([RegEx]::Match($Content, $res.Get.Update.MatchVersion).Captures.Groups[1].Value)
        }
        catch {
            $Version = "Latest"
        }

        # Extract the release date.
        try {
            $Date = [DateTime]([RegEx]::Match($Content, $res.Get.Update.MatchDate, [System.Text.RegularExpressions.RegexOptions]::Multiline).Captures.Groups[1].Value)
            $Date = $Date.ToString("yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
        }
        catch {
            $Date = $null
        }

        # Follow the download link.
        try {
            $Content = Invoke-EvergreenWebRequest -Uri $res.Get.Download.Uri
            $File = [RegEx]::Match($Content, $res.Get.Download.MatchFile).Captures.Groups[1].Value
            $Url = $res.Get.Download.Uri -replace $res.Get.Download.ReplaceText, $File
        }
        catch {
            $Url = $res.Get.Download.Uri
        }

        # Construct the version-specific checksum URI.
        $ChecksumUri = $res.Get.Download.ChecksumUri -replace '#version', $Version

        # Retrieve and extract the MD5 checksum.
        try {
            $ChecksumContent = Invoke-EvergreenWebRequest -Uri $ChecksumUri
	    
            $MD5 = [RegEx]::Match($ChecksumContent, $res.Get.Download.MatchChecksum).Captures.Groups[1].Value
        }
        catch {
            $MD5 = $null
        }

        # Construct the output; Return the custom object to the pipeline
        $PSObject = [PSCustomObject]@{
            Version      = $Version
            Date         = $Date
            MD5          = $MD5
            Architecture = Get-Architecture -String $res.Get.Download.Architecture
            Type         = Get-FileType -File $Url
            URI          = $Url
        }
        Write-Output -InputObject $PSObject
    }
}
