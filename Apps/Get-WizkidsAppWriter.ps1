function Get-WizkidsAppWriter {
    <#
        .SYNOPSIS
            Returns the latest Wizkids AppWriter version and download URLs.

        .NOTES
            Author: Adrian Scott

            The Wizkids AppWriter version endpoint returns the current version as plain text.
            Installer URLs are constructed from the language identifier and version.
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (Get-FunctionResource -AppName ("$($MyInvocation.MyCommand)".Split("-"))[1])
    )

    if ([string]::IsNullOrWhiteSpace($res.Get.Version.Uri)) {
        throw "$($MyInvocation.MyCommand): The version endpoint URI is missing."
    }

    $ParsedVersionUri = $null
    if (-not [System.Uri]::TryCreate($res.Get.Version.Uri, [System.UriKind]::Absolute, [ref]$ParsedVersionUri) -or $ParsedVersionUri.Scheme -ne [System.Uri]::UriSchemeHttps) {
        throw "$($MyInvocation.MyCommand): The version endpoint URI must be an absolute HTTPS URI."
    }

    if ($null -eq $res.Get.Download.Languages -or $res.Get.Download.Languages.Count -eq 0) {
        throw "$($MyInvocation.MyCommand): No download languages are configured."
    }

    # The endpoint returns the latest AppWriter Windows version as plain text, e.g. 3.1.0.
    $Version = Invoke-EvergreenWebRequest -Uri $res.Get.Version.Uri -Raw -ErrorAction Stop
    $Version = ([string]$Version).Trim()
    if ($Version -notmatch $res.Get.Download.MatchVersion) {
        throw "$($MyInvocation.MyCommand): The AppWriter version endpoint returned an unexpected response."
    }

    foreach ($Language in ($res.Get.Download.Languages.GetEnumerator() | Sort-Object -Property Value)) {
        if ([string]::IsNullOrWhiteSpace([string]$Language.Key) -or [string]::IsNullOrWhiteSpace([string]$Language.Value)) {
            throw "$($MyInvocation.MyCommand): A download language code or name is empty."
        }

        $Uri = ($res.Get.Download.Uri -f [string]$Language.Key, $Version)
        $ParsedDownloadUri = $null
        if (-not [System.Uri]::TryCreate($Uri, [System.UriKind]::Absolute, [ref]$ParsedDownloadUri) -or $ParsedDownloadUri.Scheme -ne [System.Uri]::UriSchemeHttps) {
            throw "$($MyInvocation.MyCommand): The generated download URI for '$($Language.Value)' must be an absolute HTTPS URI."
        }

        [PSCustomObject]@{
            Version      = $Version
            Language     = $Language.Value
            Architecture = Get-Architecture -String $res.Get.Download.Architecture
            Type         = Get-FileType -File $Uri
            URI          = $Uri
        }
    }
}
