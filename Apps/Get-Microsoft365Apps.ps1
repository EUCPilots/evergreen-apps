function Get-Microsoft365Apps {
    <#
        .SYNOPSIS
            Returns the latest Microsoft 365 Apps version number for each channel and download.

        .NOTES
            Author: Aaron Parker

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

    # Get the channels for the Microsoft 365 Apps
    $params = @{
        Uri         = $res.Get.Update.Channels
        ContentType = $res.Get.Update.ContentType
    }
    $Channels = Invoke-EvergreenRestMethod @params
    if (-not $Channels) {
        throw "$($MyInvocation.MyCommand): No Office channels returned."
    }

    # Get the latest version details for the Microsoft 365 Apps
    $params = @{
        Uri         = $res.Get.Update.Uri
        ContentType = $res.Get.Update.ContentType
    }
    $Updates = Invoke-EvergreenRestMethod @params

    # Walk through the channels to match deployed versions and return details
    foreach ($Channel in $Channels) {
        # Use the channel's Office CDN identifier with Microsoft's release data API.
        $BaseUri = $null
        if (-not [System.Uri]::TryCreate([string]$Channel.baseUrl, [System.UriKind]::Absolute, [ref]$BaseUri) -or
            $BaseUri.Scheme -notin @("http", "https") -or
            $BaseUri.Host -ne "officecdn.microsoft.com" -or
            -not $BaseUri.IsDefaultPort -or $BaseUri.UserInfo -or $BaseUri.Query -or $BaseUri.Fragment -or
            $BaseUri.AbsolutePath -notmatch '(?i)^/pr/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/?$') {
            throw "$($MyInvocation.MyCommand): Invalid Office CDN base URL for $($Channel.name)."
        }
        $ChannelId = [System.IO.Path]::GetFileName($BaseUri.AbsolutePath.TrimEnd('/'))
        $BuildUri = "$($res.Get.Update.Builds)?audienceFFN=$ChannelId"
        $Builds = @(Invoke-EvergreenRestMethod -Uri $BuildUri -ContentType $res.Get.Update.ContentType -ErrorAction Stop)
        if ($Builds.Count -ne 1 -or $Builds[0].FFN -ne $ChannelId) {
            throw "$($MyInvocation.MyCommand): Missing or ambiguous Office build for $($Channel.name)."
        }

        # LkgBuild is Microsoft's last-known-good payload version for this channel.
        $Version = $Builds[0].LkgBuild
        if ($Version -notmatch '^16\.0\.\d+\.\d+$') {
            throw "$($MyInvocation.MyCommand): Invalid deployed Office version for $($Channel.name)."
        }
        Write-Verbose -Message "$($MyInvocation.MyCommand): $($Channel.name) deployed version: $Version."

        # Metadata must describe the deployed build in this channel, not latestVersion.
        $Item = $Updates | Where-Object { $_.channelId -eq $Channel.name }
        $OfficeVersion = @($Item | ForEach-Object { $_.officeVersions } | Where-Object { $_.legacyVersion -eq $Version })
        if ($OfficeVersion.Count -gt 1) {
            throw "$($MyInvocation.MyCommand): Ambiguous release metadata for $($Channel.name), $Version."
        }
        $ReleaseVersion = $null
        $Date = $null
        $EOSDate = $null
        if ($OfficeVersion.Count -eq 1) {
            $ReleaseVersion = $OfficeVersion[0].releaseVersion
            if ($OfficeVersion[0].availabilityDate) {
                $Date = ConvertTo-DateTime -DateTime $OfficeVersion[0].availabilityDate -Pattern $res.Get.Update.DateTime
            }
            if ($OfficeVersion[0].endOfSupportDate) {
                $EOSDate = ConvertTo-DateTime -DateTime $OfficeVersion[0].endOfSupportDate -Pattern $res.Get.Update.DateTime
            }
        }
        else {
            Write-Warning -Message "$($MyInvocation.MyCommand): No release metadata for $($Channel.name), $Version."
        }

        [PSCustomObject] @{
            Version        = $Version
            ReleaseVersion = $ReleaseVersion
            Channel        = $Channel.name
            Name           = $Channel.displayName
            Date           = $Date
            EOSDate        = $EOSDate
            URI            = $res.Get.Download.Uri
        } | Write-Output
    }
}
